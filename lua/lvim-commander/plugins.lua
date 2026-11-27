--- The commander's client of the plugin host (`lvim-plugin host`), as the tool `lvim-fuzzy-commander`: the shared plugins' settings and the
--- connections kept for lvc are the same here. The process and the protocol are `lvim-utils.pluginhost`.
---@module "lvim-commander.plugins"

local client

---@return LvimUtilsPluginHost
local function host()
    client = client or require("lvim-utils.pluginhost").new({ tool = "lvim-fuzzy-commander" })
    return client
end

local M = {}

---@return boolean
function M.available()
    return host().available()
end

--- Call a plugin: `cb(instruction, err)` with the first instruction of the answer.
---@param plugin string
---@param call string
---@param params? table
---@param cb fun(ins: table?, err: string?, all: table[]?)  the first instruction, and all of them
function M.call(plugin, call, params, cb)
    host().call(plugin, call, params, cb)
end

--- A method of the host other than a plugin call (`config`).
---@param method string
---@param fields table
---@param cb fun(result: any, err: string?)
function M.raw(method, fields, cb)
    host().raw(method, fields, cb)
end

function M.stop()
    host().stop()
end

return M
