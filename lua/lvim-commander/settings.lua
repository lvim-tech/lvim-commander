--- The settings panel (`oS`, and `vc` for the columns): the shared `lvim-ui.tabs` panel, the one the other lvim plugins' settings use, with
--- the settings of lvc grouped in tabs — General, Files, Notifications and Display (the columns have their own dialog, `vc`). What it changes is kept as JSON in the state directory; `setup()` wins over it (as lvc's config.toml wins over its settings).
---@module "lvim-commander.settings"

local core = require("lvim-commander.core")

local M = {}

local KEYS = { "hidden", "sort", "open", "cols", "col_order", "col_drop", "watch", "delete", "key_hints", "cd_on_quit", "notify_min", "icons", "scrollbar" }

local function path()
    return vim.fn.stdpath("state") .. "/lvim-commander/settings.json"
end

--- The saved settings into the config, except what `setup()` named itself (`core.explicit`).
function M.apply()
    core.settings_applied = true
    local ok, lines = pcall(vim.fn.readfile, path())
    if not ok then
        return
    end
    local okj, j = pcall(vim.json.decode, table.concat(lines, "\n"))
    if not (okj and type(j) == "table") then
        return
    end
    for _, k in ipairs(KEYS) do
        if j[k] ~= nil and not (core.explicit or {})[k] then
            core.config[k] = j[k]
        end
    end
end

function M.save()
    local out = {}
    for _, k in ipairs(KEYS) do
        out[k] = core.config[k]
    end
    vim.fn.mkdir(vim.fn.fnamemodify(path(), ":h"), "p")
    vim.fn.writefile({ vim.json.encode(out) }, path())
end

local SORTS = { "name", "ext", "size", "time" }
local OPENS = { "edit", "split", "vsplit", "tabedit" }
local LEVELS = { "debug", "info", "warn", "error" }

--- The rows of the tabs, from the live config.
---@return table[]
local function build()
    local c = core.config
    local function bool(name, label, value)
        return { type = "bool", name = name, label = label, value = value }
    end
    local function select(name, label, options, value)
        return { type = "select", name = name, label = label, options = options, value = value }
    end
    return {
        {
            name = "general",
            label = "General",
            rows = {
                select("open", "a file opens with", OPENS, c.open),
                bool("key_hints", "key hints after the first letter of a group", c.key_hints ~= false),
                bool("scrollbar", "scrollbars beside the panels", c.scrollbar ~= false),
            },
        },
        {
            name = "files",
            label = "Files",
            rows = {
                bool("hidden", "hidden files at start", c.hidden == true),
                select("delete", "delete goes to", { "trash", "direct" }, c.delete or "trash"),
                bool("cd_on_quit", "closing changes Neovim's directory to the panel's", c.cd_on_quit == true),
                select("sort", "sort at start", SORTS, c.sort),
                bool("watch", "follow changes made outside", c.watch ~= false),
            },
        },
        {
            name = "notifications",
            label = "Notifications",
            rows = {
                select("notify_min", "show messages from the level", LEVELS, c.notify_min or "info"),
            },
        },
        {
            name = "display",
            label = "Display",
            rows = {
                bool("icons", "file icons", c.icons ~= false),
            },
        },
    }
end

--- A change of a row.
---@param row table
---@param handle table?
local function changed(row, handle)
    local c = core.config
    local name, v = row.name, row.value
    if name == "key_hints" or name == "cd_on_quit" or name == "hidden" or name == "icons" or name == "scrollbar" then
        c[name] = v == true
    else
        c[name] = v
    end
    M.save()
    if name == "scrollbar" then
        require("lvim-commander.ui").apply_scrollbar()
    end
    core.refresh()
end

--- Open the settings panel.
---@param tab? string
function M.panel(tab)
    local ok, ui = pcall(require, "lvim-ui")
    if not ok then
        return core.toast("lvim-ui is needed for the settings panel", vim.log.levels.WARN)
    end
    local handle
    handle = ui.tabs({
        title = "Commander settings",
        title_pos = "center",
        tabs = build(),
        tab_selector = tab,
        footer_hints = true,
        on_change = function(row)
            changed(row, handle)
        end,
    })
end

return M
