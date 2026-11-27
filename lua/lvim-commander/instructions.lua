--- The instructions a plugin answers with (`menu`, `input`, `message`, `cd`, `select`, `text`), carried out in the commander: the plugin
--- decides, this side asks the person and draws. Used by the plugins' buttons that are not git or remote (the devices plugin).
---@module "lvim-commander.instructions"

local core = require("lvim-commander.core")
local plugins = require("lvim-commander.plugins")

local M = {}

---@param title string
---@param text string
local function show(title, text)
    require("lvim-commander.dialog").text(title, text)
end

--- Call `call` of `plugin` and carry out what it answers; `idx` is the panel the answer's `cd` moves.
---@param plugin string
---@param call string
---@param params? table
---@param idx integer
function M.run(plugin, call, params, idx)
    local s = core.S
    if not s then
        -- a menu (the picker) took the commander's place before the choice was made: open it again where it was
        local dirs = M.last_dirs
        if not dirs then
            return core.toast("the commander is closed", vim.log.levels.WARN)
        end
        require("lvim-commander.ui").open({ left = dirs[1], right = dirs[2], layout = dirs.layout })
        s = core.S
        if not s then
            return
        end
    end
    M.last_dirs = { s.panels[1].dir, s.panels[2].dir, layout = s.layout }
    local p = s.panels[idx]
    plugins.call(plugin, call, vim.tbl_extend("force", { dir = p.dir, other_dir = s.panels[core.other(idx)].dir }, params or {}), function(_, err, all)
        if err then
            return core.toast(err, vim.log.levels.ERROR)
        end
        -- every instruction of the answer, in order (a message, then a `cd` …)
        for _, ins in ipairs(all or {}) do
            M.carry_out(plugin, ins, idx)
        end
    end)
end

--- Carry out one instruction of a plugin's answer.
---@param plugin string
---@param ins table
---@param idx integer
function M.carry_out(plugin, ins, idx)
    do
        local op = ins.op
        if op == "menu" or ins.items then
            local items = ins.items or {}
            -- through the picker (the shared list popup: a search field, rows, key chips), the rows' cells in the colours lvc gives them
            local okp, picker = pcall(require, "lvim-picker")
            if okp and picker.open then
                local colours = { orange = "orange", blue = "blue", yellow = "yellow", teal = "teal", cyan = "cyan", comment = "comment", green = "green", red = "red", purple = "purple", magenta = "magenta" }
                local hl = require("lvim-commander.highlights")
                -- each column as wide as its widest cell
                local widths = {}
                for _, it in ipairs(items) do
                    for c, cell in ipairs(it.cells or {}) do
                        widths[c] = math.max(widths[c] or 0, vim.fn.strdisplaywidth(cell[1] or ""))
                    end
                end
                local rows = {}
                local keys, seen = {}, {}
                for _, it in ipairs(items) do
                    local text, spans = "", {}
                    if it.cells and #it.cells > 0 then
                        for c, cell in ipairs(it.cells) do
                            local t = cell[1] or ""
                            local pad = string.rep(" ", (widths[c] or 0) - vim.fn.strdisplaywidth(t))
                            spans[#spans + 1] = { #text, #text + #t, hl.group(colours[cell[2]] or "comment") }
                            text = text .. t .. pad .. (c < #it.cells and "  " or "")
                        end
                    else
                        text = it.label or it.name or tostring(it.arg)
                    end
                    rows[#rows + 1] = { text = text, hl_spans = spans, _item = it }
                    for _, k in ipairs(it.keys or {}) do
                        if k.key and not seen[k.key] then
                            seen[k.key] = true
                            keys[#keys + 1] = { key = k.key, name = k.label or k.key }
                        end
                    end
                end
                local actions = {}
                for _, k in ipairs(keys) do
                    actions[#actions + 1] = {
                        key = k.key,
                        name = k.name,
                        mode = "n",
                        run = function(row, close)
                            for _, spec in ipairs(row._item.keys or {}) do
                                if spec.key == k.key then
                                    close()
                                    return M.run(plugin, spec.call, { arg = spec.arg }, idx)
                                end
                            end
                        end,
                    }
                end
                picker.open({
                    title = ins.title or "Menu",
                    -- a popup over the commander: in the commander's own area / bottom slot it would take the commander's place
                    layout = "float",
                    dock_stack = false, -- over the commander, not a finder of the dock: it must not close the commander

                    -- the buttons of the terminal's popup, as it shows them: Enter goes in, the row's own keys (mount / unmount …), / filter, Esc close
                    placeholder = "C-f or / to filter", -- the terminal's hint, and its way of working: the list first, `/` types
                    start_in_list = true,
                    hints = function(_, row)
                        local it = row and (row._item or (row._src and row._src._item))
                        local out = { { key = "Enter", name = "go" } }
                        for _, k in ipairs(it and it.keys or {}) do
                            out[#out + 1] = { key = k.key, name = k.label or k.key }
                        end
                        vim.list_extend(out, { { key = "/", name = "filter" }, { key = "Esc", name = "close" } })
                        return out
                    end,
                    items = rows,
                    format = function(row)
                        return row.text
                    end,
                    keys = actions,
                    on_confirm = function(row)
                        local it = row._item
                        vim.schedule(function()
                            M.run(plugin, it.call, { arg = it.arg }, idx)
                        end)
                    end,
                })
                return
            end
            local labels = vim.tbl_map(function(it)
                return it.label or it.name or tostring(it.arg)
            end, items)
            core.select(labels, ins.title or "Menu", function(_, i)
                local it = items[i]
                M.run(plugin, it.call, { arg = it.arg }, idx)
            end, { filter = true })
        elseif op == "input" then
            local nxt = ins["then"]
            vim.ui.input({ prompt = (ins.prompt or "") .. " ", default = ins.value or "" }, function(v)
                if v and v ~= "" and nxt then
                    M.run(plugin, nxt, { arg = v }, idx)
                end
            end)
        elseif op == "refresh" or op == "reload" then
            if core.S then
                for i = 1, 2 do
                    core.load(i, (core.current(i) or {}).name)
                end
            end
        elseif op == "select" then
            if core.S then
                core.load(idx, ins.name or ins.path)
            end
        elseif op == "message" then
            core.toast(ins.text or ins.message or "")
        elseif op == "cd" then
            if not core.S then
                if not M.last_dirs then
                    return
                end
                local d = { M.last_dirs[1], M.last_dirs[2] }
                d[idx] = ins.path or ins.dir
                return require("lvim-commander.ui").open({ left = d[1], right = d[2], layout = M.last_dirs.layout })
            end
            core.go(idx, ins.path or ins.dir)
            if ins.select then
                core.load(idx, ins.select)
            end
        elseif op == "text" then
            show(ins.title or plugin, ins.text or "")
        elseif op == "error" then
            core.toast(ins.text or "error", vim.log.levels.ERROR)
        end
    end
end

return M
