--- The columns dialog (`vc`), as lvc has it: a small popup of every column with `[x]` / `[ ]`, `Space` ticks, `J` / `K` move the column in
--- the order it is drawn (the second tab: the order they disappear in when the width runs out), `j` / `k` choose, `Esc` closes. The choice and the order are kept (settings.json).
---@module "lvim-commander.columns"

local core = require("lvim-commander.core")

local M = {}

--- The columns, what each one is and the colour of its label: the commander core's table (`meta`), the one lvc has — by the name this plugin
--- has always used for it (`type`, `perms`; lvc's `kind`, `mode`). Empty before the helper has answered.
---@return { key: string, info: string, colour: string }[]
local function table_of()
    local out = {}
    for _, c in ipairs((require("lvim-commander.meta").get() or {}).columns or {}) do
        out[#out + 1] = { key = c.alias, info = c.info, colour = c.colour }
    end
    return out
end

--- Every column, in the order of the table.
---@return string[]
function M.all()
    return vim.tbl_map(function(c)
        return c.key
    end, table_of())
end

--- Every column in the order it is drawn (the shown ones are `config.cols`; the others keep their place in `config.col_order`).
---@return string[]
function M.order()
    local out = {}
    local known = {}
    for _, c in ipairs(table_of()) do
        known[c.key] = true
    end
    local function add(k)
        if known[k] and not vim.tbl_contains(out, k) then
            out[#out + 1] = k
        end
    end
    for _, k in ipairs(core.config.col_order or {}) do
        add(k)
    end
    for _, k in ipairs(core.config.cols) do
        add(k)
    end
    for _, k in ipairs(M.all()) do
        add(k)
    end
    return out
end

--- The columns in the order they DISAPPEAR in when a panel is too narrow (the first goes first): `config.col_drop`, then every other column by
--- the default (git, group, owner, perms, type, date, size). The order they are drawn in (`order`) is a different thing.
---@return string[]
function M.drop_order()
    local out = {}
    local known = {}
    for _, k in ipairs(M.all()) do
        known[k] = true
    end
    local function add(k)
        if known[k] and not vim.tbl_contains(out, k) then
            out[#out + 1] = k
        end
    end
    for _, k in ipairs(core.config.col_drop or {}) do
        add(k)
    end
    for _, k in ipairs({ "git", "group", "owner", "perms", "type", "date", "size" }) do
        add(k)
    end
    for _, k in ipairs(M.all()) do
        add(k)
    end
    return out
end

--- Open the dialog: the shared `lvim-ui.tabs` popup (one tab, so no tab bar) with a movable row for each column — Space / Enter ticks, J / K move.
function M.open()
    local ok, ui = pcall(require, "lvim-ui")
    if not ok then
        return core.toast("lvim-ui is needed", vim.log.levels.WARN)
    end
    local hl = require("lvim-commander.highlights")
    local by_key = {}
    for _, c in ipairs(table_of()) do
        by_key[c.key] = c
    end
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
        local colour = hl.group(by_key[k] and by_key[k].colour or "purple")
        rows[#rows + 1] = {
            type = "bool",
            name = "col_" .. k,
            label = by_key[k] and by_key[k].info or k,
            value = shown[k] == true,
            movable = true,
            text_hl = shown[k] and colour or "LvimCommanderComment",
            _colour = colour,
        }
    end

    -- the second tab: the same columns in the order they disappear in (J / K move one: the top one goes first)
    local drop = M.drop_order()
    local drop_rows = {}
    for _, k in ipairs(drop) do
        drop_rows[#drop_rows + 1] = {
            type = "action",
            name = "drop_" .. k,
            label = by_key[k] and by_key[k].info or k,
            movable = true,
            text_hl = hl.group(by_key[k] and by_key[k].colour or "purple"),
        }
    end

    handle = ui.tabs({
        title = "Columns",
        title_pos = "center",
        tabs = {
            { name = "columns", label = "Columns", rows = rows },
            { name = "drop", label = "Goes first", rows = drop_rows },
        },
        footer_hints = true,
        on_change = function(row)
            shown[row.name:sub(5)] = row.value == true or nil
            row.text_hl = row.value and row._colour or "LvimCommanderComment" -- a hidden column is dim
            apply()
        end,
        on_reorder = function(_, model)
            local neworder, newdrop = {}, {}
            for _, r in ipairs(model) do
                if r.name and r.name:sub(1, 4) == "col_" then
                    neworder[#neworder + 1] = r.name:sub(5)
                elseif r.name and r.name:sub(1, 5) == "drop_" then
                    newdrop[#newdrop + 1] = r.name:sub(6)
                end
            end
            if #newdrop > 0 then
                core.config.col_drop = newdrop
                require("lvim-commander.settings").save()
                core.refresh()
                return
            end
            order = neworder
            apply()
        end,
    })
end

return M
