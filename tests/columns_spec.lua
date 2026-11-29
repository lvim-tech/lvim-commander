-- lvim-commander.columns: the order the columns DISAPPEAR in is its own list (`col_rank`), apart from the order they are drawn in.

local columns = require("lvim-commander.columns")
local core = require("lvim-commander.core")

describe("lvim-commander.columns: importance")

it("names every column, the user's first and the others by the default", function()
    package.loaded["lvim-commander.meta"] = {
        get = function()
            return { columns = { { alias = "git" }, { alias = "type" }, { alias = "perms" }, { alias = "owner" }, { alias = "group" }, { alias = "size" }, { alias = "date" } } }
        end,
    }
    package.loaded["lvim-commander.columns"] = nil
    columns = require("lvim-commander.columns")
    core.config.col_rank = {}
    eq("size,date,type,perms,owner,group,git", table.concat(columns.importance(), ","))
    core.config.col_rank = { "date", "nope" }
    eq("date,size,type,perms,owner,group,git", table.concat(columns.importance(), ","))
    core.config.col_rank = {}
    package.loaded["lvim-commander.meta"] = nil
end)
