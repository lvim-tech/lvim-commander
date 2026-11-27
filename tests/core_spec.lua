-- lvim-commander.core: the rows a panel shows, the targets of a command, the filter.

local core = require("lvim-commander.core")

local function panel(dir, names)
    local p = core.new_panel(dir)
    for i, n in ipairs(names) do
        p.entries[i] = { name = n, dir = n:sub(-1) == "/", size = i, mtime = 0 }
        p.entries[i].name = n:gsub("/$", "")
    end
    return p
end

describe("lvim-commander.core: rows")

it("puts `..` first, except at the root", function()
    local p = panel("/tmp", { "a", "b" })
    eq({ "..", "a", "b" }, vim.tbl_map(function(e) return e.name end, core.rows(p)))
    local r = panel("/", { "a" })
    eq({ "a" }, vim.tbl_map(function(e) return e.name end, core.rows(r)))
end)

it("filters fuzzily and drops `..` while a query is typed", function()
    local p = panel("/tmp", { "README.md", "Makefile", "stylua.toml" })
    p.query = "mkf"
    local names = vim.tbl_map(function(e) return e.name end, core.rows(p))
    eq({ "Makefile" }, names)
end)

describe("lvim-commander.core: targets")

it("takes the marked entries, else the one under the cursor", function()
    core.S = { panels = { panel("/tmp", { "a", "b", "c" }), panel("/tmp", {}) }, active = 1 }
    local p = core.S.panels[1]
    p.sel = 3 -- rows: .., a, b, c
    eq({ "/tmp/b" }, vim.tbl_map(function(t) return t.path end, core.targets(1)))
    p.marks = { a = true, c = true }
    eq({ "/tmp/a", "/tmp/c" }, vim.tbl_map(function(t) return t.path end, core.targets(1)))
    core.S = nil
end)

it("joins the path of an entry, `..` goes up", function()
    local p = panel("/tmp/x", {})
    eq("/tmp/x/f", core.path_of(p, { name = "f" }))
    eq("/tmp", core.path_of(p, { name = "..", up = true }))
    eq("/f", core.path_of(panel("/", {}), { name = "f" }))
end)
