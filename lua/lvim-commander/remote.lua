--- Remote files in a panel: a server, a cloud or a mount, through the remote plugin (`lvim-fuzzy-plugin-remote`): the same keys as for a
--- local folder. Listing is a plugin call; transfers and the operations that change things run as `xfer` jobs of the plugin's program with
--- the plugin's own settings, so the connections made in lvc are here too.
---@module "lvim-commander.remote"

local core = require("lvim-commander.core")
local plugins = require("lvim-commander.plugins")

local M = {}

local PLUGIN = "lvim-fuzzy-plugin-remote"

---@return string?
local function exe()
    local p = require("lvim-utils.pluginhost").which("lvim-fuzzy-plugin-remote") or ""
    return p ~= "" and p or nil
end

--- The plugin's settings (what an `xfer` needs), asked once from the plugin host.
local config_cache

---@param cb fun(cfg: table?)
local function config(cb)
    if config_cache then
        return cb(config_cache)
    end
    -- the host's `config` method: the effective settings of the plugin
    require("lvim-commander.plugins").raw("config", { plugin = PLUGIN }, function(result)
        config_cache = type(result) == "table" and result or {}
        cb(config_cache)
    end)
end

--- Entries as the panels show them: the plugin's rows with a `kind` and zeros for what a server does not tell.
---@param rows table[]
---@return table[]
local function entries(rows)
    local out = {}
    for _, r in ipairs(rows or {}) do
        out[#out + 1] = {
            name = r.name,
            dir = r.dir == true,
            kind = r.dir and "dir" or "file",
            size = r.size or 0,
            mtime = r.mtime or 0,
            mode = r.mode or 0,
            uid = r.uid or 0,
            gid = r.gid or 0,
            target = r.link,
            broken = false,
        }
    end
    table.sort(out, function(a, b)
        if a.dir ~= b.dir then
            return a.dir
        end
        return a.name:lower() < b.name:lower()
    end)
    return out
end

--- List a remote panel's directory.
---@param idx integer
---@param cb fun()
function M.list(idx, cb)
    local p = core.S.panels[idx]
    plugins.call(PLUGIN, "list", { remote = p.remote, path = p.dir }, function(ins, err)
        if not (core.S and core.S.panels[idx] == p) then
            return
        end
        if err or not ins then
            core.toast(err or "no answer from the remote", vim.log.levels.WARN)
            return
        end
        local rows = entries(ins.entries)
        if not p.hidden then
            rows = vim.tbl_filter(function(e)
                return e.name:sub(1, 1) ~= "."
            end, rows)
        end
        p.entries = rows
        cb()
    end)
end

--- List any directory of a remote (the quick view of a folder on another machine): `cb(rows)` — rows as the panels show them — or `cb(nil, why)`.
---@param remote string
---@param path string
---@param hidden boolean  keep the names that start with a dot
---@param cb fun(rows: table[]?, why: string?)
function M.list_path(remote, path, hidden, cb)
    plugins.call(PLUGIN, "list", { remote = remote, path = path }, function(ins, err)
        if err or not ins then
            return cb(nil, err or "no answer from the remote")
        end
        local rows = entries(ins.entries)
        if not hidden then
            rows = vim.tbl_filter(function(e)
                return e.name:sub(1, 1) ~= "."
            end, rows)
        end
        cb(rows)
    end)
end

--- The copy of a remote file the quick view reads: where the plugin keeps it (`cache_file`), downloaded once when it is not there and not bigger
--- than the plugin's `preview` setting (MB). `cb(local path)` or `cb(nil, why)`.
---@param remote string
---@param path string
---@param e table  the entry (its size and time key the copy)
---@param cb fun(local_path: string?, why: string?)
function M.preview_copy(remote, path, e, cb)
    plugins.call(PLUGIN, "cache_file", { remote = remote, path = path, size = e.size, mtime = e.mtime }, function(ins, err)
        local cache = ins and ins.path
        if err or not cache then
            return cb(nil, err or "the remote keeps no copy")
        end
        if vim.uv.fs_stat(cache) then
            return cb(cache)
        end
        config(function(cfg)
            local limit = (tonumber((cfg or {}).preview) or 8) * 1024 * 1024
            if (e.size or 0) > limit then
                return cb(nil, ("not downloaded: %s is more than %d MB"):format(e.name, limit / 1024 / 1024))
            end
            M.xfer({ { "get", remote, path, cache } }, function(ok, why)
                if ok then
                    cb(cache)
                else
                    cb(nil, why or "the download failed")
                end
            end)
        end)
    end)
end

