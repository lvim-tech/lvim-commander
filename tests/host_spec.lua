-- lvim-commander.host: the helper process (needs `lvim-commander-host` on PATH, else skipped).

if vim.fn.exepath("lvim-commander-host") == "" then
    skip("the helper", "lvim-commander-host is not on PATH")
    return
end

local host = require("lvim-commander.host")

--- Ask the helper and wait for the answer.
local function ask(method, params)
    local done, result, err
    host.request(method, params, function(r, e)
        done, result, err = true, r, e
    end)
    vim.wait(3000, function() return done end, 10)
    truthy(done, method .. " answered")
    return result, err
end

describe("lvim-commander.host: listing and undo")

it("lists a directory", function()
    local base = vim.fn.tempname()
    vim.fn.mkdir(base .. "/sub", "p")
    vim.fn.writefile({ "x" }, base .. "/f.txt")
    local list = ask("list", { dir = base })
    local names = {}
    for _, e in ipairs(list) do names[#names + 1] = e.name end
    table.sort(names)
    eq({ "f.txt", "sub" }, names)
end)

it("makes a directory and takes it back", function()
    local base = vim.fn.tempname()
    vim.fn.mkdir(base, "p")
    local r = ask("mkdir", { path = base .. "/new" })
    eq(1, vim.fn.isdirectory(base .. "/new"))
    ask("undo", { undo = r.undo })
    eq(0, vim.fn.isdirectory(base .. "/new"))
end)

it("answers an unknown method with an error", function()
    local _, err = ask("nope", {})
    truthy(err and err:find("no such method"), "error text")
end)
