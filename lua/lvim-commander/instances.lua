--- The other running lvc (the terminal commander): each listens on a socket of its own, `$XDG_RUNTIME_DIR/lvim-commander/<pid>.sock`
--- (else `/tmp/lvim-commander-<uid>/`), and talks in lines: `status` is answered with `<pid>\t<left dir>\t<right dir>\t<active 0|1>`, and
--- `cd PATH`, `other-cd PATH`, `select NAME`, `mark NAME`, `reload`, `message TEXT`, `error TEXT` are carried out. Nothing here needs lvc
--- installed: only a socket to talk to.
---@module "lvim-commander.instances"

local uv = vim.uv
local M = {}

---@class LvimCommanderPeer
---@field pid integer
---@field left string
---@field right string
---@field active integer  0 | 1

--- Where the sockets are.
---@return string
function M.dir()
    local run = vim.env.XDG_RUNTIME_DIR
    if run and run ~= "" then
        return run .. "/lvim-commander"
    end
    return ("%s/lvim-commander-%d"):format(vim.fn.fnamemodify(vim.fn.tempname(), ":h"), uv.getuid())
end

--- The directory of a peer's active panel.
---@param peer LvimCommanderPeer
---@return string
function M.dir_of(peer)
    return peer.active == 1 and peer.right or peer.left
end

--- Ask one socket for its status: `cb(peer)` or `cb(nil)` when nobody answers within half a second.
---@param path string
---@param cb fun(peer: LvimCommanderPeer?)
local function ask(path, cb)
    local pipe = uv.new_pipe(false)
    local timer = uv.new_timer()
    local done = false
    local function finish(peer)
        if done then
            return
        end
        done = true
        timer:stop()
        timer:close()
        if not pipe:is_closing() then
            pipe:read_stop()
            pipe:close()
        end
        vim.schedule(function()
            cb(peer)
        end)
    end
    timer:start(500, 0, function()
        finish(nil)
    end)
    pipe:connect(path, function(err)
        if err then
            return finish(nil)
        end
        local buf = ""
        pipe:read_start(function(rerr, data)
            if rerr then
                return finish(nil)
            end
            buf = buf .. (data or "")
            local line = buf:match("^([^\n]*)\n")
            if line or not data then
                local f = vim.split(line or buf, "\t", { plain = true })
                local pid = tonumber(f[1])
                finish(pid and { pid = pid, left = f[2] or "", right = f[3] or "", active = tonumber(f[4]) or 0 } or nil)
            end
        end)
        pipe:write("status\n")
    end)
end

--- The other running lvc: `cb(peers)`, sorted by pid. A socket nobody answers is left over from an lvc that ended badly: it is removed.
---@param cb fun(peers: LvimCommanderPeer[])
function M.peers(cb)
    local dir = M.dir()
    local socks = {}
    for name, kind in vim.fs.dir(dir) do
        local pid = name:match("^(%d+)%.sock$")
        if pid and (kind == "socket" or kind == "file") then
            socks[#socks + 1] = { pid = tonumber(pid), path = dir .. "/" .. name }
        end
    end
    local out, left = {}, #socks
    if left == 0 then
        return cb(out)
    end
    for _, sk in ipairs(socks) do
        ask(sk.path, function(peer)
            if peer then
                out[#out + 1] = peer
            else
                pcall(uv.fs_unlink, sk.path)
            end
            left = left - 1
            if left == 0 then
                table.sort(out, function(a, b)
                    return a.pid < b.pid
                end)
                cb(out)
            end
        end)
    end
end

--- Send lines to one instance.
---@param pid integer
---@param lines string[]
---@param cb? fun(ok: boolean, err: string?)
function M.send(pid, lines, cb)
    local pipe = uv.new_pipe(false)
    pipe:connect(("%s/%d.sock"):format(M.dir(), pid), function(err)
        if err then
            pipe:close()
            return cb and vim.schedule(function()
                cb(false, ("lvc %d: %s"):format(pid, err))
            end)
        end
        pipe:write(table.concat(lines, "\n") .. "\n", function()
            pipe:close()
            if cb then
                vim.schedule(function()
                    cb(true)
                end)
            end
        end)
    end)
end

return M
