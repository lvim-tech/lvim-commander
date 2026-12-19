--- File operations of the commander: copy, move, trash, delete, rename, new, undo / redo, the buffer (yank / cut / paste), links,
--- permissions, owner, archives. The work is the helper's (`lvim-commander-host`); this module asks for it, answers its questions and
--- keeps the undo stack.
---@module "lvim-commander.ops"

local core = require("lvim-commander.core")
local host = require("lvim-commander.host")

local uv = vim.uv
local M = {}

local hooked = false

local function S()
    return core.S
end

local function reload_all()
    if S() then
        for i = 1, 2 do
            core.load(i, (core.current(i) or {}).name)
        end
    end
end

--- The job label for the title: "Copy 45%  name".
---@return string?
function M.status()
    local s = S()
    if not s then
        return nil
    end
    local parts = {}
    for _, j in pairs(s.jobs) do
        local pct = (j.total and j.total > 0) and math.floor(100 * (j.done or 0) / j.total) or 0
        parts[#parts + 1] = ("%s %d%%"):format(j.kind or "…", pct)
    end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, "  ") or nil
end

local ASK = { "Overwrite", "Skip", "Keep both", "Cancel", "Overwrite all", "Skip all", "Keep both for all" }
local ASK_MAP = {
    { "overwrite", false }, { "skip", false }, { "rename", false }, { "cancel", false },
    { "overwrite", true }, { "skip", true }, { "rename", true },
}

