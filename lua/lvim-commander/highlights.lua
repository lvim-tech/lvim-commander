--- The colours of the terminal lvc, as highlight groups: its palette names (blue, green, yellow, red, orange, teal, purple, magenta, cyan,
--- comment) taken from the lvim colorscheme's palette, the way lvc takes them (teal is the palette's cyan, purple its magenta). Re-evaluated
--- when the colorscheme changes.
---@module "lvim-commander.highlights"

local M = {}

local done = false

function M.setup()
    if done then
        return
    end
    done = true
    local ok, hl = pcall(require, "lvim-utils.highlight")
    if not ok then
        return
    end
    hl.bind(function(c)
        local function fg(k, fallback)
            return { fg = c[k] or c[fallback] or c.fg }
        end
        local blend = require("lvim-utils.highlight").blend
        -- lvc's palette: the terminal's own colours, which the lvim palette names too (its `teal` and `purple`, not the ANSI cyan / magenta);
        -- the orange is the palette's orange (the owner of a file); the dim text is the text blended 0.6 into the background
        return {
            LvimCommanderBlue = fg("blue"),
            LvimCommanderGreen = fg("green"),
            LvimCommanderYellow = fg("yellow"),
            LvimCommanderRed = fg("red"),
            LvimCommanderOrange = fg("orange", "yellow"),
            LvimCommanderCyan = fg("cyan"),
            LvimCommanderTeal = fg("teal", "cyan"),
            LvimCommanderMagenta = fg("magenta"),
            LvimCommanderPurple = fg("purple", "magenta"),
            LvimCommanderComment = { fg = blend(c.fg, c.bg_dark, 0.6) },
            LvimCommanderBlueBold = { fg = c.blue, bold = true },
            -- the title bar of lvc: the bar is the blue at 0.2 over the background, FILES / the active tab the same turned over
            LvimCommanderBar = { fg = c.blue, bg = require("lvim-utils.highlight").blend(c.blue, c.bg, 0.2) },
            -- the tabs: lvc lights the active one like a footer label (yellow on its tint) and leaves the others like a footer key (blue on its tint)
            LvimCommanderTabOff = { fg = c.blue, bg = require("lvim-utils.highlight").blend(c.blue, c.bg, 0.3) },
            LvimCommanderTabOn = { fg = c.yellow, bg = require("lvim-utils.highlight").blend(c.yellow, c.bg, 0.2) },
            LvimCommanderChip = { fg = require("lvim-utils.highlight").blend(c.blue, c.bg, 0.2), bg = c.blue, bold = true },
            LvimCommanderGreenBold = { fg = c.green, bold = true },
            LvimCommanderCyanBold = { fg = c.cyan, bold = true },
            LvimCommanderRedBold = { fg = c.red, bold = true },
        }
    end)
end

--- The group of a palette name (`"blue"` → `LvimCommanderBlue`).
---@param name string
---@return string
function M.group(name)
    return "LvimCommander" .. name:sub(1, 1):upper() .. name:sub(2)
end

return M
