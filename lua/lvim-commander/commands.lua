--- Every command of the commander as data: an id, the keys, a title and what it runs on a panel. The same table binds the keys,
--- builds the `oo` menu and the `?` help, and takes the user's key overrides and actions from `setup()`.
---@module "lvim-commander.commands"

local core = require("lvim-commander.core")
local ops = require("lvim-commander.ops")
local uv = vim.uv

local M = {}

local function S()
    return core.S
end

---@param idx integer
---@return LvimCommanderPanel
local function P(idx)
    return S().panels[idx]
end

local function ui()
    return require("lvim-commander.ui")
end

---@param idx integer
---@param d integer
local function move(idx, d)
    local p = P(idx)
    local rs = core.rows(p)
    p.sel = math.max(1, math.min(math.max(1, #rs), p.sel + d))
    local s = S()
    if s.visual then
        local a, b = math.min(s.visual, p.sel), math.max(s.visual, p.sel)
        for i = a, b do
            local e = rs[i]
            if e and not e.up then
                p.marks[e.name] = true
            end
        end
    end
    s.qv_off = 0
    core.refresh()
end

---@param idx integer
---@param how? string
local function enter(idx, how)
    local p = P(idx)
    local e = core.current(idx)
    if not e or p.trash then
        return
    end
    if e.dir then
        local from = p.dir:match("([^/]+)$")
        core.go(idx, core.path_of(p, e), e.up and from or nil)
        if S().sync and not e.up then
            local o = P(core.other(idx))
            local d = o.dir .. "/" .. e.name
            if not o.remote and vim.fn.isdirectory(d) == 1 then core.go(core.other(idx), d) end
        end
    elseif p.remote then
        require("lvim-commander.remote").download(idx, { path = core.path_of(p, e), name = e.name, dir = false })
    else
        -- an archive is walked into; anything else is opened
        require("lvim-commander.host").request("archive", { name = e.name }, function(r)
            if r and r.archive and not how then
                require("lvim-commander.ops").enter_archive(idx, e)
            else
                ui().open_file(core.path_of(p, e), how)
            end
        end)
    end
end

--- Open the file under the cursor and stay in the commander. A directory, a trashed or a remote entry has
--- nothing to open this way.
---@param idx integer
local function open_keep(idx)
    local p = P(idx)
    local e = core.current(idx)
    if e and not (e.dir or p.trash or p.remote) then
        ui().open_file_keep(core.path_of(p, e))
    end
end

---@param idx integer
local function parent(idx)
    local p = P(idx)
    if p.trash then
        p.trash = false
        return core.load(idx)
    end
    if p.arc and p.dir == p.arc.root then
        local from, name = p.arc.from, p.arc.name
        p.arc = nil
        return core.go(idx, from, name)
    end
    if p.dir == "/" then
        return
    end
    core.go(idx, vim.fn.fnamemodify(p.dir, ":h"), p.dir:match("([^/]+)$"))
    if S().sync then
        local o = P(core.other(idx))
        if not o.remote and o.dir ~= "/" then core.go(core.other(idx), vim.fn.fnamemodify(o.dir, ":h"), o.dir:match("([^/]+)$")) end
    end
end

---@param idx integer
local function reload(idx)
    core.load(idx, (core.current(idx) or {}).name)
end

---@param idx integer
local function focus_other(idx)
    local s = S()
    s.active = core.other(idx)
    core.hooks.retitle()
    if s.zoom or (s.above == true and s.quick) then
        return ui().rebuild()
    end
    if s.st and s.st.focus_block then
        s.st.focus_block(s.active == 2 and "right" or "left")
    end
    core.refresh()
end

-- ── bookmarks ───────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

local function bm_path()
    return vim.fn.stdpath("state") .. "/lvim-commander/bookmarks.json"
end

---@return { name: string, path: string }[]
local function bm_read()
    local ok, lines = pcall(vim.fn.readfile, bm_path())
    if not ok then
        return {}
    end
    local okj, j = pcall(vim.json.decode, table.concat(lines, "\n"))
    return okj and type(j) == "table" and j or {}
end

---@param list table[]
local function bm_write(list)
    vim.fn.mkdir(vim.fn.fnamemodify(bm_path(), ":h"), "p")
    vim.fn.writefile({ vim.json.encode(list) }, bm_path())
end

--- The kept bookmarks, then the ones of the config.
---@return { name: string, path: string, kept: boolean }[]
local function bm_all()
    local out = {}
    for _, b in ipairs(bm_read()) do
        out[#out + 1] = { name = b.name, path = b.path, kept = true }
    end
    for name, path in pairs(core.config.bookmarks or {}) do
        out[#out + 1] = { name = name, path = vim.fn.expand(path), kept = false }
    end
    return out
end

---@param items table[]
---@param prompt string
---@param cb fun(b: table)
local function bm_pick(items, prompt, cb)
    if #items == 0 then
        return core.toast("no bookmarks")
    end
    local labels = vim.tbl_map(function(b)
        return (b.kept and "★ " or "  ") .. b.name .. "  " .. b.path
    end, items)
    core.select(labels, prompt, function(_, i)
        cb(items[i])
    end, { filter = true })
end

-- ── details, help, menu ─────────────────────────────────────────────────────────────────────────────────────────────────────────

---@param idx integer
local function info(idx)
    local e = core.current(idx)
    if not e or e.up then
        return
    end
    local p = P(idx)
    local path = core.path_of(p, e)
    local st = uv.fs_lstat(path)
    if not st then
        return core.toast("gone: " .. path)
    end
    local function t(x)
        return os.date("%Y-%m-%d %H:%M:%S", x.sec)
    end
    local items = {
        { "Path", path },
        { "Kind", st.type },
        { "Size", ui().human(st.size) .. " (" .. st.size .. " B)" },
        { "Mode", ("%o"):format(bit.band(st.mode, 4095)) },
        { "Owner", ("%d:%d"):format(st.uid, st.gid) },
        { "Modified", t(st.mtime) },
        { "Accessed", t(st.atime) },
        { "Changed", t(st.ctime) },
    }
    if st.type == "link" then
        items[#items + 1] = { "Target", tostring(uv.fs_readlink(path)) }
    end
    require("lvim-commander.dialog").table("Info", items, { "q", "<Esc>", "vi" })
end

--- The key list for the shared help window (`lvim-ui.help`): `{ keys, what it does }` per command, then the user's actions.
---@return string[][]
local function help_items()
    local out = {}
    for _, c in ipairs(M.list) do
        local keys = core.config.keys[c.id] or c.keys
        out[#out + 1] = { table.concat(keys, " / "), c.title }
    end
    for _, a in ipairs(core.config.actions or {}) do
        out[#out + 1] = { type(a.key) == "table" and table.concat(a.key, " / ") or (a.key or ""), (a.title or a.id or "action") .. " (yours)" }
    end
    return out
end

-- ── user actions (`setup({ actions = {…} })`) ─────────────────────────────────────────────────────────────────────────────────────

--- Fill the placeholders of an action command.
---@param tpl string
---@param idx integer
---@return string
local function expand(tpl, idx)
    local ts = core.targets(idx)
    local e = core.current(idx)
    local function q(s)
        return vim.fn.shellescape(s)
    end
    local files = vim.tbl_map(function(t)
        return q(t.path)
    end, ts)
    return (tpl:gsub("{([^{}]*)}", function(k)
        if k == "" then
            return e and q(core.path_of(P(idx), e)) or "''"
        elseif k == "+" then
            return table.concat(files, " ")
        elseif k == "name" then
            return e and q(e.name) or "''"
        elseif k == "dir" then
            return q(P(idx).dir)
        elseif k == "other" then
            return q(P(core.other(idx)).dir)
        end
    end))
end

--- Run a user action.
---@param a table
---@param idx integer
local function run_action(a, idx)
    if a.run then
        return a.run({ idx = idx, core = core })
    end
    local cmd = expand(a.command or "", idx)
    local env = {
        LVC_FILE = (core.current(idx) and core.path_of(P(idx), core.current(idx))) or "",
        LVC_DIR = P(idx).dir,
        LVC_OTHER_DIR = P(core.other(idx)).dir,
    }
    local mode = a.mode or "wait"
    if mode == "wait" or mode == "tty" then
        vim.cmd("botright new")
        vim.fn.jobstart({ "sh", "-c", cmd }, { term = true, env = env, cwd = P(idx).dir })
        vim.cmd("startinsert")
    else
        vim.system({ "sh", "-c", cmd }, { text = true, env = env, cwd = P(idx).dir }, function(o)
            vim.schedule(function()
                if mode == "control" then
                    for line in (o.stdout or ""):gmatch("[^\r\n]+") do
                        local verb, rest = line:match("^(%S+)%s*(.*)$")
                        if verb == "cd" then
                            core.go(idx, rest)
                        elseif verb == "other-cd" then
                            core.go(core.other(idx), rest)
                        elseif verb == "select" then
                            core.load(idx, rest)
                        elseif verb == "mark" then
                            P(idx).marks[rest] = true
                            core.refresh()
                        elseif verb == "reload" then
                            reload(idx)
                            reload(core.other(idx))
                        elseif verb == "message" then
                            core.toast(rest)
                        elseif verb == "error" then
                            core.toast(rest, vim.log.levels.ERROR)
                        end
                    end
                elseif o.code ~= 0 then
                    core.toast((o.stderr or ""):gsub("\n.*", ""), vim.log.levels.ERROR)
                end
                if a.reload ~= false then
                    reload(idx)
                    reload(core.other(idx))
                end
            end)
        end)
    end
end

-- ── the registry ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────

---@class LvimCommanderCommand
---@field id string
---@field keys string[]
---@field title string
---@field run fun(idx: integer)

---@type LvimCommanderCommand[]
--- `vp`: the sound or the video under the cursor played by lvim-player, over the quick view when it is open (else over the panel);
--- the player has the keys until `q` / `Esc`. `paused`: on its first picture (`vf` on a sound or a video, as lvc's viewer).
---@param idx integer
---@param paused boolean
local function play(idx, paused)
    local e = core.current(idx)
    if not e or e.dir then
        return core.toast("choose a sound or a video", vim.log.levels.WARN)
    end
    if P(idx).remote then
        return core.toast("a file on another computer is not played here", vim.log.levels.WARN)
    end
    local ok, lp = pcall(require, "lvim-player")
    if not ok then
        return core.toast("the player is not installed (lvim-tech/lvim-player)", vim.log.levels.WARN)
    end
    local path = core.path_of(P(idx), e)
    if not lp.kind(path) then
        return core.toast("not a sound or a video", vim.log.levels.WARN)
    end
    local s = S()
    local win = s.quick and s.qv_win and vim.api.nvim_win_is_valid(s.qv_win) and s.qv_win or vim.api.nvim_get_current_win()
    -- the bar at the bottom says the player's keys while it is open (as lvc's), the commander's again after
    local function bar(items)
        local st = S().st
        if st and st.set_footer then
            pcall(st.set_footer, { bars = { { items = items } } })
        end
    end
    local function frame()
        -- the panel's scrollbar goes while the player covers it, and comes back after
        pcall(core.refresh)
    end
    vim.schedule(frame)
    lp.open({
        win = win,
        path = path,
        paused = paused,
        on_keys = function(hints)
            bar(vim.tbl_map(function(h)
                return { key = h[1], name = h[2] }
            end, hints))
        end,
        on_close = function()
            if S() then
                bar(ui().footer_items())
                vim.schedule(frame)
            end
        end,
    })
end

M.list = {
    { id = "down", keys = { "j", "<Down>" }, title = "move down", run = function(i) move(i, 1) end },
    { id = "up", keys = { "k", "<Up>" }, title = "move up", run = function(i) move(i, -1) end },
    { id = "top", keys = { "gg", "<Home>" }, title = "top of the panel", run = function(i) P(i).sel = 1; move(i, 0) end },
    { id = "bottom", keys = { "G", "<End>" }, title = "bottom of the panel", run = function(i) move(i, #core.rows(P(i))) end },
    { id = "pagedown", keys = { "<PageDown>" }, title = "page down", run = function(i) move(i, math.max(1, math.floor(vim.o.lines / 3))) end },
    { id = "pageup", keys = { "<PageUp>", "<C-b>" }, title = "page up", run = function(i) move(i, -math.max(1, math.floor(vim.o.lines / 3))) end },
    { id = "halfdown", keys = { "<C-d>" }, title = "half a page down (the quick view when it is open)", run = function(i)
        if S().quick then S().qv_off = (S().qv_off or 0) + 8; core.refresh() else move(i, math.max(1, math.floor(vim.o.lines / 6))) end
    end },
    { id = "halfup", keys = { "<C-u>" }, title = "half a page up (the quick view when it is open)", run = function(i)
        if S().quick then S().qv_off = math.max(0, (S().qv_off or 0) - 8); core.refresh() else move(i, -math.max(1, math.floor(vim.o.lines / 6))) end
    end },
    { id = "enter", keys = { "<CR>", "l", "<Right>" }, title = "enter a directory / open a file", run = function(i) enter(i) end },
    { id = "parent", keys = { "<BS>", "h", "-", "<Left>" }, title = "up one directory", run = parent },
    { id = "other", keys = { "<Tab>" }, title = "the other panel", run = focus_other },
    { id = "open_split", keys = { "<C-x>" }, title = "open in a split", run = function(i) enter(i, "split") end },
    { id = "open_vsplit", keys = { "<C-v>" }, title = "open in a vertical split", run = function(i) enter(i, "vsplit") end },
    { id = "open_tab", keys = { "<C-t>" }, title = "open in a tab", run = function(i) enter(i, "tabedit") end },
    { id = "open_keep", keys = { "O" }, title = "open the file and stay in the commander", run = open_keep },
    { id = "edit", keys = { "oe" }, title = "edit", run = function(i) enter(i) end },
    { id = "quickfix", keys = { "<C-q>" }, title = "the marked files to the quickfix list", run = function(i)
        local list = {}
        for _, t in ipairs(core.targets(i)) do
            if not t.dir then list[#list + 1] = { filename = t.path, lnum = 1, text = t.name } end
        end
        if #list == 0 then return end
        local opener = S().opener
        ui().close()
        if opener and vim.api.nvim_win_is_valid(opener) then pcall(vim.api.nvim_set_current_win, opener) end
        vim.fn.setqflist({}, " ", { title = "Commander", items = list })
        vim.cmd("copen")
    end },
    -- marks
    { id = "mark", keys = { "<Space>", "<Insert>" }, title = "mark and move down", run = function(i)
        local p, e = P(i), core.current(i)
        if e and not e.up then p.marks[e.name] = (not p.marks[e.name]) or nil end
        move(i, 1)
    end },
    { id = "mark_all", keys = { "ma" }, title = "mark all", run = function(i)
        for _, e in ipairs(core.rows(P(i))) do if not e.up then P(i).marks[e.name] = true end end
        core.refresh()
    end },
    { id = "mark_invert", keys = { "m*" }, title = "invert the marks", run = function(i)
        local p = P(i)
        for _, e in ipairs(core.rows(p)) do if not e.up then p.marks[e.name] = (not p.marks[e.name]) or nil end end
        core.refresh()
    end },
    { id = "mark_glob", keys = { "m+" }, title = "mark by glob", run = function(i)
        core.input("Mark (glob):", "*", function(g)
            local lpeg = vim.glob.to_lpeg(g)
            for _, e in ipairs(core.rows(P(i))) do if not e.up and lpeg:match(e.name) then P(i).marks[e.name] = true end end
            core.refresh()
        end)
    end },
    { id = "unmark_glob", keys = { "m-" }, title = "unmark by glob", run = function(i)
        core.input("Unmark (glob):", "*", function(g)
            local lpeg = vim.glob.to_lpeg(g)
            for _, e in ipairs(core.rows(P(i))) do if lpeg:match(e.name) then P(i).marks[e.name] = nil end end
            core.refresh()
        end)
    end },
    { id = "visual", keys = { "V" }, title = "visual: mark the rows as you move", run = function(i)
        local s = S()
        if s.visual then s.visual = nil else s.visual = P(i).sel; move(i, 0) end
        core.toast(s.visual and "visual" or "visual off")
    end },
    -- filter / close
    { id = "filter", keys = { "/", "<C-f>" }, title = "filter the panel (fuzzy): type, Enter keeps it, Esc clears it", run = function(i) M.input_mode(i) end },
    -- `q` closes; Esc only backs out of things (the filter, the marks, a running operation) and never closes, as in lvc
    { id = "close", keys = { "q" }, title = "close", run = function() ui().close() end },
    { id = "esc", keys = { "<Esc>" }, title = "Esc: clear the filter, the marks, the visual mode / cancel the operation", run = function(i)
        local p = P(i)
        if p.query ~= "" then p.query, p.sel = "", 1; return core.refresh() end
        if S().visual then S().visual = nil; return core.refresh() end
        if next(S().jobs) then return ops.cancel() end
        if next(p.marks or {}) then p.marks = {}; return core.refresh() end
    end },
    { id = "quit", keys = { "aq" }, title = "quit", run = function() ui().close() end },
    -- view
    { id = "quick", keys = { "vv", "<F2>" }, title = "the quick view on / off", run = function()
        local s = S()
        s.quick, s.qv_off = not s.quick, 0
        ui().save_tabs()
        -- above the panels the preview is a window of its own: it comes and goes with the layout
        if s.above then
            return ui().rebuild()
        end
        core.refresh() -- remembered, as the place of the preview (`<C-w>`)
    end },
    { id = "preview_pos", keys = { "<C-w>" }, title = "the preview above one panel / above both / the two panels", run = function()
        local s = S()
        -- two panels → the preview above the active one → above both → two panels
        if not s.above then
            s.above = true
        elseif s.above == true then
            s.above = "both"
        else
            s.above = false
        end
        -- the place is chosen to be seen: the quick view comes on with it
        if s.above then
            s.quick = true
        end
        s.qv_off = 0
        ui().rebuild()
        ui().save_tabs()
    end },
    { id = "qv_down", keys = { "J", "<C-e>" }, title = "scroll the quick view down", run = function() S().qv_off = (S().qv_off or 0) + 3; core.refresh() end },
    { id = "qv_up", keys = { "K", "<C-y>" }, title = "scroll the quick view up", run = function() S().qv_off = math.max(0, (S().qv_off or 0) - 3); core.refresh() end },
    { id = "split_left", keys = { "<S-Left>", "<C-Left>" }, title = "move the line between the panels left (drag it with the mouse)", run = function() local st = S().st; if st and st.nudge_split then st.nudge_split(-1) end end },
    { id = "split_right", keys = { "<S-Right>", "<C-Right>" }, title = "move the line between the panels right", run = function() local st = S().st; if st and st.nudge_split then st.nudge_split(1) end end },
    { id = "hidden", keys = { ".", "vh" }, title = "hidden files", run = function(i) P(i).hidden = not P(i).hidden; reload(i) end },
    { id = "sort", keys = { "vs" }, title = "sort by name / ext / size / time", run = function(i)
        local order = { name = "ext", ext = "size", size = "time", time = "name" }
        P(i).sort = order[P(i).sort] or "name"
        reload(i)
    end },
    { id = "reverse", keys = { "vS" }, title = "reverse the sort", run = function(i) P(i).reverse = not P(i).reverse; reload(i) end },
    { id = "swap", keys = { "vw" }, title = "swap the panels", run = function()
        local s = S()
        s.panels[1], s.panels[2] = s.panels[2], s.panels[1]
        core.load(1); core.load(2)
    end },
    { id = "reload", keys = { "vr", "or" }, title = "reload the panels", run = function() reload(1); reload(2) end },
    { id = "zoom", keys = { "vz" }, title = "zoom: the active panel has the whole window", run = function()
        S().zoom = not S().zoom
        ui().rebuild()
    end },
    { id = "info", keys = { "vi" }, title = "info about the entry", run = info },
    { id = "columns", keys = { "vc" }, title = "the columns beside the names: tick, move", run = function() require("lvim-commander.columns").open() end },
    { id = "long", keys = { "vl" }, title = "the long view: permissions, owner and group on / off", run = function()
        local c = core.config.cols
        local function has(k) for _, x in ipairs(c) do if x == k then return true end end end
        local on = not (has("perms") and has("owner") and has("group"))
        local out = {}
        for _, x in ipairs(c) do if x ~= "perms" and x ~= "owner" and x ~= "group" then out[#out + 1] = x end end
        if on then vim.list_extend(out, { "perms", "owner", "group" }) end
        core.config.cols = out
        require("lvim-commander.settings").save()
        core.refresh()
    end },
    { id = "hints", keys = { "vH" }, title = "hide / show the keys of a group in the bar", run = function()
        core.config.key_hints = core.config.key_hints == false
        require("lvim-commander.settings").save()
        core.toast(core.config.key_hints and "hints on" or "hints off (v H)")
    end },
    { id = "play", keys = { "vp" }, title = "play the sound or the video (lvim-player; its keys while it is open, q / Esc close it)", run = function(i)
        play(i, false)
    end },
    { id = "viewer", keys = { "vf" }, title = "view the file", run = function(i)
        local e = core.current(i)
        if not e or e.dir or P(i).remote then return end
        local path = core.path_of(P(i), e)
        -- a sound or a video: the player, paused on the first picture (as lvc's viewer)
        local okp, lp = pcall(require, "lvim-player")
        if okp and lp.kind(path) then return play(i, true) end
        local ok, lines = pcall(vim.fn.readfile, path, "", 5000)
        if not ok then return core.toast("cannot read " .. path, vim.log.levels.WARN) end
        require("lvim-commander.dialog").text(e.name, table.concat(lines, "\n"), vim.filetype.match({ filename = path }))
    end },
    { id = "diff_files", keys = { "vD" }, title = "diff the file under the cursor with the one of the same name in the other panel", run = function(i)
        local e = core.current(i)
        if not e or e.dir then return core.toast("choose a file", vim.log.levels.WARN) end
        require("lvim-commander.instructions").run("lvim-fuzzy-plugin-git", "diff_files", { path = core.path_of(P(i), e), name = e.name }, i)
    end },
    { id = "compare", keys = { "vd" }, title = "compare the two directories (name, size, time)", run = function()
        local s = S()
        core.list(s.panels[1].dir, function(a)
            core.list(s.panels[2].dir, function(b)
                local ma, mb = {}, {}
                for _, e in ipairs(a or {}) do ma[e.name] = e end
                for _, e in ipairs(b or {}) do mb[e.name] = e end
                s.panels[1].marks, s.panels[2].marks = {}, {}
                for n, e in pairs(ma) do
                    local o = mb[n]
                    if not o or o.size ~= e.size or o.mtime ~= e.mtime then s.panels[1].marks[n] = true end
                end
                for n, e in pairs(mb) do
                    local o = ma[n]
                    if not o or o.size ~= e.size or o.mtime ~= e.mtime then s.panels[2].marks[n] = true end
                end
                core.refresh()
            end)
        end)
    end },
    -- operations
    { id = "copy", keys = { "oc" }, title = "copy to the other panel", run = function(i) ops.transfer(i, "copy") end },
    { id = "move", keys = { "om" }, title = "move to the other panel", run = function(i) ops.transfer(i, "move") end },
    { id = "rename", keys = { "oN" }, title = "rename (several marked: in a buffer)", run = ops.rename },
    { id = "new", keys = { "on" }, title = "new file / directory (a name ending in /)", run = ops.new },
    { id = "trash", keys = { "od", "<Del>" }, title = "to the trash", run = function(i) ops.delete(i, core.config.delete == "direct") end },
    { id = "delete", keys = { "oD" }, title = "delete for good", run = function(i) ops.delete(i, true) end },
    { id = "jobs", keys = { "ot" }, title = "the running operations", run = function() ops.jobs() end },
    { id = "undo", keys = { "au", "u" }, title = "undo the last operation", run = function() ops.undo() end },
    { id = "redo", keys = { "aU", "R" }, title = "redo what the last undo took back", run = function() ops.redo() end },
    { id = "extract", keys = { "ae" }, title = "extract the archive into the other panel", run = ops.extract },
    { id = "compress", keys = { "az" }, title = "compress the marked", run = ops.compress },
    { id = "open_with", keys = { "aO" }, title = "open the file with a program of your choice (d: the default for its extension)", run = function(i)
        local p, e = P(i), core.current(i)
        if not e or e.dir or e.up or p.trash then return core.toast("open with: choose a file") end
        if p.remote then return core.toast("a file on another computer: open it with Enter (it is downloaded first)") end
        local plugins = require("lvim-commander.plugins")
        require("lvim-picker.openwith").open(core.path_of(p, e), {
            host = { available = plugins.available, call = plugins.call },
            tool = "lvim-fuzzy-commander",
            editor = function(path) ui().open_file(path) end,
            -- the plugin hosts read the new default when they start again (on the next call)
            restart = function()
                plugins.stop()
                pcall(function() require("lvim-picker.media").host().stop() end)
            end,
        })
    end },
    { id = "chmod", keys = { "am" }, title = "permissions", run = ops.chmod },
    { id = "chown", keys = { "ao" }, title = "owner and group", run = ops.chown },
    { id = "retarget", keys = { "al" }, title = "retarget a symbolic link", run = ops.retarget },
    { id = "symlink", keys = { "aL" }, title = "symbolic links in the other panel", run = ops.symlink },
    { id = "restore", keys = { "ar" }, title = "in the trash: restore", run = ops.restore },
    { id = "purge", keys = { "aP" }, title = "in the trash: delete the items for good", run = function(i) ops.purge(i, false) end },
    { id = "empty_trash", keys = { "aE" }, title = "in the trash: empty it", run = function(i) ops.purge(i, true) end },
    -- the buffer
    { id = "yank", keys = { "yy" }, title = "put the marked into the buffer, to copy", run = function(i) ops.yank(i, false) end },
    { id = "cut", keys = { "yx" }, title = "put the marked into the buffer, to move", run = function(i) ops.yank(i, true) end },
    { id = "paste", keys = { "pp" }, title = "paste the buffer here", run = function(i) ops.paste(i, false) end },
    { id = "paste_other", keys = { "po" }, title = "paste the buffer into the other panel", run = function(i) ops.paste(i, true) end },
    { id = "paste_copy", keys = { "pc" }, title = "paste the buffer as copies", run = function(i) ops.paste(i, false, "copy") end },
    { id = "paste_link", keys = { "pl" }, title = "paste the buffer as symbolic links", run = function(i) ops.paste_links(i, false) end },
    { id = "paste_hard", keys = { "ph" }, title = "paste the buffer as hard links", run = function(i) ops.paste_links(i, true) end },
    { id = "paste_renamed", keys = { "pr" }, title = "paste the buffer with the target as a field (a rename mask)", run = function(i) ops.paste_renamed(i) end },
    { id = "paste_clipboard", keys = { "pm" }, title = "paste what the system clipboard holds", run = function(i) ops.paste_clipboard(i) end },
    { id = "show_buffer", keys = { "pv" }, title = "what the buffer holds", run = function() ops.show_buffer() end },
    { id = "clear_buffer", keys = { "pd" }, title = "empty the buffer", run = function() ops.clear_buffer() end },
    { id = "clip_path", keys = { "yp" }, title = "the path to the clipboard", run = function(i) ops.clip(i, "path") end },
    { id = "clip_name", keys = { "yn" }, title = "the name to the clipboard", run = function(i) ops.clip(i, "name") end },
    { id = "clip_dir", keys = { "yd" }, title = "the directory to the clipboard", run = function(i) ops.clip(i, "dir") end },
    -- go
    { id = "goto", keys = { "gc" }, title = "go to a directory", run = function(i)
        core.input("Go to:", P(i).dir .. "/", function(d)
            d = vim.fn.expand(d)
            if vim.fn.isdirectory(d) == 1 then core.go(i, d) else core.toast("not a directory: " .. d, vim.log.levels.WARN) end
        end)
    end },
    { id = "trash_view", keys = { "gt" }, title = "the trash", run = ops.show_trash },
    { id = "back", keys = { "g[" }, title = "back in the history", run = function(i)
        local p = P(i)
        if (p.hpos or 0) > 0 then
            if p.hpos == #p.hist then p.hist[#p.hist + 1] = p.dir end
            p.hpos = p.hpos - 1
            core.go(i, p.hist[p.hpos + 1], nil, true)
        end
    end },
    { id = "forward", keys = { "g]" }, title = "forward in the history", run = function(i)
        local p = P(i)
        if p.hpos + 2 <= #p.hist then
            p.hpos = p.hpos + 1
            core.go(i, p.hist[p.hpos + 1], nil, true)
        end
    end },
    { id = "other_here", keys = { "gi", "os" }, title = "the other panel goes where this one is", run = function(i) core.go(core.other(i), P(i).dir) end },
    { id = "other_there", keys = { "go" }, title = "the directory under the cursor in the other panel", run = function(i)
        local e = core.current(i)
        if e and e.dir then core.go(core.other(i), core.path_of(P(i), e)) end
    end },
    -- bookmarks
    { id = "bm_add", keys = { "ba" }, title = "keep this place as a bookmark", run = function(i)
        core.input("Bookmark name:", vim.fn.fnamemodify(P(i).dir, ":t"), function(n)
            local list = bm_read()
            list[#list + 1] = { name = n, path = P(i).dir }
            bm_write(list)
            core.toast("kept: " .. n)
        end)
    end },
    { id = "bm_list", keys = { "bl" }, title = "bookmarks: go to one", run = function(i)
        bm_pick(bm_all(), "Bookmark", function(b) core.go(i, b.path) end)
    end },
    { id = "bm_delete", keys = { "bd" }, title = "delete a bookmark", run = function()
        local kept = vim.tbl_filter(function(b) return b.kept end, bm_all())
        bm_pick(kept, "Delete bookmark", function(b)
            bm_write(vim.tbl_filter(function(x) return not (x.name == b.name and x.path == b.path) end, bm_read()))
        end)
    end },
    { id = "bm_rename", keys = { "br" }, title = "rename a bookmark", run = function()
        local kept = vim.tbl_filter(function(b) return b.kept end, bm_all())
        bm_pick(kept, "Rename bookmark", function(b)
            core.input("New name:", b.name, function(n)
                local list = bm_read()
                for _, x in ipairs(list) do if x.name == b.name and x.path == b.path then x.name = n end end
                bm_write(list)
            end)
        end)
    end },
    -- find
    { id = "find_files", keys = { "ff" }, title = "find files (lvim-picker) from this directory", run = function(i) M.find(i, "files") end },
    { id = "find_grep", keys = { "fg" }, title = "grep (lvim-picker) from this directory", run = function(i) M.find(i, "grep") end },
    -- tabs
    { id = "tab_new", keys = { "tN" }, title = "a new tab", run = function() ui().new_tab() end },
    { id = "tab_next", keys = { "tn" }, title = "the next tab", run = function() ui().switch_tab(S().tab % #S().tabs + 1) end },
    { id = "tab_prev", keys = { "tp" }, title = "the previous tab", run = function() ui().switch_tab((S().tab - 2) % #S().tabs + 1) end },
    { id = "tab_close", keys = { "td" }, title = "close the tab", run = function() ui().close_tab() end },
    { id = "instances", keys = { "ti" }, title = "the other running lvc: go to its directory, bring it here, copy / move the marked to it", run = function(i)
        local inst = require("lvim-commander.instances")
        inst.peers(function(peers)
            if #peers == 0 then return core.toast("no other lvc runs") end
            local function tilde(p) return (p:gsub("^" .. vim.pesc(vim.env.HOME or "\0"), "~")) end
            local items = vim.tbl_map(function(p) return ("%d   %s | %s"):format(p.pid, tilde(p.left), tilde(p.right)) end, peers)
            core.select(items, "Other lvc", function(_, n)
                local peer = peers[n]
                local dir = inst.dir_of(peer)
                local acts = { ("Go to its directory (%s)"):format(tilde(dir)), "Bring it to this directory", "Copy the marked into its directory", "Move the marked into its directory" }
                core.select(acts, "lvc " .. peer.pid, function(_, k)
                    if k == 1 then
                        if vim.fn.isdirectory(dir) == 1 then core.go(i, dir) else core.toast("not a directory here: " .. dir, vim.log.levels.WARN) end
                    elseif k == 2 then
                        if P(i).remote or P(i).trash then return core.toast("this panel is not a folder of this machine", vim.log.levels.WARN) end
                        inst.send(peer.pid, { "cd " .. P(i).dir }, function(ok, err) if not ok then core.toast(err, vim.log.levels.ERROR) end end)
                    else
                        ops.transfer(i, k == 3 and "copy" or "move", dir)
                    end
                end)
            end)
        end)
    end },
    { id = "tab_rename", keys = { "te", "oR" }, title = "rename the tab (empty: the directory's name again)", run = function()
        vim.ui.input({ prompt = "Tab name ", default = S().tabs[S().tab].name or "" }, function(v)
            if v ~= nil then ui().rename_tab(v) end
        end)
    end },
    { id = "tab_left", keys = { "t<" }, title = "move the tab left", run = function() ui().move_tab(-1) end },
    { id = "tab_right", keys = { "t>" }, title = "move the tab right", run = function() ui().move_tab(1) end },
    -- remote files (the remote plugin)
    { id = "remote_connect", keys = { "rc" }, title = "remote: connect (the connections list)", run = function(i) require("lvim-commander.remote").connect(i) end },
    { id = "remote_list", keys = { "rl" }, title = "remote: connect (the connections list)", run = function(i) require("lvim-commander.remote").connect(i) end },
    { id = "remote_add", keys = { "ra" }, title = "remote: a new connection (written into the shared file)", run = function() require("lvim-commander.remote").add() end },
    { id = "remote_edit", keys = { "re" }, title = "remote: change the connections (opens the file)", run = function() require("lvim-commander.remote").edit() end },
    { id = "remote_delete", keys = { "rd" }, title = "remote: delete a connection", run = function() require("lvim-commander.remote").remove() end },
    { id = "remote_disconnect", keys = { "rx" }, title = "remote: disconnect and come back", run = function(i) require("lvim-commander.remote").disconnect(i) end },
    { id = "remote_local", keys = { "gG" }, title = "from a remote back to your own folders", run = function(i) require("lvim-commander.remote").disconnect(i) end },
    -- the devices plugin
    { id = "devices", keys = { "gd" }, title = "devices: disks, mounts, phones (mount, go into)", run = function(i)
        require("lvim-commander.instructions").run("lvim-fuzzy-plugin-devices", "devices", {}, i)
    end },
    { id = "connect_uri", keys = { "gC" }, title = "connect to smb:// sftp:// ftp:// dav:// with gvfs", run = function(i)
        require("lvim-commander.instructions").run("lvim-fuzzy-plugin-devices", "connect_ask", {}, i)
    end },
    -- the shell
    { id = "command", keys = { "ax", ":" }, title = "run a command in this directory", run = function(i)
        core.input(P(i).dir .. " $", "", function(cmd)
            vim.cmd("botright new")
            vim.fn.jobstart({ vim.o.shell, "-ic", cmd .. "; echo; read -k 1 '?-- press a key --' 2>/dev/null || read -n 1 -p '-- press a key --'" }, { term = true, cwd = P(i).dir })
            vim.cmd("startinsert")
        end)
    end },
    { id = "shell", keys = { "as", "<C-o>" }, title = "a shell in this directory", run = function(i)
        vim.cmd("botright new")
        vim.fn.jobstart({ vim.o.shell }, { term = true, cwd = P(i).dir })
        vim.cmd("startinsert")
    end },
    -- git (the git plugin)
    { id = "git_stage", keys = { "xaa" }, title = "git: stage", run = function(i) require("lvim-commander.git").files(i, "stage") end },
    { id = "git_unstage", keys = { "xau" }, title = "git: unstage", run = function(i) require("lvim-commander.git").files(i, "unstage") end },
    { id = "git_discard", keys = { "xad" }, title = "git: discard the changes (asks)", run = function(i) require("lvim-commander.git").destructive(i, "discard") end },
    { id = "git_remove", keys = { "xar" }, title = "git: remove (asks)", run = function(i) require("lvim-commander.git").destructive(i, "remove") end },
    { id = "git_ignore", keys = { "xai" }, title = "git: ignore", run = function(i) require("lvim-commander.git").ignore(i) end },
    { id = "git_stage_all", keys = { "xaA" }, title = "git: stage all", run = function(i) require("lvim-commander.git").simple(i, "stage_all") end },
    { id = "git_unstage_all", keys = { "xaU" }, title = "git: unstage all", run = function(i) require("lvim-commander.git").simple(i, "unstage_all") end },
    { id = "git_commit", keys = { "xcc" }, title = "git: commit (asks the message)", run = function(i) require("lvim-commander.git").commit(i, false) end },
    { id = "git_amend", keys = { "xca" }, title = "git: amend", run = function(i) require("lvim-commander.git").commit(i, true) end },
    { id = "git_diff", keys = { "xdd" }, title = "git: diff of the item", run = function(i) require("lvim-commander.git").diff(i, false) end },
    { id = "git_diff_staged", keys = { "xds" }, title = "git: staged diff of the item", run = function(i) require("lvim-commander.git").diff(i, true) end },
    { id = "git_log", keys = { "xdl" }, title = "git: log of the item", run = function(i) require("lvim-commander.git").log(i, false) end },
    { id = "git_log_repo", keys = { "xdL" }, title = "git: log of the repository", run = function(i) require("lvim-commander.git").log(i, true) end },
    { id = "git_branches", keys = { "xbl" }, title = "git: branches (Enter switches)", run = function(i) require("lvim-commander.git").branches(i) end },
    { id = "git_new_branch", keys = { "xbn" }, title = "git: new branch", run = function(i) require("lvim-commander.git").new_branch(i) end },
    { id = "git_fetch", keys = { "xpf" }, title = "git: fetch", run = function(i) require("lvim-commander.git").simple(i, "fetch") end },
    { id = "git_pull", keys = { "xpp" }, title = "git: pull (fast-forward only)", run = function(i) require("lvim-commander.git").simple(i, "pull") end },
    { id = "git_push", keys = { "xpP" }, title = "git: push", run = function(i) require("lvim-commander.git").simple(i, "push") end },
    { id = "git_stash", keys = { "xss" }, title = "git: stash", run = function(i) require("lvim-commander.git").simple(i, "stash_push") end },
    { id = "git_stashes", keys = { "xsl" }, title = "git: stashes (Enter pops)", run = function(i) require("lvim-commander.git").stashes(i) end },
    { id = "git_progress", keys = { "xm" }, title = "git: merge / rebase in progress (continue, abort, resolve)", run = function(i) require("lvim-commander.git").in_progress(i) end },
    { id = "git_move", keys = { "xam" }, title = "git: move / rename", run = function(i) require("lvim-commander.git").move(i) end },
    { id = "git_tags", keys = { "xtl" }, title = "git: tags (Enter shows)", run = function(i) require("lvim-commander.git").tags(i) end },
    { id = "git_new_tag", keys = { "xtn" }, title = "git: new tag (a message after a space makes it annotated)", run = function(i) require("lvim-commander.git").new_tag(i) end },
    { id = "git_modules", keys = { "xSl" }, title = "git: submodules (Enter goes in)", run = function(i) require("lvim-commander.git").modules(i) end },
    { id = "git_modules_update", keys = { "xSu" }, title = "git: update the submodules", run = function(i) require("lvim-commander.git").update_modules(i, false) end },
    { id = "git_modules_update_all", keys = { "xSU" }, title = "git: update all the submodules", run = function(i) require("lvim-commander.git").update_modules(i, true) end },
    { id = "git_read", keys = { "xR" }, title = "git: read again", run = function(i) require("lvim-commander.git").read(i) end },
    { id = "cd_choice", keys = { "op" }, title = "cd Neovim to this directory and close", run = function(i)
        local dir = P(i).dir
        if P(i).remote or P(i).trash then return core.toast("choose a folder of this machine", vim.log.levels.WARN) end
        ui().close()
        vim.cmd("cd " .. vim.fn.fnameescape(dir))
        core.toast("cd " .. dir)
    end },
    { id = "notifications", keys = { "oi" }, title = "the list of notifications", run = function()
        local out = {}
        local names = { [vim.log.levels.DEBUG] = "debug", [vim.log.levels.INFO] = "info", [vim.log.levels.WARN] = "warn", [vim.log.levels.ERROR] = "error" }
        for i = #(core.history or {}), 1, -1 do
            local h = core.history[i]
            out[#out + 1] = ("%s  %-5s %s"):format(h.time, names[h.level] or "info", h.text)
        end
        if #out == 0 then return core.toast("no notifications yet") end
        require("lvim-commander.dialog").text("Notifications", table.concat(out, "\n"))
    end },
    { id = "settings", keys = { "oS" }, title = "settings (kept)", run = function() require("lvim-commander.settings").panel() end },
    { id = "sync", keys = { "vb" }, title = "synchronized browsing: the other panel follows", run = function()
        S().sync = not S().sync
        core.toast(S().sync and "synchronized browsing on" or "synchronized browsing off")
    end },
    -- help / menu
    { id = "help", keys = { "?", "g?" }, title = "every key", run = function()
        require("lvim-commander.dialog").table("Commander keymaps", help_items(), { "q", "<Esc>", "?" })
    end },
    { id = "menu", keys = { "oo" }, title = "the menu: every operation and user action", run = function(i)
        local items, run = {}, {}
        for _, c in ipairs(M.list) do
            items[#items + 1] = c.title .. "   (" .. table.concat(core.config.keys[c.id] or c.keys, " ") .. ")"
            run[#run + 1] = function() c.run(i) end
        end
        for _, a in ipairs(core.config.actions or {}) do
            items[#items + 1] = (a.title or a.id or "action") .. "   (action)"
            run[#run + 1] = function() run_action(a, i) end
        end
        core.select(items, "Menu", function(_, n) run[n]() end, { filter = true })
    end },
}

for k = 1, 9 do
    M.list[#M.list + 1] = { id = "tab_" .. k, keys = { "t" .. k }, title = "go to tab " .. k, run = function() ui().switch_tab(k) end }
end

--- The input mode of lvc: typing filters the panel fuzzily, live, in the filter row. Enter keeps the filter and leaves the mode, Esc clears it
--- and leaves; Backspace and Ctrl-u edit; Ctrl-j / Ctrl-k (the arrows) move the selection over the matches.
---@param idx integer
function M.input_mode(idx)
    local s = S()
    local p = P(idx)
    s.typing = idx
    while S() == s do
        core.refresh()
        vim.cmd("redraw")
        local ok, ch = pcall(vim.fn.getcharstr)
        if not ok then
            break
        end
        if ch == "\r" then
            break
        elseif ch == "\27" then
            p.query = ""
            break
        elseif ch == "\127" or ch == "\8" or ch == vim.api.nvim_replace_termcodes("<BS>", true, false, true) then
            p.query = vim.fn.strcharpart(p.query, 0, math.max(0, vim.fn.strchars(p.query) - 1))
            p.sel, p.top = 1, 1
        elseif ch == "\21" then -- Ctrl-u
            p.query, p.sel, p.top = "", 1, 1
        elseif ch == "\10" or ch == vim.api.nvim_replace_termcodes("<Down>", true, false, true) then -- Ctrl-j / Down
            p.sel = math.min(#core.rows(p), p.sel + 1)
        elseif ch == "\11" or ch == vim.api.nvim_replace_termcodes("<Up>", true, false, true) then -- Ctrl-k / Up
            p.sel = math.max(1, p.sel - 1)
        elseif ch:byte(1) and ch:byte(1) >= 32 and ch:byte(1) ~= 128 then
            p.query = p.query .. ch
            p.sel, p.top = 1, 1
        end
    end
    if S() == s then
        s.typing = nil
        core.refresh()
    end
end

--- Find files / grep from the panel's directory; the panel goes to the result.
---@param idx integer
---@param kind "files"|"grep"
function M.find(idx, kind)
    local picker = require("lvim-picker")
    local dir = P(idx).dir
    local was = vim.fn.getcwd()
    local function back()
        pcall(vim.api.nvim_set_current_dir, was)
    end
    pcall(vim.api.nvim_set_current_dir, dir)
    picker[kind]({
        on_confirm = function(it)
            back()
            local path = type(it) == "table" and it.path or tostring(it)
            if not path then return end
            path = vim.fn.fnamemodify(path, ":p")
            if S() then
                core.go(idx, vim.fn.fnamemodify(path, ":h"), vim.fn.fnamemodify(path, ":t"))
            end
        end,
        on_cancel = back,
    })
end

--- Run a command by its id on panel `idx`.
---@param id string
---@param idx integer
function M.run_by_id(id, idx)
    for _, c in ipairs(M.list) do
        if c.id == id then
            return c.run(idx)
        end
    end
end

--- The groups of the keys: the first letter and the footer legend shown while the second key is awaited.
local GROUPS = { t = "tabs", m = "marks", a = "actions", y = "yank", p = "paste", f = "find", g = "go", o = "operations", b = "bookmarks", v = "view", x = "git", r = "remote" }

--- The panel window of block `idx`.
---@param idx integer
---@return table?
local function panel_of(idx)
    for _, pan in ipairs((S().st and S().st.panels) or {}) do
        if pan.id == (idx == 2 and "right" or "left") then
            return pan
        end
    end
end

--- A click on a row of either panel selects it and makes that panel the active one (a double click enters it). The key map of the
--- FOCUSED panel receives the click even when it lands on the other one, so the window under the mouse is looked up here.
---@param double boolean
local function click(double)
    local pos = vim.fn.getmousepos()
    local s = S()
    for idx = 1, 2 do
        local pan = panel_of(idx)
        if pan and pos.winid == pan.win then
            M.select_row(idx, pos.line)
            if s.st and s.st.focus_block then
                s.st.focus_block(idx == 2 and "right" or "left")
            end
            if double and pos.line >= 2 and core.rows(P(idx))[(P(idx).top or 1) + pos.line - 2] then
                enter(idx)
            end
            return
        end
    end
    require("lvim-utils.mouse").region_press(pos) -- the chrome (the divider, the bars) may claim it
end

--- A click on buffer line `line` of panel `idx` (the surface calls it): the row is selected, the panel becomes the active one.
---@param idx integer
---@param line integer
function M.select_row(idx, line)
    local s = S()
    if not s then
        return
    end
    s.active = idx
    core.hooks.retitle()
    local p = P(idx)
    local row = (p.top or 1) + line - 2 -- the filter row is the buffer's first line
    if line >= 2 and core.rows(p)[row] then
        p.sel = row
    end
    core.refresh()
end

--- The labels of the group bars, as lvc's (short: the whole bar of a group fits one row), and the order of the buttons in each group.
local SHORT = {
    tab_new = "new tab", tab_next = "next tab", tab_prev = "previous tab", tab_close = "close tab", tab_rename = "rename tab", tab_left = "tab left",
    tab_right = "tab right", tab_1 = "tab number", instances = "other lvc",
    mark_all = "mark all", mark_invert = "invert marks", mark_glob = "mark glob", unmark_glob = "unmark glob",
    open_with = "open with", compress = "compress", extract = "extract", chmod = "mode", chown = "owner", symlink = "symlink", retarget = "retarget", command = "run command", shell = "shell",
    undo = "undo", redo = "redo", restore = "restore", empty_trash = "empty trash", purge = "delete for good", quit = "quit",
    yank = "copy files", cut = "cut files", clip_path = "copy path", clip_name = "copy name", clip_dir = "copy dir",
    paste = "paste here", paste_other = "paste other", paste_link = "paste symlinks", paste_hard = "paste hardlinks", paste_renamed = "paste renamed",
    paste_copy = "paste copies", paste_clipboard = "paste clipboard", show_buffer = "show buffer", clear_buffer = "clear buffer",
    find_files = "find files", find_grep = "grep",
    top = "top", ["goto"] = "directory", trash_view = "trash", back = "back", forward = "forward", other_there = "send dir", other_here = "same place",
    remote_local = "my computer", remote_disconnect = "disconnect", devices = "devices", connect_uri = "connect", help = "help",
    copy = "copy", move = "move", reload = "refresh", rename = "rename", new = "new", edit = "edit", trash = "trash", delete = "erase",
    menu = "menu", jobs = "tasks", settings = "settings", cd_choice = "cd to the choice", notifications = "notifications",
    bm_add = "add", bm_delete = "delete", bm_list = "list", bm_rename = "rename",
    quick = "quick view", play = "play", preview_pos = "preview above", viewer = "view file", info = "file info", zoom = "zoom", compare = "compare", sync = "sync browsing", columns = "columns", hidden = "hidden", sort = "sort",
    reverse = "reverse", diff_files = "diff files", swap = "swap panels", long = "long view", hints = "hide bar",
    remote_connect = "connections", remote_list = "list", remote_add = "new", remote_edit = "change", remote_delete = "delete",
    git_stage = "add", git_unstage = "unstage", git_discard = "discard", git_remove = "remove", git_ignore = "ignore", git_stage_all = "add all",
    git_unstage_all = "unstage all", git_commit = "commit", git_amend = "amend", git_diff = "diff", git_diff_staged = "staged diff", git_log = "log",
    git_log_repo = "repo log", git_branches = "list", git_new_branch = "new", git_fetch = "fetch", git_pull = "pull", git_push = "push",
    git_stash = "stash", git_stashes = "list", git_progress = "in progress", git_read = "refresh", git_move = "move", git_tags = "list", git_new_tag = "new", git_modules = "list", git_modules_update = "update", git_modules_update_all = "update all",
}

--- The order of a group's buttons (the first level), as lvc's bar: ids; the commands not named follow in the order of the registry.
local ORDER = {
    t = { "tab_new", "tab_next", "tab_prev", "tab_close", "tab_rename", "tab_left", "tab_right", "tab_1", "instances" },
    m = { "mark_all", "mark_invert", "mark_glob", "unmark_glob" },
    a = { "open_with", "compress", "extract", "chmod", "chown", "symlink", "retarget", "command", "undo", "redo", "shell", "restore", "empty_trash", "quit" },
    y = { "yank", "cut", "clip_path", "clip_name", "clip_dir" },
    p = { "paste", "paste_other", "paste_link", "paste_hard", "paste_renamed", "paste_copy", "paste_clipboard", "show_buffer", "clear_buffer" },
    f = { "find_files", "find_grep" },
    g = { "top", "goto", "trash_view", "back", "forward", "other_there", "other_here", "help", "remote_local", "devices", "connect_uri" },
    o = { "copy", "move", "reload", "tab_rename", "rename", "other_here", "new", "edit", "trash", "delete", "menu", "jobs", "cd_choice", "notifications", "settings" },
    b = { "bm_add", "bm_delete", "bm_list", "bm_rename" },
    r = { "remote_connect", "remote_list", "remote_add", "remote_edit", "remote_delete" },
    v = { "quick", "play", "preview_pos", "info", "zoom", "viewer", "compare", "sync", "columns", "long", "hidden", "sort", "reverse", "swap", "reload", "hints", "diff_files" },
}
--- The first-level buttons of the git group, in lvc's order (the sub-groups, then the one command of a group of its own).
local XORDER = { "R", "a", "c", "d", "b", "p", "s", "t", "S", "m" }

--- The names of the sub-groups of a group (the keys after the group's letter that open a second level), as lvc's bar shows them.
local SUB = { xa = "files", xc = "commit", xd = "inspect", xb = "branch", xp = "sync", xs = "stash", xt = "tags", xS = "modules" }

--- Put the cursor on the footer bar. False when there is none to go to.
---@param st table?
---@return boolean
local function focus_footer(st)
    for i, sec in ipairs(st and st.sectors or {}) do
        if sec.kind == "bar" and sec.where == "footer" then
            st.focus_sector(i)
            return true
        end
    end
    return false
end

--- What choosing the group button for `seq` does: back to the panel (which restores the main bar), then the command
--- those keys name, or the next level of the group.
---@param seq string
---@param hits { c: table, k: string }[]
---@return fun()
local function chord_choice(seq, hits)
    return function()
        vim.schedule(function()
            local s = S()
            if not (s and s.st) then
                return
            end
            local idx = s.active
            s.st.focus_block(idx == 2 and "right" or "left")
            for _, hit in ipairs(hits) do
                if hit.k == seq then
                    return hit.c.run(idx)
                end
            end
            M.read_chord(idx, seq)
        end)
    end
end

--- Read a chord of a group key by key: after each key the footer shows what can follow (a command, or a sub-group of them), Esc leaves. The
--- command whose keys are exactly what was typed runs on panel `idx`; a key that continues nothing ends it.
---@param idx integer
---@param letter string
function M.read_chord(idx, letter)
    local st = S().st
    S().group_bar = nil
    local seq = letter
    while true do
        -- what can follow `seq`: the next character of every key that starts with it, in the order of the commands
        local order, nexts = {}, {}
        for _, c in ipairs(M.list) do
            for _, k in ipairs(core.config.keys[c.id] or c.keys) do
                if #k > #seq and k:sub(1, #seq) == seq then
                    local ch = k:sub(#seq + 1, #seq + 1)
                    if not nexts[ch] then
                        nexts[ch] = {}
                        order[#order + 1] = ch
                    end
                    table.insert(nexts[ch], { c = c, k = k })
                end
            end
        end
        -- the first level of the git group is in lvc's order
        if seq == "x" then
            local rank = {}
            for i, ch in ipairs(XORDER) do
                rank[ch] = i
            end
            table.sort(order, function(a, b)
                return (rank[a] or 99) < (rank[b] or 99)
            end)
        end
        -- the first level of a group is lvc's buttons, in lvc's order (the other commands are still there, typed)
        if #seq == 1 and ORDER[seq] then
            local keep = {}
            for _, id in ipairs(ORDER[seq]) do
                keep[id] = true
            end
            local kept = {}
            for _, ch in ipairs(order) do
                for _, hit in ipairs(nexts[ch]) do
                    if keep[hit.c.id] or not (#hit.k == #seq + 1) then
                        kept[#kept + 1] = ch
                        break
                    end
                end
            end
            order = kept
        end
        if #seq == 1 and ORDER[seq] then
            local rank = {}
            for i, id in ipairs(ORDER[seq]) do
                rank[id] = i
            end
            local function pos(ch)
                local best = 1000
                for _, hit in ipairs(nexts[ch]) do
                    best = math.min(best, rank[hit.c.id] or 500)
                end
                return best
            end
            table.sort(order, function(a, b)
                local pa, pb = pos(a), pos(b)
                if pa ~= pb then
                    return pa < pb
                end
                return a < b
            end)
        end
        local items = {}
        -- what makes no sense now is not offered, as lvc's bar: the trash's commands only in the trash, `G` only on a remote
        local pn = S().panels[idx]
        local in_trash, on_remote = pn.trash and true or false, pn.remote and true or false
        local gs = pn.git and pn.git.state
        local busy = gs ~= nil and gs ~= vim.NIL and gs ~= ""
        -- what has something to act on now, as lvc's bar: a sound or a video to play, an archive to unpack, a link to retarget,
        -- files in the buffer, another tab, a step to undo, a place to go back to …
        local only = { restore = in_trash, empty_trash = in_trash, remote_local = on_remote, git_progress = busy }
        do
            local e = core.current(idx)
            local file = e and not e.up and not e.dir and e or nil
            local here = not pn.remote and not pn.trash
            local okp, lp = pcall(require, "lvim-player")
            only.play = (here and file and okp and lp.kind(core.path_of(pn, file)) ~= nil) and true or false
            local name = file and file.name:lower() or ""
            only.extract = (file and (name:match("%.zip$") or name:match("%.tar$") or name:match("%.t[gbx]z$") or name:match("%.tar%.%w+$")
                or name:match("%.gz$") or name:match("%.bz2$") or name:match("%.xz$") or name:match("%.zst$") or name:match("%.7z$")
                or name:match("%.rar$") or name:match("%.jar$") or name:match("%.deb$") or name:match("%.rpm$"))) and true or false
            only.retarget = (here and e and not e.up and (e.kind == "link" or (e.target and e.target ~= vim.NIL))) and true or false
            only.viewer = file and true or false
            only.info = (e and not e.up) and true or false
            local any = #core.targets(idx) > 0
            for _, id in ipairs({ "chmod", "chown", "symlink", "compress", "yank", "cut", "clip_path", "clip_name" }) do
                only[id] = any
            end
            local full = ops.buffer_full()
            for _, id in ipairs({ "paste", "paste_other", "paste_copy", "paste_link", "paste_hard", "paste_renamed", "show_buffer", "clear_buffer" }) do
                only[id] = full
            end
            local marked = next(pn.marks or {}) ~= nil
            only.unmark_glob = marked
            local tabs = #S().tabs > 1
            for _, id in ipairs({ "tab_next", "tab_prev", "tab_close", "tab_left", "tab_right", "tab_1" }) do
                only[id] = tabs
            end
            only.back = (pn.hpos or 0) > 0
            only.forward = pn.hist ~= nil and (pn.hpos or 0) + 2 <= #pn.hist
            only.undo = #(S().undo or {}) > 0
            only.redo = #(S().redo or {}) > 0
            local kept = vim.tbl_filter(function(b)
                return b.kept
            end, bm_all())
            only.bm_delete, only.bm_rename = #kept > 0, #kept > 0
        end
        for _, ch in ipairs(order) do
            local g = nexts[ch]
            if #g == 1 and #seq == 1 and only[g[1].c.id] == false then
                g = {}
            end
            local key, name = ch, nil
            if #g == 0 then
                name = nil
            elseif #g == 1 and #g[1].k == #seq + 1 then
                local c = g[1].c
                if c.id:match("^tab_%d$") then
                    if c.id == "tab_1" then
                        key, name = "1-9", "go to tab"
                    end
                else
                    name = SHORT[c.id] or c.title:gsub("^[%w]+: ", ""):gsub("%s*%b()", ""):sub(1, 18)
                end
            else
                name = SUB[seq .. ch] or "…"
            end
            if name then
                local item = { key = key, name = name }
                -- chosen on the bar (`<C-j>` down to it, then <CR> or a click): as typing its key
                if key == ch then
                    item.run = chord_choice(seq .. ch, nexts[ch])
                end
                items[#items + 1] = item
            end
        end
        if st and st.set_footer and #items > 0 and core.config.key_hints ~= false then
            pcall(st.set_footer, { bars = { { items = items } } })
            vim.cmd("redraw") -- the screen is not drawn while a key is awaited
        end
        local ok, ch = pcall(vim.fn.getcharstr)
        if not ok or ch == "\27" or ch == "" then
            break
        end
        -- down onto the group's bar, to scroll along it and choose there; it stays until the panel is entered again
        if ch == vim.keycode("<C-j>") and focus_footer(st) then
            S().group_bar = true
            return
        end
        if not nexts[ch] then
            break -- a key that continues nothing ends the chord (it is not typed into the panel: its buffer cannot be changed)
        end
        seq = seq .. ch
        local run
        for _, hit in ipairs(nexts[ch]) do
            if hit.k == seq then
                run = hit.c
            end
        end
        if run then
            if st and st.set_footer then
                pcall(st.set_footer, { bars = { { items = require("lvim-commander.ui").footer_items() } } })
            end
            return run.run(idx)
        end
    end
    if st and st.set_footer then
        pcall(st.set_footer, { bars = { { items = require("lvim-commander.ui").footer_items() } } })
    end
end

--- Bind every command's keys on panel `idx` (`map(keys, fn)` is the surface's binder), the mouse, and the group prefixes: pressing a
--- group's letter shows that group's keys in the footer until the next key.
---@param map fun(keys: string|string[], fn: function)
---@param idx integer
function M.bind(map, idx)
    for _, c in ipairs(M.list) do
        -- a two-key chord of a group is answered by the group's prefix below (it reads the second key itself, so the footer can say what
        -- the keys are); everything else is bound as it is
        local keys = vim.tbl_filter(function(k)
            return not (#k >= 2 and not k:match("^<") and GROUPS[k:sub(1, 1)])
        end, core.config.keys[c.id] or c.keys)
        if #keys > 0 then
            map(keys, function()
                c.run(idx)
            end)
        end
    end
    for _, a in ipairs(core.config.actions or {}) do
        if a.key then
            map(type(a.key) == "table" and a.key or { a.key }, function()
                run_action(a, idx)
            end)
        end
    end
    map({ "<LeftMouse>" }, function()
        click(false)
    end)
    map({ "<2-LeftMouse>" }, function()
        click(true)
    end)
    map({ "<ScrollWheelDown>" }, function()
        move(idx, 3)
    end)
    map({ "<ScrollWheelUp>" }, function()
        move(idx, -3)
    end)
    -- the group prefixes: the following keys are read here (one or two more), the footer saying what each can be
    for letter in pairs(GROUPS) do
        map({ letter }, function()
            M.read_chord(idx, letter)
        end)
    end
end

return M