--- Run `xfer` steps (each a list of arguments, the first the verb) as one job; `cb(ok, err)` when it ends.
---@param steps string[][]
---@param cb fun(ok: boolean, err: string?)
function M.xfer(steps, cb)
    local program = exe()
    if not program then
        return cb(false, "`lvim-fuzzy-plugin-remote` is not on PATH")
    end
    config(function(cfg)
        local function step(i)
            if not steps[i] then
                return cb(true)
            end
            local cmd = vim.list_extend({ program, "xfer" }, steps[i])
            vim.system(cmd, { text = true, env = { LVIM_FUZZY_REMOTE_CONFIG = vim.json.encode(cfg or {}) } }, function(o)
                vim.schedule(function()
                    if o.code ~= 0 then
                        local msg = (o.stdout or ""):match('"error":"([^"]*)"') or (o.stderr or ""):gsub("\n.*", "")
                        return cb(false, msg)
                    end
                    step(i + 1)
                end)
            end)
        end
        step(1)
    end)
end

--- Choose a connection and open it in the panel.
---@param idx integer
function M.connect(idx)
    plugins.call(PLUGIN, "remotes", {}, function(ins, err)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        local rs = (ins and ins.remotes) or {}
        if #rs == 0 then
            return core.toast("no connections: add them to ~/.config/lvim-plugins/lvim-fuzzy-plugin-remote.toml (lvc's `ra` writes them too)")
        end
        local labels = vim.tbl_map(function(r)
            return ("%s  (%s)"):format(r.name, r.engine)
        end, rs)
        core.select(labels, "Connect", function(_, i)
            local p = core.S.panels[idx]
            p.local_dir = p.local_dir or p.dir
            p.remote, p.dir, p.marks, p.query, p.sel, p.top, p.git = rs[i].name, "/", {}, "", 1, 1, nil
            core.load(idx)
        end, { filter = true })
    end)
end

-- ── the connections file (the one every tool shares: `lvim-plugins/lvim-fuzzy-plugin-remote.toml`) ────────────────────────────────────────────

--- The shared file of connections.
---@return string
local function sites_path()
    local base = vim.env.XDG_CONFIG_HOME
    if not base or base == "" then
        base = vim.fn.expand("~/.config")
    end
    return base .. "/lvim-plugins/lvim-fuzzy-plugin-remote.toml"
end

--- A TOML string.
---@param v string
---@return string
local function q(v)
    return '"' .. v:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

