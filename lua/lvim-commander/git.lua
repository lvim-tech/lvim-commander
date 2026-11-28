--- git in the commander, through the git plugin (`lvim-fuzzy-plugin-git`): the marks column and the branch bar of a panel, and the
--- operations of the `x` group. The plugin knows git; this side draws and asks.
---@module "lvim-commander.git"

local core = require("lvim-commander.core")
local plugins = require("lvim-commander.plugins")

local M = {}

local GIT = "lvim-fuzzy-plugin-git"

local function S()
    return core.S
end

--- Read the work tree state of a panel's directory (async) and redraw.
---@param idx integer
function M.read(idx)
    local s = S()
    local p = s and s.panels[idx]
    if not p or p.trash then
        return
    end
    local dir = p.dir
    plugins.call(GIT, "status", { dir = dir }, function(ins)
        local cur = S()
        if not (cur and cur.panels[idx] == p and p.dir == dir) then
            return
        end
        p.git = (ins and ins.repo) and ins or nil
        core.refresh()
    end)
end

--- The work tree state of any directory (the quick view's folder is no panel of the two): `cb(state or nil)` when the plugin has answered.
---@param dir string
---@param cb fun(state: table?)
function M.read_dir(dir, cb)
    plugins.call(GIT, "status", { dir = dir }, function(ins)
        cb((ins and ins.repo) and ins or nil)
    end)
end

--- The two letters (`x`, `y` as in `git status -s`) of an entry of the panel, or nil.
---@param p LvimCommanderPanel
---@param e table
---@return string?, string?
function M.mark(p, e)
    local g = p.git
    if not g or e.up then
        return nil
    end
    local rel = (p.dir .. "/" .. e.name):sub(#g.root + 2)
    local f = g.files[rel]
    if f then
        return f.x, f.y
    end
    if e.dir then
        -- a folder takes the heaviest letters of what is in it
        local prefix = rel .. "/"
        local x, y
        for path, m in pairs(g.files) do
            if path:sub(1, #prefix) == prefix then
                if m.x ~= " " and m.x ~= "?" and m.x ~= "!" then
                    x = x or m.x
                end
                if m.y ~= " " then
                    y = (y == nil or m.y == "U") and m.y or y
                end
            end
        end
        if x or y then
            return x or " ", y or " "
        end
    end
    return nil
end

--- The colours of the letters of a mark and the parts of the bar are the git plugin's (`meta`): lvc draws with the very same tables.
---@return table
local function meta()
    return require("lvim-commander.meta").git() or {}
end

---@param name string?
---@return string
local function group(name)
    return name and require("lvim-commander.highlights").group(name:match("^%S+")) or "Normal"
end

--- The group of the index's letter (the first one: it goes into the next commit).
---@param ch string
---@return string
function M.x_hl(ch)
    local x = meta().x
    return x and group(x.chars[ch] or x.default) or "Normal"
end

--- The group of the work tree's letter (the second one).
---@param ch string
---@return string
function M.y_hl(ch)
    local y = meta().y
    return y and group(y.chars[ch] or y.default) or "Normal"
end

--- The branch segment of the path bar: ` main ↑2 ↓1 +s ~c ?u !x`.
---@param p LvimCommanderPanel
---@return string?
--- The bar's git part in segments `{ text, colour }` (the colour names are lvc's: magenta for the branch, green staged, yellow changed, teal
--- untracked, red conflicts): the plain text is `M.bar`.
---@param p table
---@return { [1]: string, [2]: string }[]?
function M.bar_segments(p)
    local g = p.git
    if not g then
        return nil
    end
    -- as the git plugin gives it to lvc (its `meta` says the colours): the branch glyph and name, a state, ahead, behind, the counts
    local bar = meta().bar
    if not bar then
        return nil
    end
    local function colour(c)
        return (c:match("^%S+"))
    end
    local out = { { " \u{e0a0} " .. (g.branch or (g.oid and ("(" .. g.oid:sub(1, 7) .. ")")) or "?"), colour(bar.branch) } }
    if g.state and g.state ~= vim.NIL then
        out[#out + 1] = { " " .. tostring(g.state):upper(), colour(bar.state) }
    end
    if (g.ahead or 0) > 0 then
        out[#out + 1] = { " ↑" .. g.ahead, colour(bar.ahead) }
    end
    if (g.behind or 0) > 0 then
        out[#out + 1] = { " ↓" .. g.behind, colour(bar.behind) }
    end
    local c = g.counts or {}
    for _, spec in ipairs(bar.counts) do
        if (c[spec[1]] or 0) > 0 then
            out[#out + 1] = { " " .. spec[2] .. c[spec[1]], colour(spec[3]) }
        end
    end
    return out
end

function M.bar(p)
    local segs = M.bar_segments(p)
    if not segs then
        return nil
    end
    local out = {}
    for _, sg in ipairs(segs) do
        out[#out + 1] = sg[1]
    end
    return (table.concat(out):gsub("^ ", ""))
end

--- A text (a commit, …) in the shared viewer; `ft` colours it.
---@param title string
---@param text string
---@param ft? string
local function show(title, text, ft)
    require("lvim-commander.dialog").text(title, text, ft)
end

---@param idx integer
---@return string?
local function dir_of(idx)
    local p = S().panels[idx]
    if not p.git then
        core.toast("not in a git work tree", vim.log.levels.WARN)
        return nil
    end
    return p.dir
end

--- Run a plugin verb in the panel's work tree, tell how it ended, read the state again.
---@param idx integer
---@param verb string
---@param extra? table
local function run(idx, verb, extra)
    local dir = dir_of(idx)
    if not dir then
        return
    end
    plugins.call(GIT, "run", vim.tbl_extend("force", { dir = dir, verb = verb }, extra or {}), function(ins, err)
        if err then
            core.toast(err, vim.log.levels.ERROR)
        elseif ins and ins.text and ins.text ~= "" then
            core.toast(verb .. ": " .. ins.text:gsub("\n.*", ""))
        else
            core.toast(verb .. ": done")
        end
        for i = 1, 2 do
            core.load(i, (core.current(i) or {}).name)
        end
    end)
end

--- Relative paths of the targets in the work tree.
---@param idx integer
---@return string[]
local function rels(idx)
    local g = S().panels[idx].git
    local out = {}
    for _, t in ipairs(core.targets(idx)) do
        out[#out + 1] = t.path:sub(#g.root + 2)
    end
    return out
end

---@param idx integer
---@param verb "stage"|"unstage"
function M.files(idx, verb)
    if dir_of(idx) then
        run(idx, verb, { paths = rels(idx) })
    end
end

---@param idx integer
---@param verb "discard"|"remove"
function M.destructive(idx, verb)
    if not dir_of(idx) then
        return
    end
    core.select({ "Yes", "No" }, (verb == "discard" and "Discard the changes of" or "Remove") .. " the selected?", function(c)
        if c == "Yes" then
            run(idx, verb, { paths = rels(idx) })
        end
    end)
end

---@param idx integer
---@param verb "stage_all"|"unstage_all"|"fetch"|"pull"|"push"|"stash_push"
function M.simple(idx, verb)
    if dir_of(idx) then
        run(idx, verb)
    end
end

---@param idx integer
---@param amend boolean
function M.commit(idx, amend)
    if not dir_of(idx) then
        return
    end
    core.input(amend and "Amend message:" or "Commit message:", "", function(msg)
        run(idx, amend and "amend" or "commit", { message = msg })
    end)
end

--- The diff of the target in a window with hunk keys, as lvc's viewer has them: `]` / `[` next / previous hunk, `s` stage the hunk, `u`
--- unstage it (in the staged diff), `d` give it up (asks), `<Tab>` the work tree's diff ⇄ the staged one, `q` close. The diff is read again
--- after each action and the window closes when nothing is left.
---@param idx integer
---@param staged boolean
function M.diff(idx, staged)
    local dir = dir_of(idx)
    if not dir then
        return
    end
    local t = core.targets(idx)[1]
    local path = t and t.path:sub(#S().panels[idx].git.root + 2) or nil
    local buf = vim.api.nvim_create_buf(false, true)
    vim.bo[buf].filetype = "diff"
    local w = math.min(vim.o.columns - 6, 140)
    local h = math.max(8, vim.o.lines - 8)
    local win = vim.api.nvim_open_win(buf, true, {
        relative = "editor", width = w, height = h, row = 2, col = math.floor((vim.o.columns - w) / 2),
        style = "minimal", border = "none", zindex = 300,
    })
    vim.wo[win].winbar = "%#LvimCommanderBar# diff "
    vim.wo[win].wrap = false
    vim.wo[win].cursorline = true
    local lines = {}
    local function close()
        pcall(vim.api.nvim_win_close, win, true)
    end
    local function read(keep)
        plugins.call(GIT, "diff", { dir = dir, path = path, staged = staged }, function(ins, err)
            if err then
                return core.toast(err, vim.log.levels.ERROR)
            end
            local text = (ins and ins.text) or ""
            if text == "" then
                core.toast("no changes left")
                return close()
            end
            lines = vim.split(text, "\n", { plain = true })
            if not vim.api.nvim_buf_is_valid(buf) then
                return
            end
            vim.bo[buf].modifiable = true
            vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
            vim.bo[buf].modifiable = false
            pcall(function()
                vim.wo[win].winbar = "%#LvimCommanderBar# " .. (staged and "staged diff" or "diff") .. " "
            end)
            if keep then
                pcall(vim.api.nvim_win_set_cursor, win, { math.min(keep, #lines), 0 })
            end
        end)
    end
    --- Which hunk the cursor is in (0-based), or nil above the first one.
    local function hunk_index()
        local row = vim.api.nvim_win_get_cursor(win)[1]
        local n = 0
        for i = 1, row do
            if (lines[i] or ""):sub(1, 2) == "@@" then
                n = n + 1
            end
        end
        return n > 0 and n - 1 or nil
    end
    local function act(what)
        local i = hunk_index()
        if not i then
            return core.toast("no hunk here")
        end
        local row = vim.api.nvim_win_get_cursor(win)[1]
        plugins.call(GIT, "run", { dir = dir, verb = "hunk", diff = table.concat(lines, "\n") .. "\n", index = i, ["do"] = what }, function(_, err)
            if err then
                core.toast(err, vim.log.levels.ERROR)
            end
            read(row)
            for k = 1, 2 do
                require("lvim-commander.git").read(k)
            end
        end)
    end
    local function jump(flag)
        vim.api.nvim_win_call(win, function()
            vim.fn.search("^@@", flag)
        end)
    end
    local function map(k, fn)
        vim.keymap.set("n", k, fn, { buffer = buf, nowait = true })
    end
    map("]", function() jump("w") end)
    map("[", function() jump("bw") end)
    map("s", function()
        if staged then return core.toast("this diff is already staged (u unstages)") end
        act("stage")
    end)
    map("u", function()
        if not staged then return core.toast("this is the work tree's diff (Tab shows the staged one)") end
        act("unstage")
    end)
    map("d", function()
        core.select({ "Yes", "No" }, "Give this hunk up?", function(c)
            if c == "Yes" then act("discard") end
        end)
    end)
    map("<Tab>", function()
        staged = not staged
        read(1)
    end)
    map("q", close)
    map("<Esc>", close)
    read(1)
end

--- A merge / rebase / cherry-pick / revert in progress: continue, abort, resolve the conflicted file.
---@param idx integer
function M.in_progress(idx)
    local dir = dir_of(idx)
    if not dir then
        return
    end
    local state = S().panels[idx].git.state
    if not state or state == vim.NIL then
        return core.toast("nothing is in progress")
    end
    core.select({ "continue", "abort", "resolve: ours", "resolve: theirs", "resolve: mark as it is" }, tostring(state) .. " in progress", function(_, i)
        if i == 1 then
            run(idx, "continue", { state = state })
        elseif i == 2 then
            core.select({ "Yes", "No" }, "Give the " .. tostring(state) .. " up?", function(c)
                if c == "Yes" then run(idx, "abort", { state = state }) end
            end)
        else
            run(idx, "resolve", { paths = rels(idx), theirs = i == 4 })
        end
    end)
end

--- The log of the item (`repo`: of the whole repository).
---@param idx integer
---@param repo boolean
function M.log(idx, repo)
    local dir = dir_of(idx)
    if not dir then
        return
    end
    local t = (not repo) and core.targets(idx)[1] or nil
    plugins.call(GIT, "log", { dir = dir, path = t and t.path:sub(#S().panels[idx].git.root + 2) or nil, n = 200 }, function(ins, err)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        local commits = (ins and ins.commits) or {}
        local labels = {}
        for _, c in ipairs(commits) do
            labels[#labels + 1] = ("%s  %-12s %s  %s"):format(c.short, (c.ago or c.date or ""):sub(1, 12), c.subject, c.author or "")
        end
        core.select(labels, "Log (Enter shows the commit)", function(_, i)
            plugins.call(GIT, "show", { dir = dir, rev = commits[i].hash }, function(sh)
                show(commits[i].short, (sh and sh.text) or "", "git")
            end)
        end, { filter = true })
    end)
end

--- The branches: Enter switches.
---@param idx integer
function M.branches(idx)
    local dir = dir_of(idx)
    if not dir then
        return
    end
    plugins.call(GIT, "branches", { dir = dir }, function(ins, err)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        local bs = (ins and ins.branches) or {}
        local labels = {}
        for _, b in ipairs(bs) do
            labels[#labels + 1] = ("%s %s  %s"):format(b.current and "●" or " ", b.name, b.subject or "")
        end
        core.select(labels, "Switch to branch", function(_, i)
            run(idx, "checkout", { name = bs[i].name })
        end, { filter = true })
    end)
end

---@param idx integer
function M.new_branch(idx)
    if dir_of(idx) then
        core.input("New branch:", "", function(n)
            run(idx, "new_branch", { name = n })
        end)
    end
end

--- The stashes: Enter pops.
---@param idx integer
function M.stashes(idx)
    local dir = dir_of(idx)
    if not dir then
        return
    end
    plugins.call(GIT, "stashes", { dir = dir }, function(ins, err)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        local st = (ins and ins.stashes) or {}
        local labels = vim.tbl_map(function(x)
            return x.ref .. "  " .. x.subject
        end, st)
        core.select(labels, "Pop stash", function(_, i)
            run(idx, "stash_pop", { name = st[i].ref })
        end, { filter = true })
    end)
end

--- The tags, the new tag and the submodules are the git plugin's own flows (its `tags`, `new_tag`, `modules` calls answer menus, fields and
--- messages): the instructions are carried out here.
---@param idx integer
---@param call string
local function flow(idx, call)
    if dir_of(idx) then
        require("lvim-commander.instructions").run(GIT, call, { dir = S().panels[idx].dir }, idx)
    end
end

---@param idx integer
function M.tags(idx)
    flow(idx, "tags")
end

---@param idx integer
function M.new_tag(idx)
    flow(idx, "new_tag")
end

---@param idx integer
function M.modules(idx)
    flow(idx, "modules")
end

---@param idx integer
---@param all boolean
function M.update_modules(idx, all)
    flow(idx, all and "modules_update_all" or "modules_update")
end

--- Move (rename) the target inside the work tree.
---@param idx integer
function M.move(idx)
    local dir = dir_of(idx)
    local t = core.targets(idx)[1]
    if not (dir and t) then
        return
    end
    local g = S().panels[idx].git
    core.input("Move to (a path in the work tree):", t.path:sub(#g.root + 2), function(to)
        run(idx, "rename", { paths = { t.path:sub(#g.root + 2), to } })
    end)
end

---@param idx integer
function M.ignore(idx)
    if dir_of(idx) then
        run(idx, "ignore", { paths = rels(idx) })
    end
end

return M
