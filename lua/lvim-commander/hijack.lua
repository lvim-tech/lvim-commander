-- lvim-commander.hijack: a directory opened in Neovim (`nvim dir`, `:edit dir`) opens in the commander, in place of
-- netrw and the built-in directory listing. The kept tabs stay: the directory gets the tab that already shows it, else
-- a tab of its own.
--
---@module "lvim-commander.hijack"

local api = vim.api

local M = {}

--- The tab and the panel that show `dir`, adding a tab for it when none does.
---@param tabs table[]                     the tabs, changed in place
---@param dir string                       normalised, as `core.new_panel` keeps it
---@param new_panel fun(dir: string): table
---@return integer tab, integer side
function M.place(tabs, dir, new_panel)
    for i, t in ipairs(tabs) do
        -- the side that was active first, so a directory shown twice does not move the cursor across
        for _, side in ipairs({ t.active or 1, 3 - (t.active or 1) }) do
            if t.panels[side].dir == dir and not t.panels[side].remote then
                return i, side
            end
        end
    end
    tabs[#tabs + 1] = { panels = { new_panel(dir), new_panel(dir) }, active = 1 }
    return #tabs, 1
end

--- Take the directory out of its windows and open the commander on it.
---@param buf integer
local function take(buf)
    if not api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" then
        return
    end
    local name = api.nvim_buf_get_name(buf)
    if name == "" or vim.fn.isdirectory(name) ~= 1 then
        return
    end
    vim.schedule(function()
        if not api.nvim_buf_is_valid(buf) then
            return
        end
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
            -- back to the file that was there, else an empty buffer
            local back = api.nvim_win_call(win, function()
                return vim.fn.bufnr("#")
            end)
            if back < 1 or back == buf or not vim.bo[back].buflisted then
                back = api.nvim_create_buf(true, false)
            end
            api.nvim_win_set_buf(win, back)
        end
        pcall(api.nvim_buf_delete, buf, { force = true })
        local how = require("lvim-commander.core").config.hijack_dirs
        require("lvim-commander").open({ dir = name, layout = type(how) == "string" and how or nil })
    end)
end

--- Keep netrw and the built-in listing out and take the directories over.
function M.enable()
    -- before their plugin files are sourced, the guards are enough; after it, their autocommands have to go too
    vim.g.loaded_netrw = vim.g.loaded_netrw or 1
    vim.g.loaded_netrwPlugin = vim.g.loaded_netrwPlugin or 1
    vim.g.loaded_nvim_dir_plugin = true
    for _, group in ipairs({ "FileExplorer", "nvim.dir" }) do
        pcall(api.nvim_del_augroup_by_name, group)
    end
    api.nvim_create_autocmd("BufEnter", {
        group = api.nvim_create_augroup("LvimCommanderDirs", { clear = true }),
        callback = function(ev)
            take(ev.buf)
        end,
    })
    take(api.nvim_get_current_buf())
end

return M
