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
--- `dir` shows a directory and keeps the saved tabs; `left` / `right` start afresh on those.
---@param opts? { left?: string, right?: string, dir?: string, layout?: string }
function M.open(opts)
    -- nothing has to be installed beforehand: the first time, the helpers are built (in the background), then the commander opens
    if not require("lvim-commander.host").available() then
        if M.installing then
            return vim.notify("lvim-commander: the helpers are still being built…", vim.log.levels.INFO)
        end
        M.installing = true
        return M.install(function(ok)
            M.installing = false
            if ok then
                require("lvim-commander.ui").open(opts)
            end
        end)
    end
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

--- Register `:LvimCommander [toggle] [float|area|bottom] [left] [right]` (`toggle` closes it when it is open).
function M.setup_command()
    api.nvim_create_user_command("LvimCommander", function(o)
        local dirs, layout, toggle = {}, nil, false
        for _, w in ipairs(o.fargs) do
            if w == "toggle" then
                toggle = true
            elseif w == "float" or w == "area" or w == "bottom" then
                layout = w
            else
                dirs[#dirs + 1] = w
            end
        end
        if toggle and core.S then
            return require("lvim-commander.ui").close()
        end
        M.open({ left = dirs[1], right = dirs[2], layout = layout })
    end, {
        nargs = "*",
        complete = function(lead)
            local out = {}
            for _, l in ipairs({ "toggle", "float", "area", "bottom" }) do
                if l:find(lead, 1, true) == 1 then
                    out[#out + 1] = l
                end
            end
            return vim.list_extend(out, vim.fn.getcompletion(lead, "dir"))
        end,
        desc = "LvimCommander — two-panel file commander ([toggle] [float|area|bottom] [left] [right])",
    })
    api.nvim_create_user_command("LvimCommanderInstall", function()
        M.install()
    end, { desc = "LvimCommander — build and install what it runs through (the core host, the plugin host and its plugins): needs git and cargo" })
    api.nvim_create_user_command("LvimCommanderWhy", function()
        local c = core.closed_by
        if not c then
            return vim.notify("lvim-commander: it was not closed from outside since this session began", vim.log.levels.INFO)
        end
        vim.cmd("new")
        vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.list_extend({ ("closed at %s, current window %s (ft '%s' %s)"):format(c.time, c.win, c.ft, c.buf), "" }, vim.split(c.trace, "\n")))
        local extra = { "", ("mode: %s   tab: %s   last command: %s"):format(c.mode or "?", c.tab or "?", c.cmd or ""), "windows: " .. table.concat(c.wins or {}, " "), "", "events and keys before the close (oldest first):" }
        vim.api.nvim_buf_set_lines(0, -1, -1, false, vim.list_extend(extra, c.log or {}))
        vim.bo.buftype, vim.bo.bufhidden = "nofile", "wipe"
    end, { desc = "LvimCommander — what closed it the last time it was closed without being asked" })
end

--- Build and install what the commander runs through (`scripts/install.sh`: the core host, the plugin host and its plugins), in the
--- background; a message says when it is done. Nothing else needs to be installed first.
---@param cb? fun(ok: boolean)
function M.install(cb)
    local script = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":h:h:h") .. "/scripts/install.sh"
    if vim.fn.filereadable(script) ~= 1 then
        return vim.notify("lvim-commander: " .. script .. " is missing", vim.log.levels.ERROR)
    end
    if vim.fn.executable("cargo") ~= 1 or vim.fn.executable("git") ~= 1 then
        return vim.notify("lvim-commander: git and cargo (https://rustup.rs) are needed to build the helpers", vim.log.levels.ERROR)
    end
    vim.notify("lvim-commander: building the helpers (a few minutes the first time)…", vim.log.levels.INFO)
    vim.system({ "sh", script }, { text = true }, function(o)
        vim.schedule(function()
            if o.code == 0 then
                vim.notify("lvim-commander: the helpers are installed", vim.log.levels.INFO)
            else
                vim.notify("lvim-commander: the install failed\n" .. (o.stderr or ""):sub(-600), vim.log.levels.ERROR)
            end
            if cb then
                cb(o.code == 0)
            end
        end)
    end)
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
    if core.config.hijack_dirs then
        require("lvim-commander.hijack").enable()
    end
end

return M
