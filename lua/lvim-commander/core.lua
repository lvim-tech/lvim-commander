--- The commander's model: the state of the tabs and panels, the rows a panel shows, loading a directory through the helper, the
--- history, and the small dialogs (input, select, toast) the commands share. Nothing here draws; `ui` registers its redraw in `hooks`.
---@module "lvim-commander.core"

local host = require("lvim-commander.host")

local M = {}

---@class LvimCommanderPanel
---@field dir string
---@field entries table[]       what the helper listed (`..` is added by `rows`)
---@field sel integer           1-based selected row (in `rows`)
---@field top integer?          first visible row
---@field marks table<string, boolean>
---@field hidden boolean
---@field sort string
---@field reverse boolean
---@field query string          the filter typed with `/`
---@field hist string[]         the directories visited
---@field hpos integer          where in `hist` the panel is
---@field no_up boolean?       no `..` row (the quick view of a directory)
---@field trash boolean         the panel shows the trash
---@field arc { from: string, name: string, root: string }?  the archive the panel walks in (unpacked in the cache)
---@field remote string?        the connection the panel is on (then `dir` is a path there)
---@field git table?            the work tree state the git plugin gave
---@field trash_items table[]?  the trash's items (when `trash`)

---@class LvimCommanderState
---@field panels LvimCommanderPanel[]
---@field active integer
---@field quick boolean
---@field qv_off integer        the quick view's scroll
---@field zoom boolean          the active panel has the whole width
---@field above boolean|"both"  the preview is above: the active panel under it (true, as in the picker) or both ("both")
---@field tabs { panels: LvimCommanderPanel[], active: integer, name: string? }[]
---@field tab integer
---@field key string?
---@field st table?
---@field opener integer?
---@field visual integer?       the row `V` was pressed on
---@field jobs table<integer, table>
---@field undo table[][]
---@field redo table[][]
---@field placement table?

---@type LvimCommanderState?
M.S = nil

M.config = {
    hidden = false,
    sort = "name",
    open = "edit",
    --- a directory opened in Neovim (`nvim dir`, `:edit dir`) opens here instead of netrw / the built-in listing:
    --- `false`, `true`, or the layout to open in ("float" | "area" | "bottom"); read by `setup()`
    hijack_dirs = false,
    --- the columns beside the names, in order: git | type | size | date | perms | owner | group
    cols = { "git", "type", "size", "date" },
    --- the columns by importance, the most important first: when a panel is too narrow the last ones disappear first (the ones not named
    --- follow: size, date, type, perms, owner, group, git); it is not the order they are drawn in (`col_order`)
    col_rank = {},
    --- the quick view continues a long line of a text file on the next rows (false = cut at the edge)
    preview_wrap = true,
    --- what Delete does: "trash" | "direct" (for good)
    delete = "trash",
    --- the footer shows a group's keys after its first letter
    key_hints = true,
    --- closing makes Neovim's directory the active panel's
    cd_on_quit = false,
    --- the lowest level of a message that shows: debug | info | warn | error
    notify_min = "info",
    --- file icons
    icons = true,
    --- the scrollbar: a thumb right of a panel (and of the quick view) when there is more than shows; `true` / `false`, or `{ list = bool, preview = bool }`
    scrollbar = true,
    --- follow changes made by other programs in the folders the panels show
    watch = true,
    --- notifications the list keeps
    notify_history = 200,
    --- user actions: { title, key?, run = fun(ctx) | command = "shell {}" }
    actions = {},
    --- key overrides: { [command id] = { keys… } }
    keys = {},
}

M.hooks = { refresh = function() end, retitle = function() end }

