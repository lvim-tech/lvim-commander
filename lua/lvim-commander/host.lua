--- The client of `lvim-commander-host` (the commander's Rust core over JSON lines): one process for the session, requests with
--- callbacks, and the events a running job sends (progress / ask / done). Nothing about files is decided here.
---@module "lvim-commander.host"

local M = {}

local listeners = {} ---@type fun(ev: table)[]

local client = require("lvim-utils.jsonl").new({
    argv = function()
        local exe = require("lvim-utils.pluginhost").which("lvim-commander-host")
        if not exe then
            vim.notify("lvim-commander: `lvim-commander-host` is not installed — :LvimCommanderInstall builds it", vim.log.levels.ERROR)
            return nil
        end
        return { exe }
    end,
    missing = "no helper",
    stopped = "the helper stopped",
    -- a line without an answer's id: an event of a running job (progress / ask / done)
    on_event = function(msg)
        if msg.event then
            for _, fn in ipairs(listeners) do
                pcall(fn, msg)
            end
        end
    end,
    on_stderr = function(line)
        vim.notify("lvim-commander-host: " .. line, vim.log.levels.WARN)
    end,
})

--- Whether the helper's program is installed.
---@return boolean
function M.available()
    return require("lvim-utils.pluginhost").which("lvim-commander-host") ~= nil
end

--- Ask the helper. `cb(result, err)` runs on the main loop.
---@param method string
---@param params? table
---@param cb? fun(result: any, err: string?)
function M.request(method, params, cb)
    client.request({ method = method, params = params or vim.empty_dict() }, cb)
end

--- Listen to the helper's events (a job's progress / ask / done).
---@param fn fun(ev: table)
function M.on(fn)
    listeners[#listeners + 1] = fn
end

--- Stop the helper (it is started again by the next request).
function M.stop()
    client.stop()
end

return M
