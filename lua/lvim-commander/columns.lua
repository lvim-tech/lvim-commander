--- The columns dialog (`vc`), as lvc has it: a small popup of every column with `[x]` / `[ ]`, `Space` ticks, `J` / `K` move the column in
--- the order it is drawn, `j` / `k` choose, `Esc` closes. The choice and the order are kept (settings.json).
---@module "lvim-commander.columns"

local core = require("lvim-commander.core")

local M = {}

--- The columns and what each one is, in lvc's words.
local INFO = {
    git = "git status (the index and the work tree) (plugin lvim-fuzzy-plugin-git)",
    type = "type (DIR · EXE · LNK · BRK · FILE)",
    perms = "permissions (rwxr-xr-x)",
    owner = "owner",
    group = "group",
    size = "size (a directory: its entries, (23))",
    date = "date modified (deleted, in the trash)",
}

M.ALL = { "git", "type", "perms", "owner", "group", "size", "date" }

--- Every column in the order it is drawn (the shown ones are `config.cols`; the others keep their place in `config.col_order`).
---@return string[]
function M.order()
    local out = {}
    local function add(k)
        if INFO[k] and not vim.tbl_contains(out, k) then
            out[#out + 1] = k
        end
    end
    for _, k in ipairs(core.config.col_order or {}) do
        add(k)
    end
    for _, k in ipairs(core.config.cols) do
        add(k)
    end
    for _, k in ipairs(M.ALL) do
        add(k)
    end
    return out
end

--- The colour of each column's label, as lvc: type blue, permissions yellow, owner orange, group teal, size cyan, the others (git, date) purple.
local COLOUR = { type = "blue", perms = "yellow", owner = "orange", group = "teal", size = "cyan", git = "purple", date = "purple" }

--- Open the dialog: the shared `lvim-ui.tabs` popup (one tab, so no tab bar) with a movable row for each column — Space / Enter ticks, J / K move.
function M.open()
    local ok, ui = pcall(require, "lvim-ui")
    if not ok then
        return core.toast("lvim-ui is needed", vim.log.levels.WARN)
    end
    local hl = require("lvim-commander.highlights")
    local order = M.order()
    local shown = {}
    for _, k in ipairs(core.config.cols) do
        shown[k] = true
    end
    local handle

    local function apply()
        local cols = {}
        for _, k in ipairs(order) do
            if shown[k] then
                cols[#cols + 1] = k
            end
        end
        core.config.cols = cols
        core.config.col_order = vim.deepcopy(order)
        require("lvim-commander.settings").save()
        core.refresh()
    end

    -- a tick (`bool`) row per column, in the column's own colour (dim when it does not show)
    local rows = {}
    for _, k in ipairs(order) do
        local colour = hl.group(COLOUR[k] or "purple")
        rows[#rows + 1] = {
            type = "bool",
            name = "col_" .. k,
            label = INFO[k],
            value = shown[k] == true,
            movable = true,
            text_hl = shown[k] and colour or "LvimCommanderComment",
            _colour = colour,
        }
    end

    handle = ui.tabs({
        title = "Columns",
        title_pos = "center",
        tabs = { { name = "columns", label = "Columns", rows = rows } },
        footer_hints = true,
        on_change = function(row)
            shown[row.name:sub(5)] = row.value == true or nil
            row.text_hl = row.value and row._colour or "LvimCommanderComment" -- a hidden column is dim
            apply()
        end,
        on_reorder = function(_, model)
            order = {}
            for _, r in ipairs(model) do
                if r.name and r.name:sub(1, 4) == "col_" then
                    order[#order + 1] = r.name:sub(5)
                end
            end
            apply()
        end,
    })
end

return M
