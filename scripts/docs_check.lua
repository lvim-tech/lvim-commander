-- Which keys of `commands.lua` are missing from README.md and doc/lvim-commander.txt.
--
--     nvim --headless -u NONE -l scripts/docs_check.lua [--rows]
--
-- Prints, per document, the commands whose keys are not written there; with `--rows`, the missing rows of the README table
-- (`| `keys` | title |`), ready to be put in a section.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
vim.opt.rtp:prepend(root)
local commands = require("lvim-commander.commands")

local function read(path)
    return table.concat(vim.fn.readfile(root .. "/" .. path), "\n")
end

local readme, doc = read("README.md"), read("doc/lvim-commander.txt")
local rows = vim.tbl_contains(arg or {}, "--rows")

-- the numbered tabs are written as one row (`t1` … `t9`)
local function covered(c)
    return c.id:match("^tab_%d$") ~= nil
end

local missing = { README = {}, doc = {} }
for _, c in ipairs(commands.list) do
  if not covered(c) then
    for _, k in ipairs(c.keys or {}) do
        if not readme:find("`" .. k .. "`", 1, true) then
            missing.README[#missing.README + 1] = c
            break
        end
    end
    for _, k in ipairs(c.keys or {}) do
        -- in the help file the keys stand bare, separated by spaces, at the start of a row
        local pat = "\n  " .. vim.pesc(k)
        if not doc:find(pat, 1, true) and not doc:find(" " .. k .. " ", 1, true) and not doc:find(" " .. k .. "\n", 1, true) then
            missing.doc[#missing.doc + 1] = c
            break
        end
    end
  end
end

for _, name in ipairs({ "README", "doc" }) do
    print(("%s: %d commands with a key that is not written"):format(name, #missing[name]))
    for _, c in ipairs(missing[name]) do
        if rows and name == "README" then
            local ks = {}
            for _, k in ipairs(c.keys) do
                ks[#ks + 1] = "`" .. k .. "`"
            end
            print(("| %s | %s |"):format(table.concat(ks, " "), c.title or c.id))
        else
            print(("  %-14s %s   %s"):format(c.id, table.concat(c.keys or {}, " "), c.title or ""))
        end
    end
end
