--- File and directory icons for the panels and the quick view: the picker's provider and colour mode (lvim-utils.icons), so the
--- commander reads like the rest of the set.
---@module "lvim-commander.icons"

local M = {}

--- The icon of an entry, as `glyph, hl`; nil when icons are off.
---@param name string
---@param is_dir boolean
---@return string?, string?
function M.of(name, is_dir)
    if require("lvim-commander.core").config.icons == false then
        return nil
    end
    local iconlib = require("lvim-utils.icons")
    local pcfg = require("lvim-picker.config")
    if pcfg.show_icons == false then
        return nil
    end
    local r = iconlib.get(name, {
        provider = pcfg.icon_provider,
        color_mode = pcfg.icon_color_mode,
        kind = is_dir and "directory" or nil,
    })
    return r.glyph, r.hl
end

--- The icon as a winbar fragment (`%#hl#glyph %#bar#`), on the background of `bar_hl` like the picker's preview bar draws it; "" when
--- there is no icon.
---@param name string
---@param is_dir boolean
---@param bar_hl string  the highlight group of the bar segment the icon sits in
---@return string
function M.bar(name, is_dir, bar_hl)
    local iconlib = require("lvim-utils.icons")
    local pcfg = require("lvim-picker.config")
    if pcfg.show_icons == false then
        return ""
    end
    local r = iconlib.get(name, { provider = pcfg.icon_provider, color_mode = pcfg.icon_color_mode, kind = is_dir and "directory" or nil })
    local gl = r.glyph
    if not gl or gl == "" then
        return ""
    end
    gl = gl:gsub("%%", "%%%%")
    local img = iconlib.on_bg(r, bar_hl)
    return img and ("%#" .. img .. "#" .. gl .. "%#" .. bar_hl .. "# ") or (gl .. " ")
end

return M