--- A new connection, asked in plain words and appended to the shared file (nothing is overwritten; a password is never written — it is asked for
--- when the server refuses the login).
function M.add()
    core.input("Name of the connection:", "", function(name)
        if not name:match("^[%w_%-]+$") then
            return core.toast("a name is letters, digits, - and _", vim.log.levels.WARN)
        end
        core.select({ "sftp", "ftp", "rclone", "mount" }, "Kind of connection", function(engine)
            local fields = { engine = engine }
            local steps = {}
            if engine == "sftp" or engine == "ftp" then
                steps = { { "host", "Server (a host of ~/.ssh/config, or a name / address):", "" }, { "user", "User (empty: the default):", "" }, { "port", "Port (empty: the default):", "" } }
                if engine == "sftp" then
                    steps[#steps + 1] = { "key", "Key file (empty: the agent):", "" }
                end
                steps[#steps + 1] = { "path", "Start in:", "/" }
            elseif engine == "rclone" then
                steps = { { "remote", "rclone remote (from `rclone listremotes`):", "" }, { "path", "Start in:", "/" } }
            else
                steps = { { "mount", "Mount command ({mnt} is the folder):", "" }, { "root", "Folder it is mounted on (empty: made for it):", "" } }
            end
            local i = 0
            local function ask()
                i = i + 1
                local st = steps[i]
                if not st then
                    local lines = { "", "[remotes." .. name .. "]" }
                    for _, k in ipairs({ "engine", "host", "user", "port", "key", "remote", "mount", "root", "path" }) do
                        if fields[k] and fields[k] ~= "" then
                            local v = k == "port" and tonumber(fields[k]) and fields[k] or q(fields[k])
                            lines[#lines + 1] = ("%s = %s"):format(k, v)
                        end
                    end
                    local path = sites_path()
                    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
                    local fh = io.open(path, "a")
                    if not fh then
                        return core.toast("cannot write " .. path, vim.log.levels.ERROR)
                    end
                    fh:write(table.concat(lines, "\n"), "\n")
                    fh:close()
                    config_cache = nil
                    return core.toast("kept in " .. path .. " (every tool sees it; restart the plugin host with `rl`)")
                end
                vim.ui.input({ prompt = st[2] .. " ", default = st[3] }, function(v)
                    if v == nil then
                        return
                    end
                    fields[st[1]] = v
                    ask()
                end)
            end
            ask()
        end)
    end)
end

--- Open the connections file to change them (the plugin host reads it again when the commander is opened again).
function M.edit()
    local path = sites_path()
    local opener = core.S and core.S.opener
    require("lvim-commander.ui").close()
    if opener and vim.api.nvim_win_is_valid(opener) then
        pcall(vim.api.nvim_set_current_win, opener)
    end
    vim.cmd("edit " .. vim.fn.fnameescape(path))
end

--- Delete a connection: its block is taken out of the shared file (asks).
function M.remove()
    plugins.call(PLUGIN, "remotes", {}, function(ins)
        local rs = (ins and ins.remotes) or {}
        local labels = vim.tbl_map(function(r)
            return r.name
        end, rs)
        if #labels == 0 then
            return core.toast("no connections")
        end
        core.select(labels, "Delete which connection?", function(name)
            core.select({ "Yes", "No" }, "Delete " .. name .. "?", function(c)
                if c ~= "Yes" then
                    return
                end
                local path = sites_path()
                local ok, lines = pcall(vim.fn.readfile, path)
                if not ok then
                    return core.toast("cannot read " .. path, vim.log.levels.ERROR)
                end
                local out, skip = {}, false
                for _, l in ipairs(lines) do
                    local head = l:match("^%[remotes%.([^%]]+)%]")
                    if head then
                        skip = head == name
                    elseif l:match("^%[") then
                        skip = false
                    end
                    if not skip then
                        out[#out + 1] = l
                    end
                end
                vim.fn.writefile(out, path)
                core.toast("deleted " .. name)
            end)
        end, { filter = true })
    end)
end

--- Leave the remote: back to the last local folder, the connection is closed.
---@param idx integer
function M.disconnect(idx)
    local p = core.S.panels[idx]
    if not p.remote then
        return core.toast("this panel is not on a remote")
    end
    plugins.call(PLUGIN, "disconnect", { remote = p.remote }, function() end)
    p.remote, p.dir, p.entries, p.sel, p.top = nil, p.local_dir or vim.uv.cwd(), {}, 1, 1
    p.local_dir = nil
    core.load(idx)
end

--- Copy / move between the panels when one of them is a remote. `ts` are the targets of panel `idx`.
---@param idx integer
---@param kind "copy"|"move"
---@param ts table[]
---@param dest string  the other panel's directory
function M.transfer(idx, kind, ts, dest)
    local s = core.S
    local src, dst = s.panels[idx], s.panels[core.other(idx)]
    if src.remote and dst.remote then
        return core.toast("between two remotes: copy to a local folder first", vim.log.levels.WARN)
    end
    local steps = {}
    for _, t in ipairs(ts) do
        if src.remote then
            steps[#steps + 1] = { "get", src.remote, t.path, dest .. "/" .. t.name }
            if kind == "move" then
                steps[#steps + 1] = { "rm", src.remote, t.path, t.dir and "dir" or nil }
            end
        else
            steps[#steps + 1] = { "put", dst.remote, dest .. "/" .. t.name, t.path }
            if kind == "move" then
                vim.schedule(function() end) -- the local item is removed after the upload, below
            end
        end
    end
    -- nil holes from `dir and … or nil`
    for _, st in ipairs(steps) do
        for i = #st, 1, -1 do
            if st[i] == nil then
                table.remove(st, i)
            end
        end
    end
    core.toast(("%s %d item(s) …"):format(kind == "copy" and "Copy" or "Move", #ts))
    M.xfer(steps, function(ok, err)
        if not ok then
            core.toast(err or "failed", vim.log.levels.ERROR)
        elseif kind == "move" and not src.remote then
            for _, t in ipairs(ts) do
                vim.fn.delete(t.path, t.dir and "rf" or "")
            end
        end
        for i = 1, 2 do
            core.load(i, (core.current(i) or {}).name)
        end
    end)
end

--- Delete on the remote (there is no trash).
---@param idx integer
---@param ts table[]
function M.delete(idx, ts)
    local p = core.S.panels[idx]
    core.select({ "Yes", "No" }, ("Delete %d item(s) on %s for good?"):format(#ts, p.remote), function(c)
        if c ~= "Yes" then
            return
        end
        local steps = {}
        for _, t in ipairs(ts) do
            steps[#steps + 1] = t.dir and { "rm", p.remote, t.path, "dir" } or { "rm", p.remote, t.path }
        end
        M.xfer(steps, function(ok, err)
            if not ok then
                core.toast(err or "failed", vim.log.levels.ERROR)
            end
            core.load(idx)
        end)
    end)
end

--- Make a directory (a name ending in `/`) or an empty file.
---@param idx integer
---@param name string
function M.new(idx, name)
    local p = core.S.panels[idx]
    local path = p.dir .. "/" .. name
    local dir = name:sub(-1) == "/"
    M.xfer({ { dir and "mkdir" or "touch", p.remote, (path:gsub("/$", "")) } }, function(ok, err)
        if not ok then
            core.toast(err or "failed", vim.log.levels.ERROR)
        end
        core.load(idx)
    end)
end

--- Rename on the remote.
---@param idx integer
---@param from string
---@param to string
function M.rename(idx, from, to)
    local p = core.S.panels[idx]
    M.xfer({ { "mv", p.remote, from, p.dir .. "/" .. to } }, function(ok, err)
        if not ok then
            core.toast(err or "failed", vim.log.levels.ERROR)
        end
        core.load(idx)
    end)
end

--- Enter on a file: download it to the other panel's (local) folder.
---@param idx integer
---@param t table  the target
function M.download(idx, t)
    local other = core.S.panels[core.other(idx)]
    if other.remote then
        return core.toast("the other panel is a remote too")
    end
    M.transfer(idx, "copy", { t }, other.dir)
end

return M