---@param p LvimCommanderPanel
---@return table[]
function M.rows(p)
    local out = {}
    if p.trash then
        for i, it in ipairs(p.trash_items or {}) do
            out[i] = { name = it.name, dir = false, kind = "file", size = 0, mtime = 0, trash_item = it }
        end
        return out
    end
    if p.dir ~= "/" and (p.query or "") == "" and not p.no_up then
        out[1] = { name = "..", dir = true, kind = "dir", size = 0, mtime = 0, up = true }
    end
    local list = p.entries
    if (p.query or "") ~= "" then
        list = vim.fn.matchfuzzy(p.entries, p.query, { key = "name" })
    end
    for _, e in ipairs(list) do
        out[#out + 1] = e
    end
    return out
end

---@param idx integer
---@return table?
function M.current(idx)
    local S = M.S
    local p = S and S.panels[idx]
    return p and M.rows(p)[p.sel] or nil
end

---@param p LvimCommanderPanel
---@param e table
---@return string
function M.path_of(p, e)
    if e.up then
        return vim.fn.fnamemodify(p.dir, ":h")
    end
    if e.trash_item then
        return e.trash_item.trash .. "/files/" .. e.trash_item.name
    end
    return (p.dir == "/" and "" or p.dir) .. "/" .. e.name
end

--- The marked entries of a panel, else the one under the cursor: `{ { path, name, dir, entry } }`.
---@param idx integer
---@return table[]
function M.targets(idx)
    local S = M.S
    local p = S.panels[idx]
    local out = {}
    for _, e in ipairs(M.rows(p)) do
        if p.marks[e.name] and not e.up then
            out[#out + 1] = { path = M.path_of(p, e), name = e.name, dir = e.dir, entry = e }
        end
    end
    if #out == 0 then
        local e = M.current(idx)
        if e and not e.up then
            out[1] = { path = M.path_of(p, e), name = e.name, dir = e.dir, entry = e }
        end
    end
    return out
end

---@param idx integer
---@return integer
function M.other(idx)
    return idx == 1 and 2 or 1
end

---@param msg string
---@param level? integer
function M.toast(msg, level)
    level = level or vim.log.levels.INFO
    -- the list of notifications (`oi`) keeps every message, shown or not
    M.history = M.history or {}
    M.history[#M.history + 1] = { time = os.date("%H:%M:%S"), level = level, text = msg }
    if #M.history > (M.config.notify_history or 200) then
        table.remove(M.history, 1)
    end
    local floor = ({ debug = vim.log.levels.DEBUG, info = vim.log.levels.INFO, warn = vim.log.levels.WARN, error = vim.log.levels.ERROR })[M.config.notify_min or "info"]
    if level < (floor or vim.log.levels.INFO) then
        return
    end
    vim.notify("lvim-commander: " .. msg, level)
end

--- Redraw.
function M.refresh()
    M.hooks.refresh()
end

--- Follow a panel's directory: when another program changes it (a file made, deleted, renamed, written) the panel is read again.
---@param idx integer
local function watch(idx)
    local S = M.S
    local p = S and S.panels[idx]
    if not p then
        return
    end
    if p._watch then
        pcall(function()
            p._watch:stop()
            p._watch:close()
        end)
        p._watch, p._watching = nil, nil
    end
    if M.config.watch == false or p.remote or p.trash or vim.fn.isdirectory(p.dir) ~= 1 then
        return
    end
    local ev = vim.uv.new_fs_event()
    if not ev then
        return
    end
    local pending = false
    local dir = p.dir
    local ok = ev:start(dir, {}, function()
        if pending then
            return
        end
        pending = true
        vim.defer_fn(function()
            pending = false
            local cur = M.S
            if cur and cur.panels[idx] == p and p.dir == dir and not p.remote and not p.trash then
                M.load(idx, (M.current(idx) or {}).name, true)
            end
        end, 200)
    end)
    if ok then
        p._watch, p._watching = ev, dir
    else
        pcall(function()
            ev:close()
        end)
    end
end

--- Stop every watcher (the commander closed).
function M.unwatch()
    local S = M.S
    for _, t in ipairs(S and S.tabs or {}) do
        for _, p in ipairs(t.panels or {}) do
            if p._watch then
                pcall(function()
                    p._watch:stop()
                    p._watch:close()
                end)
                p._watch = nil
            end
        end
    end
    for _, p in ipairs(S and S.panels or {}) do
        if p._watch then
            pcall(function()
                p._watch:stop()
                p._watch:close()
            end)
            p._watch = nil
        end
    end
end

--- (Re)read a panel's directory (or the trash) and redraw.
---@param idx integer
---@param keep_name? string  the entry to put the cursor on afterwards
---@param quiet? boolean  a re-read the person did not ask for (a change outside): the cursor stays where it is, nothing is announced
function M.load(idx, keep_name, quiet)
    local _ = quiet
    pcall(function()
        require("lvim-commander.preview").forget() -- a changed folder is listed again for the quick view
    end)
    local S = M.S
    local p = S and S.panels[idx]
    if not p then
        return
    end
    local function done()
        local rs = M.rows(p)
        p.sel = math.max(1, math.min(p.sel or 1, math.max(1, #rs)))
        if keep_name then
            for i, e in ipairs(rs) do
                if e.name == keep_name then
                    p.sel = i
                    break
                end
            end
        end
        M.refresh()
    end
    if p.trash then
        host.request("trash.list", {}, function(list, err)
            if not (M.S and M.S.panels[idx] == p) then
                return
            end
            if err then
                return M.toast(err, vim.log.levels.WARN)
            end
            -- the newest first
            table.sort(list or {}, function(a, b)
                return (a.deleted or "") > (b.deleted or "")
            end)
            p.trash_items = list or {}
            done()
        end)
        return
    end
    if p.remote then
        return require("lvim-commander.remote").list(idx, done)
    end
    host.request("list", { dir = p.dir, hidden = p.hidden, sort = p.sort, reverse = p.reverse }, function(list, err)
        if not (M.S and M.S.panels[idx] == p) then
            return
        end
        if err then
            -- a directory that is gone: the nearest one above that exists
            local up = vim.fn.fnamemodify(p.dir, ":h")
            if up ~= p.dir and vim.fn.isdirectory(up) == 1 then
                p.dir = up
                return M.load(idx)
            end
            return M.toast(err, vim.log.levels.WARN)
        end
        -- the colours come from the helper (`meta`): asked once, before the first draw
        require("lvim-commander.meta").ensure(function()
            if not (M.S and M.S.panels[idx] == p) then
                return
            end
            p.entries = list or {}
            done()
            watch(idx)
            -- an unnamed tab is named after the folder it is in: the title bar follows
            if M.hooks.retitle then
                pcall(M.hooks.retitle)
            end
            pcall(function()
                require("lvim-commander.git").read(idx) -- the marks and the branch, in the background
            end)
        end)
    end)
end

--- Go to `dir` in a panel (the history remembers where it was).
---@param idx integer
---@param dir string
---@param keep_name? string
---@param no_history? boolean
function M.go(idx, dir, keep_name, no_history)
    local p = M.S.panels[idx]
    if p.remote then
        dir = (dir:gsub("(.)/$", "%1"))
    else
        dir = vim.fn.fnamemodify(dir, ":p"):gsub("(.)/$", "%1")
    end
    if not no_history then
        if p.dir ~= dir then
            p.hist = vim.list_slice(p.hist or {}, 1, p.hpos or 0)
            p.hist[#p.hist + 1] = p.dir
            p.hpos = #p.hist
        end
    end
    p.dir, p.marks, p.query, p.trash, p.sel, p.top = dir, {}, "", false, 1, 1
    M.load(idx, keep_name)
end

--- A new panel on `dir`.
---@param dir string
---@return LvimCommanderPanel
function M.new_panel(dir)
    local d = vim.fn.fnamemodify(dir, ":p"):gsub("(.)/$", "%1")
    return {
        dir = d,
        entries = {},
        sel = 1,
        top = 1,
        marks = {},
        hidden = M.config.hidden,
        sort = M.config.sort,
        reverse = false,
        query = "",
        hist = {},
        hpos = 0,
        trash = false,
    }
end

---@param prompt string
---@param default string
---@param cb fun(value: string)
function M.input(prompt, default, cb)
    require("lvim-commander.dialog").input(prompt, default, cb)
end

---@param items string[]
---@param prompt string
---@param cb fun(choice: string, i: integer)
---@param opts? { filter?: boolean }  a list that is searched (the picker's popup)
function M.select(items, prompt, cb, opts)
    require("lvim-commander.dialog").select(items, prompt, cb, opts)
end

--- A directory listing helper for tests and the compare command.
---@param dir string
---@param cb fun(list: table[]?, err: string?)
function M.list(dir, cb)
    host.request("list", { dir = dir, hidden = true }, cb)
end

-- A short trail of what happened while the commander was open (window/tab/buffer events, keys, command lines), kept only so
-- `:LvimCommanderWhy` can say what preceded a close that the person did not ask for.
local trail, trail_ns, trail_au = {}, nil, nil
local EVENTS = { "WinClosed", "WinLeave", "WinEnter", "WinNew", "BufLeave", "BufWipeout", "TabLeave", "TabClosed", "FocusLost", "VimResized", "CmdlineEnter", "CmdlineLeave", "TermOpen", "ModeChanged", "DirChanged" }

local function note(msg)
    trail[#trail + 1] = os.date("%H:%M:%S") .. " " .. msg
    if #trail > 60 then
        table.remove(trail, 1)
    end
end

function M.trail_start()
    M.trail_stop()
    trail = {}
    trail_au = vim.api.nvim_create_augroup("LvimCommanderTrail", { clear = true })
    vim.api.nvim_create_autocmd(EVENTS, {
        group = trail_au,
        callback = function(a)
            note(("%s win=%s buf=%s match=%s"):format(a.event, vim.api.nvim_get_current_win(), a.buf, tostring(a.match)))
        end,
    })
    trail_ns = vim.on_key(function(_, typed)
        if typed and typed ~= "" then
            note("key " .. vim.fn.keytrans(typed))
        end
    end, vim.api.nvim_create_namespace("lvim-commander-trail"))
end

function M.trail_stop()
    if trail_au then
        pcall(vim.api.nvim_del_augroup_by_id, trail_au)
        trail_au = nil
    end
    if trail_ns then
        vim.on_key(nil, trail_ns)
        trail_ns = nil
    end
end

function M.trail_dump()
    return vim.deepcopy(trail)
end

return M