--- Listen to the helper's job events (once).
function M.setup()
    if hooked then
        return
    end
    hooked = true
    host.on(function(ev)
        local s = S()
        if not s then
            return
        end
        local j = s.jobs[ev.job]
        if ev.event == "progress" then
            j = j or { kind = "…" }
            s.jobs[ev.job] = j
            j.done, j.total, j.file = ev.done, ev.total, ev.file
            core.hooks.retitle()
        elseif ev.event == "ask" then
            core.select(ASK, ("%s exists"):format(vim.fn.fnamemodify(ev.target, ":t")), function(_, i)
                local m = ASK_MAP[i]
                host.request("answer", { job = ev.job, conflict = m[1], all = m[2] })
            end)
        elseif ev.event == "done" then
            s.jobs[ev.job] = nil
            local after = s.after and s.after[ev.job]
            if after then
                s.after[ev.job] = nil
                pcall(after, ev)
            end
            if ev.errors and #ev.errors > 0 then
                core.toast(table.concat(ev.errors, "; "), vim.log.levels.ERROR)
            end
            if ev.undo and #ev.undo > 0 then
                s.undo[#s.undo + 1] = ev.undo
                s.redo = {}
            end
            core.hooks.retitle()
            reload_all()
        end
    end)
end

---@param kind string
---@param label string
---@param params table
local function start(kind, label, params)
    params.kind = kind
    host.request("start", params, function(r, err)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        local s = S()
        if s and r then
            s.jobs[r.job] = s.jobs[r.job] or {}
            s.jobs[r.job].kind = label
            core.hooks.retitle()
        end
    end)
end

---@param list table[]
---@return string[]
local function paths(list)
    return vim.tbl_map(function(t)
        return t.path
    end, list)
end

---@param n integer
---@return string
local function things(n)
    return n == 1 and "1 item" or (n .. " items")
end

--- Copy or move the targets to the other panel's directory (the target can be edited, and may end in a rename mask).
---@param idx integer
---@param kind "copy"|"move"
---@param to? string  a folder to start from instead of the other panel's (the folder of another running lvc)
function M.transfer(idx, kind, to)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    local other = S().panels[core.other(idx)]
    if not to and other.trash then
        return core.toast("choose a folder on the other panel")
    end
    if S().panels[idx].remote or (not to and other.remote) then
        return require("lvim-commander.remote").transfer(idx, kind, ts, to or other.dir)
    end
    local label = kind == "copy" and "Copy" or "Move"
    core.input(("%s %s to:"):format(label, things(#ts)), (to or other.dir) .. "/", function(dest)
        local mask
        local base, last = dest:match("^(.*/)([^/]*)$")
        if last and last:find("[%*]") then
            dest, mask = base, last
        end
        start(kind, label, { sources = paths(ts), dest = dest, mask = mask })
        S().panels[idx].marks = {}
    end)
end

--- To the trash (`direct`: for good, after asking).
---@param idx integer
---@param direct? boolean
function M.delete(idx, direct)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    if S().panels[idx].remote then
        return require("lvim-commander.remote").delete(idx, ts)
    end
    local function go()
        start(direct and "delete" or "trash", direct and "Delete" or "Trash", { sources = paths(ts) })
        S().panels[idx].marks = {}
    end
    if direct then
        core.select({ "Yes", "No" }, ("Delete %s for good?"):format(things(#ts)), function(c)
            if c == "Yes" then
                go()
            end
        end)
    else
        go()
    end
end

--- Rename: one entry by a field; several marked ones in a buffer, one name per line (`:w` applies).
---@param idx integer
function M.rename(idx)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    local p = S().panels[idx]
    local function apply(pairs_)
        local undo, i = {}, 0
        local function step()
            i = i + 1
            local pr = pairs_[i]
            if not pr then
                if #undo > 0 then
                    S().undo[#S().undo + 1] = undo
                    S().redo = {}
                end
                return reload_all()
            end
            host.request("rename", { from = pr[1], to = pr[2] }, function(r, err)
                if err then
                    core.toast(err, vim.log.levels.ERROR)
                else
                    vim.list_extend(undo, r.undo or {})
                end
                step()
            end)
        end
        step()
    end
    if #ts == 1 then
        core.input("Rename to:", ts[1].name, function(new)
            if p.remote then
                return require("lvim-commander.remote").rename(idx, ts[1].path, new)
            end
            if new ~= ts[1].name then
                apply({ { ts[1].path, p.dir .. "/" .. new } })
            end
        end)
        return
    end
    -- several: the names in a buffer; changed lines are renamed through temporary names so swaps work
    local names = vim.tbl_map(function(t)
        return t.name
    end, ts)
    vim.cmd("botright new")
    local buf = vim.api.nvim_get_current_buf()
    vim.bo[buf].buftype = "acwrite"
    vim.bo[buf].bufhidden = "wipe"
    vim.api.nvim_buf_set_name(buf, "lvim-commander://rename")
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, names)
    vim.bo[buf].modified = false
    vim.api.nvim_create_autocmd("BufWriteCmd", {
        buffer = buf,
        callback = function()
            local new = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
            if #new ~= #names then
                return core.toast("one name on each line", vim.log.levels.ERROR)
            end
            local pairs_, tmp = {}, {}
            for k, nm in ipairs(new) do
                if nm ~= names[k] then
                    local t = p.dir .. "/.lvc-tmp-" .. k .. "-" .. names[k]
                    pairs_[#pairs_ + 1] = { p.dir .. "/" .. names[k], t }
                    tmp[#tmp + 1] = { t, p.dir .. "/" .. nm }
                end
            end
            vim.list_extend(pairs_, tmp)
            vim.bo[buf].modified = false
            vim.cmd("close")
            apply(pairs_)
        end,
    })
    core.toast("edit the names, :w applies, :q gives up")
end

--- New: a directory when the name ends in `/` (the directories on the way are made), else an empty file.
---@param idx integer
function M.new(idx)
    local p = S().panels[idx]
    core.input("New (end with / for a directory):", "", function(name)
        if p.remote then
            return require("lvim-commander.remote").new(idx, name)
        end
        local path = name:sub(1, 1) == "/" and name or (p.dir .. "/" .. name)
        if name:sub(-1) == "/" then
            host.request("mkdir", { path = path }, function(r, err)
                if err then
                    return core.toast(err, vim.log.levels.ERROR)
                end
                S().undo[#S().undo + 1] = r.undo
                S().redo = {}
                core.load(idx, (name:gsub("/$", ""):match("([^/]+)$")))
            end)
        else
            vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
            local ok = io.open(path, "a")
            if ok then
                ok:close()
                S().undo[#S().undo + 1] = { { type = "created", path = path } }
                S().redo = {}
                core.load(idx, vim.fn.fnamemodify(path, ":t"))
            else
                core.toast("cannot create " .. path, vim.log.levels.ERROR)
            end
        end
    end)
end

--- Take the last operation back.
function M.undo()
    local s = S()
    local last = s.undo[#s.undo]
    if not last then
        return core.toast("nothing to undo")
    end
    s.undo[#s.undo] = nil
    host.request("undo", { undo = last }, function(r, err)
        if err or (r and r.errors and #r.errors > 0) then
            core.toast(err or table.concat(r.errors, "; "), vim.log.levels.ERROR)
        end
        -- what can be done again: a move / rename goes back the other way, a restore is trashed again
        local again = {}
        for _, u in ipairs(last) do
            if u.type == "moved" then
                again[#again + 1] = { type = "moved", from = u.to, to = u.from }
            elseif u.type == "trashed" then
                again[#again + 1] = { type = "created", path = u.original }
            end
        end
        if #again > 0 then
            s.redo[#s.redo + 1] = again
        end
        reload_all()
    end)
end

--- Do again what the last undo took back.
function M.redo()
    local s = S()
    local last = s.redo[#s.redo]
    if not last then
        return core.toast("nothing to redo")
    end
    s.redo[#s.redo] = nil
    host.request("undo", { undo = last }, function(_, err)
        if err then
            core.toast(err, vim.log.levels.ERROR)
        end
        reload_all()
    end)
end

--- Cancel the newest running operation.
function M.cancel()
    local s = S()
    local newest
    for id in pairs(s.jobs) do
        newest = math.max(newest or 0, id)
    end
    if newest then
        host.request("cancel", { job = newest })
        core.toast("cancelled")
    end
end

--- The running operations, to cancel one.
function M.jobs()
    local s = S()
    local items, ids = {}, {}
    for id, j in pairs(s.jobs) do
        items[#items + 1] = ("%s  %s  %d%%"):format(j.kind or "…", j.file or "", (j.total and j.total > 0) and math.floor(100 * (j.done or 0) / j.total) or 0)
        ids[#ids + 1] = id
    end
    if #items == 0 then
        return core.toast("no operation is running")
    end
    core.select(items, "Cancel which operation?", function(_, i)
        host.request("cancel", { job = ids[i] })
    end)
end

-- ── the buffer (yank / cut / paste), kept in a file so a restart still has it ─────────────────────────────────────────────────────────

local function buffer_path()
    return vim.fn.stdpath("state") .. "/lvim-commander/buffer.json"
end

---@return { mode: string, paths: string[] }?
local function read_buffer()
    local ok, lines = pcall(vim.fn.readfile, buffer_path())
    if not ok then
        return nil
    end
    local okj, j = pcall(vim.json.decode, table.concat(lines, "\n"))
    return okj and type(j) == "table" and type(j.paths) == "table" and #j.paths > 0 and j or nil
end

--- Does the buffer hold files (for the bar: the paste commands only then)?
---@return boolean
function M.buffer_full()
    return read_buffer() ~= nil
end

---@param idx integer
---@param cut boolean
function M.yank(idx, cut)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    vim.fn.mkdir(vim.fn.fnamemodify(buffer_path(), ":h"), "p")
    vim.fn.writefile({ vim.json.encode({ mode = cut and "cut" or "copy", paths = paths(ts) }) }, buffer_path())
    S().panels[idx].marks = {}
    core.toast(("%s %s in the buffer"):format(things(#ts), cut and "cut" or "copied"))
    core.refresh()
end

--- Paste the buffer into this panel's directory (`other`: the other panel's); `as` = "copy" pastes copies whatever it holds.
---@param idx integer
---@param other boolean
---@param as? string
function M.paste(idx, other, as)
    local b = read_buffer()
    if not b then
        return core.toast("the buffer is empty")
    end
    local dest = S().panels[other and core.other(idx) or idx].dir
    local kind = (as == "copy" or b.mode == "copy") and "copy" or "move"
    start(kind, kind == "copy" and "Copy" or "Move", { sources = b.paths, dest = dest })
    if kind == "move" then
        vim.fn.delete(buffer_path())
    end
end

--- Paste the buffer as links in this panel's directory: symbolic (`hard` false) or hard.
---@param idx integer
---@param hard boolean
function M.paste_links(idx, hard)
    local b = read_buffer()
    if not b then
        return core.toast("the buffer is empty")
    end
    local dest = S().panels[idx].dir
    local undo = {}
    for _, src in ipairs(b.paths) do
        local to = dest .. "/" .. vim.fn.fnamemodify(src, ":t")
        local ok, err
        if hard then
            ok, err = uv.fs_link(src, to)
        else
            ok, err = uv.fs_symlink(src, to)
        end
        if ok then
            undo[#undo + 1] = { type = "created", path = to }
        else
            core.toast(tostring(err), vim.log.levels.ERROR)
        end
    end
    if #undo > 0 then
        S().undo[#S().undo + 1] = undo
    end
    reload_all()
end

--- Paste the buffer with the target as a field (a rename mask may end it).
---@param idx integer
function M.paste_renamed(idx)
    local b = read_buffer()
    if not b then
        return core.toast("the buffer is empty")
    end
    core.input("Paste as:", S().panels[idx].dir .. "/", function(dest)
        local mask
        local base, last = dest:match("^(.*/)([^/]*)$")
        if last and last:find("[%*]") then
            dest, mask = base, last
        end
        start(b.mode == "cut" and "move" or "copy", b.mode == "cut" and "Move" or "Copy", { sources = b.paths, dest = dest, mask = mask })
    end)
end

--- Copy here what the system clipboard holds: paths as text (one on a line), or files copied in another program (`text/uri-list`).
---@param idx integer
function M.paste_clipboard(idx)
    local text = vim.fn.getreg("+")
    local list = {}
    for line in tostring(text):gmatch("[^\r\n]+") do
        local path = line:gsub("^file://", ""):gsub("%%(%x%x)", function(h)
            return string.char(tonumber(h, 16))
        end)
        if uv.fs_stat(path) then
            list[#list + 1] = path
        end
    end
    if #list == 0 then
        return core.toast("the clipboard holds no path that exists")
    end
    start("copy", "Copy", { sources = list, dest = S().panels[idx].dir })
end

function M.clear_buffer()
    vim.fn.delete(buffer_path())
    core.toast("the buffer is empty")
end

--- Show what the buffer holds.
function M.show_buffer()
    local b = read_buffer()
    if not b then
        return core.toast("the buffer is empty")
    end
    vim.notify(("buffer (%s):\n%s"):format(b.mode, table.concat(b.paths, "\n")))
end

--- Put the path / name / directory on the clipboard.
---@param idx integer
---@param what "path"|"name"|"dir"
function M.clip(idx, what)
    local ts = core.targets(idx)
    local out = {}
    if what == "dir" then
        out = { S().panels[idx].dir }
    else
        for _, t in ipairs(ts) do
            out[#out + 1] = what == "path" and t.path or t.name
        end
    end
    local text = table.concat(out, "\n")
    pcall(vim.fn.setreg, "+", text)
    vim.fn.setreg('"', text)
    core.toast("copied: " .. (text:gsub("\n", " ")))
end

--- Symbolic links to the targets in the other panel (absolute).
---@param idx integer
function M.symlink(idx)
    local ts = core.targets(idx)
    local dest = S().panels[core.other(idx)].dir
    local undo = {}
    for _, t in ipairs(ts) do
        local to = dest .. "/" .. t.name
        local ok, err = uv.fs_symlink(t.path, to)
        if ok then
            undo[#undo + 1] = { type = "created", path = to }
        else
            core.toast(tostring(err), vim.log.levels.ERROR)
        end
    end
    if #undo > 0 then
        S().undo[#S().undo + 1] = undo
    end
    reload_all()
end

--- Retarget the symbolic link under the cursor: the new target is a field; the link is made again beside the old one and moved over it.
---@param idx integer
function M.retarget(idx)
    local t = core.targets(idx)[1]
    if not t then
        return
    end
    local cur = uv.fs_readlink(t.path)
    if not cur then
        return core.toast("not a symbolic link", vim.log.levels.WARN)
    end
    core.input("Link points to:", cur, function(target)
        local tmp = t.path .. ".lvc-new"
        local ok, err = uv.fs_symlink(target, tmp)
        if ok then
            ok, err = uv.fs_rename(tmp, t.path)
        end
        if not ok then
            core.toast(tostring(err), vim.log.levels.ERROR)
            pcall(uv.fs_unlink, tmp)
        end
        reload_all()
    end)
end

-- ── permissions and owner ────────────────────────────────────────────────────────────────────────────────────────────────────────

--- A new mode from `spec`: octal (`755`) or symbolic (`u+x,g-w,o=r`, `+X`), applied to `mode`.
---@param mode integer
---@param spec string
---@param is_dir boolean
---@return integer?
local function new_mode(mode, spec, is_dir)
    if spec:match("^[0-7]+$") then
        return tonumber(spec, 8)
    end
    local m = bit.band(mode, 4095)
    for clause in spec:gmatch("[^,]+") do
        local who, op, perms = clause:match("^([ugoa]*)([%+%-=])([rwxXst]*)$")
        if not op then
            return nil
        end
        if who == "" then
            who = "a"
        end
        local bits = 0
        for ch in perms:gmatch(".") do
            local b = ({ r = 4, w = 2, x = 1 })[ch]
            if ch == "X" then
                b = (is_dir or bit.band(m, 73) ~= 0) and 1 or 0
            end
            bits = bit.bor(bits, b or 0)
        end
        local mask, special = 0, 0
        for ch in who:gmatch(".") do
            local sh = ({ u = 6, g = 3, o = 0 })[ch]
            if ch == "a" then
                mask = bit.bor(mask, bit.lshift(bits, 6), bit.lshift(bits, 3), bits)
            else
                mask = bit.bor(mask, bit.lshift(bits, sh))
            end
        end
        if perms:find("s") then
            special = bit.bor(special, who:find("u") and 2048 or 0, who:find("g") and 1024 or 0)
        end
        if perms:find("t") then
            special = bit.bor(special, 512)
        end
        mask = bit.bor(mask, special)
        if op == "+" then
            m = bit.bor(m, mask)
        elseif op == "-" then
            m = bit.band(m, bit.bnot(mask))
        else
            local scope = 0
            for ch in who:gmatch(".") do
                scope = bit.bor(scope, ch == "a" and 511 or bit.lshift(7, ({ u = 6, g = 3, o = 0 })[ch]))
            end
            m = bit.bor(bit.band(m, bit.bnot(scope)), mask)
        end
    end
    return bit.band(m, 4095)
end
M._new_mode = new_mode

--- Change the permissions of the targets (octal or symbolic).
---@param idx integer
function M.chmod(idx)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    local st = uv.fs_stat(ts[1].path)
    core.input("Mode (755, u+x,g-w …):", st and ("%o"):format(bit.band(st.mode, 4095)) or "644", function(spec)
        for _, t in ipairs(ts) do
            local s = uv.fs_stat(t.path)
            local nm = s and new_mode(s.mode, spec, t.dir)
            if not nm then
                return core.toast("not a mode: " .. spec, vim.log.levels.ERROR)
            end
            local ok, err = uv.fs_chmod(t.path, nm)
            if not ok then
                core.toast(tostring(err), vim.log.levels.ERROR)
            end
        end
        reload_all()
    end)
end

---@param file string
---@return table<string, integer>
local function id_map(file)
    local map = {}
    local ok, lines = pcall(vim.fn.readfile, file)
    for _, l in ipairs(ok and lines or {}) do
        local n, num = l:match("^([^:]*):[^:]*:(%d+):")
        if n then
            map[n] = tonumber(num)
        end
    end
    return map
end

--- Change the owner and the group of the targets (`user:group`).
---@param idx integer
function M.chown(idx)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    core.input("Owner (user:group):", "", function(spec)
        local u, g = spec:match("^([^:]*):?(.*)$")
        local uid = (u ~= "" and (tonumber(u) or id_map("/etc/passwd")[u])) or -1
        local gid = (g ~= "" and (tonumber(g) or id_map("/etc/group")[g])) or -1
        if (u ~= "" and uid == nil) or (g ~= "" and gid == nil) then
            return core.toast("unknown user or group", vim.log.levels.ERROR)
        end
        for _, t in ipairs(ts) do
            local ok, err = uv.fs_chown(t.path, uid, gid)
            if not ok then
                core.toast(tostring(err), vim.log.levels.ERROR)
            end
        end
        reload_all()
    end)
end

-- ── archives ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

--- A name that is free in `dir`: `name`, else `name (2)` …
---@param dir string
---@param name string
---@return string
local function free_name(dir, name)
    local p = dir .. "/" .. name
    local n = 1
    while uv.fs_stat(p) or uv.fs_lstat(p) do
        n = n + 1
        p = ("%s/%s (%d)"):format(dir, name, n)
    end
    return p
end

--- Extract the archive under the cursor into the other panel.
---@param idx integer
function M.extract(idx)
    local e = core.current(idx)
    if not e or e.dir then
        return core.toast("not an archive")
    end
    local p = S().panels[idx]
    local src = core.path_of(p, e)
    host.request("archive", { name = e.name }, function(r)
        if not (r and r.archive) then
            return core.toast("not an archive")
        end
        local base = S().panels[core.other(idx)].dir
        local dest = free_name(base, r.stem)
        vim.fn.mkdir(dest, "p")
        host.request("extract", { archive = src, dest = dest }, function(res, err)
            if err then
                return core.toast(err, vim.log.levels.ERROR)
            end
            S().jobs[res.job] = S().jobs[res.job] or {}
            S().jobs[res.job].kind = "Extract"
        end)
    end)
end

--- Go into an archive in panel `idx`: it is unpacked once into the cache and the panel walks there (`h` at its top comes out).
---@param idx integer
---@param e table  the archive's entry
function M.enter_archive(idx, e)
    local p = S().panels[idx]
    local src = core.path_of(p, e)
    local st = uv.fs_stat(src)
    local key = ("%s-%d-%d"):format(e.name, st and st.size or 0, st and st.mtime.sec or 0):gsub("[^%w%._%-]", "_")
    local dest = vim.fn.stdpath("cache") .. "/lvim-commander/arc/" .. key
    local function go()
        local s = S()
        if not (s and s.panels[idx] == p) then
            return
        end
        p.arc = { from = p.dir, name = e.name, root = dest }
        core.go(idx, dest)
        p.arc = p.arc -- core.go keeps it
    end
    if vim.fn.isdirectory(dest) == 1 and #vim.fn.readdir(dest) > 0 then
        return go()
    end
    vim.fn.mkdir(dest, "p")
    host.request("extract", { archive = src, dest = dest }, function(res, err)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        local s = S()
        s.jobs[res.job] = { kind = "Unpack" }
        s.after = s.after or {}
        s.after[res.job] = function(ev)
            if ev.errors and #ev.errors > 0 then
                return
            end
            go()
        end
    end)
end

--- Pack the targets into an archive in this panel's directory.
---@param idx integer
function M.compress(idx)
    local ts = core.targets(idx)
    if #ts == 0 then
        return
    end
    local p = S().panels[idx]
    local default = (#ts == 1 and ts[1].name or vim.fn.fnamemodify(p.dir, ":t")) .. ".tar.gz"
    core.input("Archive name (.tar.gz .tar.xz .tar.zst .zip .7z):", default, function(name)
        host.request("compress", {
            dir = p.dir,
            names = vim.tbl_map(function(t)
                return t.name
            end, ts),
            out = p.dir .. "/" .. name,
        }, function(res, err)
            if err then
                return core.toast(err, vim.log.levels.ERROR)
            end
            S().jobs[res.job] = S().jobs[res.job] or {}
            S().jobs[res.job].kind = "Compress"
            p.marks = {}
        end)
    end)
end

-- ── the trash ─────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

--- Show the trash in the panel.
---@param idx integer
function M.show_trash(idx)
    local p = S().panels[idx]
    p.trash, p.marks, p.query, p.sel, p.top = true, {}, "", 1, 1
    core.load(idx)
end

--- In the trash: put the items back.
---@param idx integer
function M.restore(idx)
    local p = S().panels[idx]
    if not p.trash then
        return core.toast("this is not the trash")
    end
    local items = {}
    for _, t in ipairs(core.targets(idx)) do
        items[#items + 1] = t.entry.trash_item
    end
    local i = 0
    local function step()
        i = i + 1
        if not items[i] then
            return core.load(idx)
        end
        host.request("trash.restore", { item = items[i] }, function(_, err)
            if err then
                core.toast(err, vim.log.levels.ERROR)
            end
            step()
        end)
    end
    step()
end

--- In the trash: delete the items for good (all of them when `all`).
---@param idx integer
---@param all? boolean
function M.purge(idx, all)
    local p = S().panels[idx]
    if not p.trash then
        return core.toast("this is not the trash")
    end
    local items = {}
    if all then
        items = vim.deepcopy(p.trash_items or {})
    else
        for _, t in ipairs(core.targets(idx)) do
            items[#items + 1] = t.entry.trash_item
        end
    end
    if #items == 0 then
        return
    end
    core.select({ "Yes", "No" }, ("Delete %s for good?"):format(things(#items)), function(c)
        if c ~= "Yes" then
            return
        end
        local i = 0
        local function step()
            i = i + 1
            if not items[i] then
                return core.load(idx)
            end
            host.request("trash.purge", { item = items[i] }, function()
                step()
            end)
        end
        step()
    end)
end

return M
