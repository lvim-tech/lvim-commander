-- lvim-commander.commands: the registry is data, so it can be checked: no key on two commands, every command runs a function.

local commands = require("lvim-commander.commands")

describe("lvim-commander.commands: the registry")

it("gives every command an id, keys, a title and a function", function()
    for _, c in ipairs(commands.list) do
        truthy(type(c.id) == "string" and c.id ~= "", "id")
        truthy(type(c.title) == "string" and c.title ~= "", c.id .. " title")
        truthy(type(c.run) == "function", c.id .. " run")
        truthy(type(c.keys) == "table" and #c.keys > 0, c.id .. " keys")
    end
end)

it("has no id twice", function()
    local seen = {}
    for _, c in ipairs(commands.list) do
        truthy(not seen[c.id], "duplicate id " .. c.id)
        seen[c.id] = true
    end
end)

it("binds no key to two commands (the first key of a chord is a prefix, never a command of its own)", function()
    local seen, prefixes = {}, {}
    for _, c in ipairs(commands.list) do
        for _, k in ipairs(c.keys) do
            truthy(not seen[k], ("key %s is on %s and on %s"):format(k, tostring(seen[k]), c.id))
            seen[k] = c.id
            if #k == 2 and k:sub(1, 1):match("%a") and not k:match("^<") then
                prefixes[k:sub(1, 1)] = true
            end
        end
    end
    for k, id in pairs(seen) do
        if #k == 1 and k:match("%a") and prefixes[k] then
            -- a plain letter that also starts chords: the surface resolves the chord by the next key, so the letter alone is lost
            error(("`%s` (%s) is also the first key of chords"):format(k, id))
        end
    end
end)

it("has no key that is the start of another (a chord is read to its end)", function()
    local all = {}
    for _, c in ipairs(commands.list) do
        for _, k in ipairs(c.keys) do
            all[#all + 1] = { k = k, id = c.id }
        end
    end
    for _, a in ipairs(all) do
        for _, b in ipairs(all) do
            if a.k ~= b.k and #a.k < #b.k and not a.k:match("^<") and b.k:sub(1, #a.k) == a.k then
                error(("`%s` (%s) starts `%s` (%s)"):format(a.k, a.id, b.k, b.id))
            end
        end
    end
end)

describe("lvim-commander.commands: the documents")

it("writes every key of every command in README.md and doc/lvim-commander.txt (scripts/docs_check.lua says which)", function()
    local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
    local function read(p)
        return table.concat(vim.fn.readfile(root .. "/" .. p), "\n")
    end
    local readme, doc = read("README.md"), read("doc/lvim-commander.txt")
    for _, c in ipairs(commands.list) do
        if not c.id:match("^tab_%d$") then -- the numbered tabs are one row (`t1` … `t9`)
            for _, k in ipairs(c.keys) do
                truthy(readme:find("`" .. k .. "`", 1, true), "README.md lacks " .. k .. " (" .. c.id .. ")")
                truthy(doc:find(k, 1, true), "doc lacks " .. k .. " (" .. c.id .. ")")
            end
        end
    end
end)
