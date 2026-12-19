--- `:checkhealth lvim-commander`.
local M = {}

function M.check()
    local h = vim.health
    h.start("lvim-commander")
    if vim.fn.has("nvim-0.13") == 1 then
        h.ok("Neovim " .. tostring(vim.version()))
    else
        h.error("Neovim 0.13 or newer is needed")
    end
    local missing = false
    for _, mod in ipairs({ "lvim-utils.pluginhost", "lvim-utils.icons", "lvim-ui.surface", "lvim-picker" }) do
        if pcall(require, mod) then
            h.ok(mod .. " present")
        else
            missing = true
            h.error(mod .. " is not installed — lvim-commander requires it")
        end
    end
    if missing then
        return
    end
    local which = require("lvim-utils.pluginhost").which
    local host = which("lvim-commander-host")
    if host then
        h.ok("lvim-commander-host found: " .. host)
    else
        h.error("lvim-commander-host is not installed — run :LvimCommanderInstall (needs git and cargo)")
    end
    if pcall(require, "lvim-image") then
        h.ok("lvim-image present — pictures in the quick view")
    else
        h.info("lvim-image is not installed — the quick view shows the facts without the picture (optional)")
    end
    if pcall(require, "lvim-space.api.state") then
        h.ok("lvim-space present — tabs are remembered per project")
    else
        h.info("lvim-space is not installed — one shared set of tabs, none per project (optional)")
    end
    if which("lvim-plugin") then
        h.ok("lvim-plugin found — the plugin host (git marks, devices, remotes)")
        for _, prog in ipairs({ "lvim-fuzzy-plugin-git", "lvim-fuzzy-plugin-remote", "lvim-fuzzy-plugin-devices", "lvim-fuzzy-plugin-open", "lvim-fuzzy-plugin-preview" }) do
            if which(prog) then
                h.ok(prog .. " found")
            else
                h.info(prog .. " is not on PATH (optional)")
            end
        end
    else
        h.info("lvim-plugin is not on PATH — no git marks, remotes or devices (optional)")
    end
    if which("lvim-player") then
        h.ok("lvim-player found — sound and video in the preview")
    else
        h.info("lvim-player is not on PATH — no sound or video in the preview (optional; :LvimCommanderInstall builds it)")
    end
    for _, prog in ipairs({ "tar", "unzip", "7z", "bsdtar" }) do
        if vim.fn.executable(prog) == 1 then
            h.ok(prog .. " found (archives)")
        end
    end
end

return M
