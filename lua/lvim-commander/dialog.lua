--- Every question the commander asks and every text it shows, through the shared popups of the set: lists with a search field are the picker's
--- (`lvim-picker`, as lvc's lists have), a short choice is `lvim-ui.select`, a yes / no is `lvim-ui.confirm`, a typed value `lvim-ui.input`, a
--- text `lvim-ui.info`, the keys / facts tables `lvim-ui.help`. One place, so the menus look alike.
---@module "lvim-commander.dialog"

local M = {}

---@return table?
local function ui()
    local ok, m = pcall(require, "lvim-ui")
    return ok and m or nil
end

--- Choose one of `items`. `opts.filter`: a list that is searched (the picker's popup: a search field, the rows, the key chips).
--- `cb(choice, index)` is called for a choice only.
---@param items string[]
---@param prompt string
---@param cb fun(choice: string, i: integer)
---@param opts? { filter?: boolean }
function M.select(items, prompt, cb, opts)
    opts = opts or {}
    local u = ui()
    -- yes / no
    if #items == 2 and items[1] == "Yes" and items[2] == "No" and u then
        return u.confirm({
            title = prompt,
            callback = function(yes)
                cb(yes and "Yes" or "No", yes and 1 or 2)
            end,
        })
    end
    local okp, picker = pcall(require, "lvim-picker")
    if opts.filter and okp and picker.open then
        local rows = {}
        for i, t in ipairs(items) do
            rows[i] = { text = t, _i = i }
        end
        return picker.open({
            title = prompt,
            -- a question over the commander is not a finder of the dock: it must not replace (close) the commander under it
            dock_stack = false,
            items = rows,
            format = function(r)
                return r.text
            end,
            on_confirm = function(r)
                vim.schedule(function()
                    cb(r.text, r._i)
                end)
            end,
        })
    end
    if u then
        return u.select({
            title = prompt,
            items = items,
            callback = function(ok, i)
                if ok and i then
                    cb(items[i], i)
                end
            end,
        })
    end
    vim.ui.select(items, { prompt = prompt }, function(c, i)
        if c then
            cb(c, i)
        end
    end)
end

--- Ask for a value. `cb(value)` for a non-empty answer only.
---@param prompt string
---@param default string
---@param cb fun(value: string)
function M.input(prompt, default, cb)
    local u = ui()
    if u then
        return u.input({
            title = prompt,
            default = default,
            callback = function(ok, v)
                if ok and v and v ~= "" then
                    cb(v)
                end
            end,
        })
    end
    vim.ui.input({ prompt = prompt .. " ", default = default }, function(v)
        if v and v ~= "" then
            cb(v)
        end
    end)
end

--- Show a text (a diff, a commit, a plugin's answer); `ft` colours it.
---@param title string
---@param text string
---@param ft? string
function M.text(title, text, ft)
    local u = ui()
    if u then
        return u.info(text, { title = title, filetype = ft })
    end
    vim.notify(text)
end

--- Show a table of facts or keys: `{ { label, text } }`.
---@param title string
---@param items string[][]
---@param close_keys? string[]
function M.table(title, items, close_keys)
    local u = ui()
    if u then
        return u.help({ title = title, items = items, close_keys = close_keys or { "q", "<Esc>" } })
    end
end

return M
