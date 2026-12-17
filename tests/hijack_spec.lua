-- A directory opened from outside gets a tab without costing the kept ones.

local hijack = require("lvim-commander.hijack")

local function panel(dir)
    return { dir = dir }
end

describe("lvim-commander.hijack: the tab of a directory")

it("goes to the tab and the side that already show it", function()
    local tabs = { { panels = { panel("/a"), panel("/b") } }, { panels = { panel("/c"), panel("/d") }, active = 2 } }
    local tab, side = hijack.place(tabs, "/d", panel)
    eq({ 2, 2, 2 }, { tab, side, #tabs })
end)

it("adds a tab and leaves the kept ones alone", function()
    local tabs = { { panels = { panel("/a"), panel("/b") }, name = "Main" } }
    local tab, side = hijack.place(tabs, "/x", panel)
    eq({ 2, 1 }, { tab, side })
    eq({ panels = { panel("/a"), panel("/b") }, name = "Main" }, tabs[1])
    eq({ "/x", "/x" }, { tabs[2].panels[1].dir, tabs[2].panels[2].dir })
end)
