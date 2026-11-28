--- What the commander colours, and with what, as the commander's core and the git plugin say it (`lvim-commander-host meta`, the git plugin's `meta`):
--- the colour of each kind of entry, of the owner, the group, a size, the age of a date, each letter of the permissions, each column's label, the
--- letters of a git mark and the parts of the git bar. The terminal program (lvc) draws with the very same tables, so a colour is chosen once;
--- nothing here writes one down. Until the helper has answered there are none (the draw leaves a name's own colour).
---@module "lvim-commander.meta"

local M = {}

local data ---@type table?
local git ---@type table?
local state = "none" ---@type "none"|"asking"|"done"
local waiting = {} ---@type fun()[]

--- Ask the helper (once); `cb()` runs when the tables are here — or when the helper cannot say (an old one: the colours are then the text's own).
---@param cb fun()
function M.ensure(cb)
    if state == "done" then
        return cb()
    end
    waiting[#waiting + 1] = cb
    if state == "asking" then
        return
    end
    state = "asking"
    local pending = 2
    local function one()
        pending = pending - 1
        if pending == 0 then
            state = "done"
            local w = waiting
            waiting = {}
            for _, f in ipairs(w) do
                pcall(f)
            end
        end
    end
    require("lvim-commander.host").request("meta", nil, function(result, err)
        if type(result) == "table" then
            data = result
        elseif err then
            -- an older helper (this Lua is newer than the program): the colours are the text's own until it is built again
            vim.notify_once("lvim-commander: `lvim-commander-host` is older than this plugin (no `meta`): :LvimCommanderInstall builds it again", vim.log.levels.WARN)
        end
        one()
    end)
    -- the git plugin's tables: the colours of the letters of a mark and of the branch bar (a commander without the plugin has no git column)
    local plugins = require("lvim-commander.plugins")
    if plugins.available() then
        plugins.call("lvim-fuzzy-plugin-git", "meta", {}, function(ins)
            if type(ins) == "table" and ins.x then
                git = ins
            end
            one()
        end)
    else
        one()
    end
end

--- The commander core's tables (`kinds`, `owner`, `group`, `dir_size`, `dim`, `perms`, `size`, `age`, `columns`), or nil before the answer.
---@return table?
function M.get()
    return data
end

--- The git plugin's tables (`x`, `y`, `bar`), or nil.
---@return table?
function M.git()
    return git
end

--- Forget the tables (the helper was restarted, or a spec wants a clean state).
function M.reset()
    data, git, state, waiting = nil, nil, "none", {}
end

return M
