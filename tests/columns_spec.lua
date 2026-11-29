-- lvim-commander.columns: the order the columns DISAPPEAR in is its own list (`col_drop`), apart from the order they are drawn in.

local columns = require("lvim-commander.columns")
local core = require("lvim-commander.core")

describe("lvim-commander.columns: the order they disappear in")

it("names every column, the user's first and the others by the default", function()
    package.loaded["lvim-commander.meta"] = {
        get = function()
            return { columns = { { alias = "git" }, { alias = "type" }, { alias = "perms" }, { alias = "owner" }, { alias = "group" }, { alias = "size" }, { alias = "date" } } }
        end,
    }
    package.loaded["lvim-commander.columns"] = nil
    columns = require("lvim-commander.columns")
    core.config.col_drop = {}
    eq("git,group,owner,perms,type,date,size", table.concat(columns.drop_order(), ","))
    core.config.col_drop = { "date", "nope" }
    eq("date,git,group,owner,perms,type,size", table.concat(columns.drop_order(), ","))
    core.config.col_drop = {}
    package.loaded["lvim-commander.meta"] = nil
end)
