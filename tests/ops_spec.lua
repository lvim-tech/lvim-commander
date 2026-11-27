-- lvim-commander.ops: the mode parser of `am` (octal and symbolic).

local ops = require("lvim-commander.ops")

describe("lvim-commander.ops: new mode")

it("reads an octal mode", function()
    eq(493, ops._new_mode(0, "755", false)) -- 0755
    eq(420, ops._new_mode(0, "644", false))
end)

it("applies symbolic clauses to the current mode", function()
    eq(493, ops._new_mode(420, "u+x,g+x,o+x", false)) -- 644 -> 755
    eq(448, ops._new_mode(493, "go-rwx", false)) -- 755 -> 700
    eq(292, ops._new_mode(493, "a=r", false)) -- 755 -> 444
    eq(484, ops._new_mode(420, "u+X", true)) -- 644 -> 744: a directory gets x
end)

it("refuses what is not a mode", function()
    eq(nil, ops._new_mode(420, "banana", false))
end)
