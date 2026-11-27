--- `:checkhealth lvim-commander`.
local M = {}

function M.check()
    local h = vim.health
    h.start("lvim-commander")
    if vim.fn.has("nvim-0.12") == 1 then
        h.ok("Neovim " .. tostring(vim.version()))
    else
        h.error("Neovim 0.12 or newer is needed")
    end
    if vim.fn.executable("lvim-commander-host") == 1 then
        h.ok("lvim-commander-host found: " .. vim.fn.exepath("lvim-commander-host"))
    else
        h.error("lvim-commander-host is not on PATH (build lvim-fuzzy-commander-core: cargo build --release, install the program)")
    end
    for _, mod in ipairs({ "lvim-ui.surface", "lvim-utils.icons" }) do
        if pcall(require, mod) then
            h.ok(mod .. " present")
        else
            h.error(mod .. " is not installed")
        end
    end
    if pcall(require, "lvim-image") then
        h.ok("lvim-image present — pictures in the quick view")
    else
        h.info("lvim-image is not installed — the quick view shows the facts without the picture (optional)")
    end
    if pcall(require, "lvim-picker") then
        h.ok("lvim-picker present — the preview plugins' client, `ff` / `fg`, the mark glyph and the icon provider")
    else
        h.warn("lvim-picker is not installed — no preview of pictures / archives / tables, no `ff` / `fg`")
    end
    if vim.fn.executable("lvim-plugin") == 1 then
        h.ok("lvim-plugin found — the plugin host (git marks, devices, remotes)")
        for _, prog in ipairs({ "lvim-fuzzy-plugin-git", "lvim-fuzzy-plugin-remote", "lvim-fuzzy-plugin-devices", "lvim-fuzzy-plugin-open", "lvim-fuzzy-plugin-preview" }) do
            if vim.fn.executable(prog) == 1 then
                h.ok(prog .. " found")
            else
                h.info(prog .. " is not on PATH (optional)")
            end
        end
    else
        h.info("lvim-plugin is not on PATH — no git marks, remotes or devices (optional)")
    end
    for _, prog in ipairs({ "tar", "unzip", "7z", "bsdtar" }) do
        if vim.fn.executable(prog) == 1 then
            h.ok(prog .. " found (archives)")
        end
    end
end

return M
