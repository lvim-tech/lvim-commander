--- The client of `lvim-commander-host` (the commander's Rust core over JSON lines): one process for the session, requests with
--- callbacks, and the events a running job sends (progress / ask / done). Nothing about files is decided here.
---@module "lvim-commander.host"

local M = {}

local job ---@type integer?
local next_id = 0
local pending = {} ---@type table<integer, fun(result: any, err: string?)>
local listeners = {} ---@type fun(ev: table)[]
local carry = ""

--- The helper's program, or nil.
---@return string?
local function engine()
    return require("lvim-utils.pluginhost").which("lvim-commander-host")
end

---@param line string
local function handle(line)
    if line == "" then
        return
    end
    local ok, msg = pcall(vim.json.decode, line)
    if not ok or type(msg) ~= "table" then
        return
    end
    if msg.event then
        for _, fn in ipairs(listeners) do
            pcall(fn, msg)
        end
    elseif msg.id and pending[msg.id] then
        local cb = pending[msg.id]
        pending[msg.id] = nil
        cb(msg.result, msg.error)
    end
end

--- Start the helper when it is not running. False (and a notice) when the program is missing.
---@return boolean
local function ensure()
    if job then
        return true
    end
    local exe = engine()
    if not exe then
        vim.notify("lvim-commander: `lvim-commander-host` is not installed — :LvimCommanderInstall builds it", vim.log.levels.ERROR)
        return false
    end
    job = vim.fn.jobstart({ exe }, {
        on_stdout = function(_, data)
            for i, chunk in ipairs(data) do
                if i == 1 then
                    chunk = carry .. chunk
                    carry = ""
                end
                if i == #data then
                    carry = chunk -- the last piece has no newline yet
                else
                    vim.schedule_wrap(handle)(chunk)
                end
            end
        end,
        on_exit = function()
            job = nil
            for id, cb in pairs(pending) do
                pending[id] = nil
                pcall(cb, nil, "the helper stopped")
            end
        end,
    })
    if job <= 0 then
        job = nil
        return false
    end
    return true
end

--- Ask the helper. `cb(result, err)` runs on the main loop.
---@param method string
---@param params? table
---@param cb? fun(result: any, err: string?)
--- Whether the helper's program is installed.
---@return boolean
function M.available()
    return engine() ~= nil
end

function M.request(method, params, cb)
    if not ensure() then
        if cb then
            vim.schedule(function()
                cb(nil, "no helper")
            end)
        end
        return
    end
    next_id = next_id + 1
    pending[next_id] = cb or function() end
    vim.fn.chansend(job, vim.json.encode({ id = next_id, method = method, params = params or vim.empty_dict() }) .. "\n")
end

--- Listen to the helper's events (a job's progress / ask / done).
---@param fn fun(ev: table)
function M.on(fn)
    listeners[#listeners + 1] = fn
end

--- Stop the helper (it is started again by the next request).
function M.stop()
    if job then
        pcall(vim.fn.chansend, job, vim.json.encode({ method = "quit" }) .. "\n")
        job = nil
    end
end

return M
