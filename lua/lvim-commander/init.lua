--- lvim-commander: the two-panel file commander for Neovim, as lvim-fuzzy-picker is the fuzzy finder for it. The terminal program
--- (lvim-fuzzy-commander) and this plugin stand on the SAME core (`lvim-commander-host`: listing, file operations, trash, archives);
--- this side only draws, with lvim-ui, and shows pictures with lvim-image. Previews come from the preview plugins.
---
--- Modules: `core` (state, panels, loading), `ops` (file operations, undo, the buffer), `commands` (every command as data: keys, menu,
--- help, user actions), `ui` (the window, bars, quick view, tabs), `preview`, `icons`, `host` (the helper's client).
---@module "lvim-commander"

local core = require("lvim-commander.core")

local api = vim.api
local M = {}

--- Open the commander on `left` and `right` (default: the project's root, else the current directory; the tabs come back as left).
---@param opts? { left?: string, right?: string, layout?: string }
function M.open(opts)
    require("lvim-commander.ui").open(opts)
end

--- Close it.
function M.close()
    require("lvim-commander.ui").close()
end

--- Redraw the panels.
function M.refresh()
    core.refresh()
end

--- The picture placement on screen, if any (for tests).
---@return table?
function M.placement()
    return core.S and core.S.placement
end

--- The state (for tests and for user actions).
---@return LvimCommanderState?
function M.state()
    return core.S
end

--- Register `:LvimCommander [float|area|bottom] [left] [right]`.
function M.setup_command()
    api.nvim_create_user_command("LvimCommander", function(o)
        local dirs, layout = {}, nil
        for _, w in ipairs(o.fargs) do
            if w == "float" or w == "area" or w == "bottom" then
                layout = w
            else
                dirs[#dirs + 1] = w
            end
        end
        M.open({ left = dirs[1], right = dirs[2], layout = layout })
    end, {
        nargs = "*",
        complete = function(lead)
            local out = {}
            for _, l in ipairs({ "float", "area", "bottom" }) do
                if l:find(lead, 1, true) == 1 then
                    out[#out + 1] = l
                end
            end
            return vim.list_extend(out, vim.fn.getcompletion(lead, "dir"))
        end,
        desc = "LvimCommander — two-panel file commander ([float|area|bottom] [left] [right])",
    })
    api.nvim_create_user_command("LvimCommanderWhy", function()
        local c = core.closed_by
        if not c then
            return vim.notify("lvim-commander: it was not closed from outside since this session began", vim.log.levels.INFO)
        end
        vim.cmd("new")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.list_extend({ ("closed at %s, current window %s (ft '%s' %s)"):format(c.time, c.win, c.ft, c.buf), "" }, vim.split(c.trace, "\n")))
        vim.bo.buftype, vim.bo.bufhidden = "nofile", "wipe"
    end, { desc = "LvimCommander — what closed it the last time it was closed without being asked" })
end

--- Configure and register the command.
---
--- ```lua
--- require("lvim-commander").setup({
---   hidden = false, sort = "name", open = "edit", cols = { "size", "date" },
---   bookmarks = { dotfiles = "~/.config" },
---   keys = { copy = { "oc", "<F5>" } },                       -- any command's keys, by id (`?` lists them)
---   actions = { { title = "git log", key = "gL", command = "git log --oneline -- {}", mode = "wait" } },
--- })
--- ```
---@param opts? table
function M.setup(opts)
    core.explicit = {}
    for k in pairs(opts or {}) do
        core.explicit[k] = true
    end
    require("lvim-commander.settings").apply()
    core.config = vim.tbl_deep_extend("force", core.config, opts or {})
    if opts and opts.cols then
        core.config.cols = vim.deepcopy(opts.cols)
    end
    M.setup_command()
end

return M
