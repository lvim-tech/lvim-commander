--- The commander's window: the lvim-ui surface with the two panels, the title with the tabs, the bars of each panel, the quick view
--- (with its picture through lvim-image) and the remembered tabs. The model is `core`; the commands are `commands`.
---@module "lvim-commander.ui"

local core = require("lvim-commander.core")
local api = vim.api

local M = {}

local function S()
    return core.S
end

-- ── small formatting helpers ─────────────────────────────────────────────────────────────────────────────────────────────────────────

---@param n number
---@return string
local function human(n)
    local u = { "B", "K", "M", "G", "T" }
    local i = 1
    while n >= 1024 and i < #u do
        n, i = n / 1024, i + 1
    end
    return i == 1 and ("%d B"):format(n) or ("%.1f %s"):format(n, u[i])
end
M.human = human

---@param mode integer
---@param dir boolean
---@return string
local function mode_str(mode, dir)
    local out = { dir and "d" or "-" }
    for shift = 6, 0, -3 do
        local b = bit.rshift(mode, shift)
        out[#out + 1] = bit.band(b, 4) ~= 0 and "r" or "-"
        out[#out + 1] = bit.band(b, 2) ~= 0 and "w" or "-"
        out[#out + 1] = bit.band(b, 1) ~= 0 and "x" or "-"
    end
    return table.concat(out)
end

local names = {}
---@param kind "u"|"g"
---@param id integer
---@return string
local function id_name(kind, id)
    if not names[kind] then
        local map = {}
        local ok, lines = pcall(vim.fn.readfile, kind == "u" and "/etc/passwd" or "/etc/group")
        for _, l in ipairs(ok and lines or {}) do
            local n, num = l:match("^([^:]*):[^:]*:(%d+):")
            if n then
                map[tonumber(num)] = n
            end
        end
        names[kind] = map
    end
    return names[kind][id] or tostring(id)
end

local function group(name)
    return require("lvim-commander.highlights").group(name)
end

--- The tables of colours the helper has told (`lvim-commander.meta`): lvc draws with the very same ones. `{}` before the answer (a name then
--- keeps the text's own colour).
---@return table
local function meta()
    return require("lvim-commander.meta").get() or {}
end

--- The highlight group of a palette name from the tables, or nil.
---@param name string?
---@return string?
local function colour(name)
    return name and group(name) or nil
end

--- The size's colour by its unit (the helper's `size` table): bytes dim.
---@param text string  `human(size)`
---@return string?
local function size_hl(text)
    local s = meta().size
    return s and colour(s.units[text:sub(-1)] or s.bytes) or nil
end

--- The date's colour by age (the helper's `age` steps, youngest first).
---@param t number
---@return string?
local function date_hl(t)
    local a = meta().age
    if not a then
        return nil
    end
    local age = os.time() - t
    for _, step in ipairs(a.steps) do
        if age < step[1] then
            return colour(step[2])
        end
    end
    return colour(a.older)
end

--- `drwxr-xr-x` with a colour per meaning, as lvc: the type, r yellow, w red, x green, the special bits magenta, `-` dim.
---@param mode string
---@return { [1]: integer, [2]: integer, [3]: string }[]  spans in bytes of `mode`
local function mode_spans(mode)
    local spans = {}
    local p = meta().perms
    if not p then
        return spans
    end
    for i = 1, #mode do
        local ch = mode:sub(i, i)
        -- as the helper's `perms`: a dash dim, the type letter (first) by its table, a right by its letter, any other first letter its own colour
        local hl
        if ch == "-" then
            hl = meta().dim
        elseif i == 1 and p.type[ch] then
            hl = p.type[ch]
        elseif p.chars[ch] then
            hl = p.chars[ch]
        elseif i == 1 then
            hl = p.type_other
        end
        if hl then
            spans[#spans + 1] = { i - 1, i, group(hl) }
        end
    end
    return spans
end

--- The colour of a name: folders blue, executables green, links cyan, broken links red; plain files none.
---@param e table
---@return string?
local function name_hl(e)
    if e.broken == true then
        return group("red")
    elseif e.kind == "link" or (e.target and e.target ~= vim.NIL) then
        return group("cyan")
    elseif e.dir then
        return group("blueBold") -- a folder's name is bold blue in lvc
    elseif bit.band(e.mode or 0, 73) ~= 0 then
        return group("green")
    end
end

--- The columns beside a name: `{ text, hl, spans? }` parts in the order of `config.cols`.
---@param e table
---@param p LvimCommanderPanel
---@param skip? table<string, boolean>  the columns left out (the panel is too narrow for them)
---@return table[]
local function columns(e, p, skip)
    local out = {}
    if e.up then
        return out
    end
    for _, c in ipairs(core.config.cols) do
        if skip and skip[c] then
            -- left out
        elseif c == "git" then
            if p.git then
                local x, y = require("lvim-commander.git").mark(p, e)
                -- two cells, the letters right-aligned: both when the index and the work tree both have something, else the one letter in
                -- the right cell (the marks of every entry end in the same column)
                local hx, hy = x ~= nil and x ~= " ", y ~= nil and y ~= " "
                if hx and hy then
                    out[#out + 1] = { x .. y, "git", x = x, y = y }
                else
                    out[#out + 1] = { " " .. (hy and y or (hx and x) or " "), "git", x = nil, y = hy and y or nil, only_x = (not hy) and hx and x or nil }
                end
            end
        elseif c == "type" then
            -- which kind it is (the helper's `kinds`: its text and its colour)
            local which = "file"
            if e.broken == true then
                which = "broken"
            elseif e.kind == "link" or (e.target and e.target ~= vim.NIL) then
                which = "link"
            elseif e.dir then
                which = "dir"
            elseif bit.band(e.mode or 0, 73) ~= 0 then
                which = "exec"
            end
            local k
            for _, c2 in ipairs(meta().kinds or {}) do
                if c2.name == which then
                    k = c2
                end
            end
            out[#out + 1] = { ("%-4s"):format(k and k.text or which:upper()), k and group(k.colour) or nil }
        elseif c == "size" then
            local w = p._size_w or 8
            if e.dir then
                out[#out + 1] = { ("%" .. w .. "s"):format((e.count and e.count ~= vim.NIL) and ("(" .. e.count .. ")") or "(?)"), colour(meta().dir_size) }
            else
                local h = human(e.size or 0)
                out[#out + 1] = { ("%" .. w .. "s"):format(h), size_hl(h) }
            end
        elseif c == "date" then
            out[#out + 1] = { os.date("%Y-%m-%d %H:%M", e.mtime or 0), date_hl(e.mtime or 0) }
        elseif c == "perms" then
            local m = mode_str(e.mode or 0, e.dir)
            out[#out + 1] = { m, nil, spans = mode_spans(m) }
        elseif c == "owner" then
            local o = id_name("u", e.uid or 0)
            local who = meta().owner
            out[#out + 1] = { ("%-10s"):format(o:sub(1, 10)), who and colour((e.uid or 0) == 0 and who.root or who.other) or nil }
        elseif c == "group" then
            out[#out + 1] = { ("%-8s"):format(id_name("g", e.gid or 0):sub(1, 8)), colour(meta().group) }
        end
    end
    return out
end

--- The info line under a panel: the selected entry's mode, owner:group, size and date, each in its own colour (as lvc's `put_facts`).
---@param e table?
---@return string, table[]  the line and its `{ c0, c1, hl }` spans
local function info_line(e)
    if not e or e.up then
        return "", {}
    end
    if e.trash_item then
        return " " .. e.trash_item.original .. "  " .. (e.trash_item.deleted or ""), {}
    end
    local spans = {}
    local mode = mode_str(e.mode or 0, e.dir)
    local line = " "
    for _, sp in ipairs(mode_spans(mode)) do
        spans[#spans + 1] = { #line + sp[1], #line + sp[2], sp[3] }
    end
    line = line .. mode .. "  "
    local function put(text, hl)
        if hl then
            spans[#spans + 1] = { #line, #line + #text, group(hl) }
        end
        line = line .. text
    end
    local user = id_name("u", e.uid or 0)
    local m = meta()
    local who = m.owner or {}
    put(user, (e.uid or 0) == 0 and who.root or who.other)
    put(":", m.dim)
    put(id_name("g", e.gid or 0), m.group)
    line = line .. "  "
    if e.dir then
        put("DIR", m.dir_size)
    else
        local h = human(e.size or 0)
        local sh = size_hl(h)
        if sh then
            spans[#spans + 1] = { #line, #line + #h, sh }
        end
        line = line .. h
    end
    line = line .. "  "
    local d = os.date("%Y-%m-%d %H:%M", e.mtime or 0)
    local dh = date_hl(e.mtime or 0)
    if dh then
        spans[#spans + 1] = { #line, #line + #d, dh }
    end
    line = line .. d
    return line, spans
end

-- ── rendering a panel ────────────────────────────────────────────────────────────────────────────────────────────────────────────────

---@param idx integer
---@param width integer?
---@param height integer?
---@param pseudo? LvimCommanderPanel  a panel that is not one of the two (the quick view of a directory): no selection, no filter typing
---@return string[], table[]
local function render_panel(idx, width, height, pseudo)
    local s = S()
    local p = pseudo or (s and s.panels[idx])
    if not p then
        return {}, {}
    end
    local icons = require("lvim-commander.icons")
    local marker = require("lvim-picker.config").marker
    local lines, hls = {}, {}
    local all = require("lvim-commander.core").rows(p)
    local fr = 1 -- the filter row (in the quick view of a directory it is the blue bar with the hint to scroll)
    local vh = math.max(1, (height or 20) - 2 - fr) -- less the winbar row, the filter row and the info row
    p.top = math.max(1, math.min(p.top or 1, math.max(1, #all - vh + 1)))
    if pseudo then
        -- the quick view of a directory scrolls with C-d / C-u (and J / K): its own offset
        p.top = math.max(1, math.min((s.qv_off or 0) + 1, math.max(1, #all - vh + 1)))
        s.qv_off = p.top - 1
    elseif p.sel < p.top then
        p.top = p.sel
    elseif p.sel > p.top + vh - 1 then
        p.top = p.sel - vh + 1
    end
    -- the size column is as wide as its widest value on screen (lvc: no padding past the longest)
    local sw = 0
    for li = p.top, math.min(#all, p.top + vh - 1) do
        local e = all[li]
        if not e.up then
            local t = e.dir and ((e.count and e.count ~= vim.NIL) and ("(" .. e.count .. ")") or "(?)") or human(e.size or 0)
            sw = math.max(sw, #t)
        end
    end
    p._size_w = math.max(sw, 1)
    -- the filter row, as lvc has it under the path bar: the hint, or the query being typed
    local typing = (not pseudo) and s.typing == idx
    local qrow = ((p.query ~= "" or typing) and (" \u{f002}  " .. p.query .. (typing and "█" or ""))) or (" \u{f002}  " .. ((s.active == idx and not pseudo) and "C-f or / to filter" or ""))
    -- the quick view of a directory has no filter: its bar is blue as the panels' but without the magnifier, and tells how to scroll
    if pseudo then
        -- which rows are shown (from – to / all), and at the right end how to scroll
        local last = math.min(#all, p.top + vh - 1)
        local left = #all == 0 and " 0 / 0" or (" %d–%d / %d"):format(p.top, last, #all)
        local hint = #all > vh and "C-d C-u to scroll " or "" -- nothing to scroll when every row shows
        local gap = math.max(1, (width or 40) - vim.fn.strdisplaywidth(left) - vim.fn.strdisplaywidth(hint))
        lines[1] = left .. string.rep(" ", gap) .. hint
    else
        lines[1] = qrow
    end
    -- the search bar is blue, as lvc's: the icon on the strong tint, the rest on the light one
    local icon_end = #" \u{f002}  "
    hls[#hls + 1] = { 0, 0, -1, "LvimUiPickerInput", 120 }
    if not pseudo then
        hls[#hls + 1] = { 0, 0, icon_end, "LvimUiPickerPrompt", 125 }
    end
    -- when the panel is too narrow the columns disappear by `config.col_rank` (the least important goes first) until the names have room
    local skip = {}
    do
        local sample
        for li = p.top, math.min(#all, p.top + vh - 1) do
            if not all[li].up then
                sample = all[li]
                break
            end
        end
        if sample then
            local rank = require("lvim-commander.columns").importance()
            for ri = #rank, 1, -1 do
                local k = rank[ri]
                local cw = 0
                for _, c in ipairs(columns(sample, p, skip)) do
                    cw = cw + vim.fn.strdisplaywidth(c[1]) + 1
                end
                if (width or 40) - cw - 5 >= 14 then
                    break
                end
                skip[k] = true
            end
        end
    end
    for li = p.top, math.min(#all, p.top + vh - 1) do
        local e = all[li]
        local i = li - p.top + 1 + fr
        local marked = p.marks[e.name] == true
        local name = e.name .. (e.dir and not e.up and "/" or "")
        local glyph, ghl = icons.of(e.up and ".." or e.name, e.dir)
        glyph = glyph or ""
        local gtxt = glyph ~= "" and (glyph .. " ") or ""
        local lead = marked and marker or " "
        local cols = columns(e, p, skip)
        local cw = 0
        for _, c in ipairs(cols) do
            cw = cw + vim.fn.strdisplaywidth(c[1]) + 1
        end
        local room = math.max(8, (width or 40) - cw - vim.fn.strdisplaywidth(lead) - vim.fn.strdisplaywidth(gtxt) - 1)
        local nm = name
        -- a name that does not fit is cut so that it still leaves the one space before the columns (every row's columns start at the same place)
        if vim.fn.strdisplaywidth(nm) > room - 1 then
            nm = vim.fn.strcharpart(nm, 0, math.max(1, room - 2)) .. "…"
        end
        local pad = math.max(1, room - vim.fn.strdisplaywidth(nm))
        local head = lead .. gtxt .. nm .. string.rep(" ", pad)
        local line = head
        local col = #head
        local col_hls = {}
        for _, c in ipairs(cols) do
            line = line .. " "
            col = col + 1
            if c[2] == "git" then
                local git = require("lvim-commander.git")
                if c.x and c.x ~= " " and c.y and c.y ~= " " then
                    col_hls[#col_hls + 1] = { col, col + 1, git.x_hl(c.x) }
                    col_hls[#col_hls + 1] = { col + 1, col + 2, git.y_hl(c.y) }
                elseif c.y and c.y ~= " " then
                    col_hls[#col_hls + 1] = { col + 1, col + 2, git.y_hl(c.y) }
                elseif c.only_x then
                    col_hls[#col_hls + 1] = { col + 1, col + 2, git.x_hl(c.only_x) }
                end
            elseif c.spans then
                for _, sp in ipairs(c.spans) do
                    col_hls[#col_hls + 1] = { col + sp[1], col + sp[2], sp[3] }
                end
            elseif c[2] then
                col_hls[#col_hls + 1] = { col, col + #c[1], c[2] }
            end
            line = line .. c[1]
            col = col + #c[1]
        end
        lines[i] = line
        -- the rows of lvc: the yellow text on alternating tints, a stronger one under the cursor
        local odd = (li % 2) == 1
        hls[#hls + 1] = {
            i - 1, 0, -1,
            li == p.sel and (odd and "LvimUiMsgAreaSelOdd" or "LvimUiMsgAreaSelEven") or (odd and "LvimUiMsgAreaRowOdd" or "LvimUiMsgAreaRowEven"),
            li == p.sel and 200 or 100,
        }
        local c0 = #lead
        if marked then
            hls[#hls + 1] = { i - 1, 0, #lead, "LvimUiPickerMarker", 220 }
        end
        if gtxt ~= "" and ghl and ghl ~= "" then
            hls[#hls + 1] = { i - 1, c0, c0 + #glyph, ghl, 210 }
        end
        local nhl = name_hl(e)
        if nhl then
            hls[#hls + 1] = { i - 1, c0 + #gtxt, c0 + #gtxt + #nm, nhl, 205 }
        end
        for _, ch in ipairs(col_hls) do
            if ch[3] and ch[3] ~= "" then
                hls[#hls + 1] = { i - 1, ch[1], ch[2], ch[3], 206 }
            end
        end
    end
    -- an empty folder in the quick view says so, under the icons' column
    if pseudo and #all == 0 then
        lines[2] = " No data"
        hls[#hls + 1] = { 1, 1, -1, "LvimCommanderComment", 100 }
    end
    for i = #lines + 1, vh + fr do
        lines[i] = ""
    end
    local text, spans = info_line(all[p.sel])
    lines[vh + fr + 1] = text
    -- (no bar colour under the info: lvc draws it on the panel's own background)
    for _, sp in ipairs(spans) do
        hls[#hls + 1] = { vh + fr, sp[1], sp[2], sp[3], 95 }
    end
    return lines, hls
end

--- What the quick-view panel shows (the preview of the active panel's entry, scrolled).
---@param width integer?
---@param height integer?
---@return string[], table[]
local function render_quick(width, height)
    local s = S()
    local cur = core.current(s.active)
    local src = s.panels[s.active]
    s.qv_pseudo, s.qv_ft, s.qv_scroll = nil, nil, nil
    -- a directory is shown as a panel is: the same rows, columns and colours, no selection
    if cur and cur.dir and not src.remote and (not src.trash or cur.trash_item) then
        local path = core.path_of(src, cur)
        local entries = require("lvim-commander.preview").dir_entries(path, src.hidden, src.sort)
        local pseudo = core.new_panel(path)
        pseudo.entries, pseudo.sel, pseudo.hidden, pseudo.sort = entries or {}, 0, src.hidden, src.sort
        pseudo.no_up = true -- the quick view of a directory has no `..` row
        -- the git marks and the branch of that folder, as the panels have them: asked once for each folder shown, kept
        s.qv_git = s.qv_git or {}
        local have = s.qv_git[path]
        if have == nil then
            s.qv_git[path] = false
            require("lvim-commander.git").read_dir(path, function(g)
                if S() then
                    S().qv_git[path] = g or false
                    core.refresh()
                end
            end)
        elseif have then
            pseudo.git = have
        end
        s.qv_pseudo = pseudo
        return render_panel(nil, width, height, pseudo)
    end
    -- a folder on another machine: listed by the plugin (asked once, kept), then drawn as a panel is
    if cur and cur.dir and src.remote and not cur.up then
        local rpath = core.path_of(src, cur)
        local key = src.remote .. "\0" .. rpath .. (src.hidden and "\0h" or "")
        s.qv_rem = s.qv_rem or {}
        local have = s.qv_rem[key]
        if have == nil then
            s.qv_rem[key] = false
            require("lvim-commander.remote").list_path(src.remote, rpath, src.hidden, function(rows, why)
                if S() then
                    S().qv_rem[key] = rows or { why = why or "no answer" }
                    core.refresh()
                end
            end)
        end
        if not have then
            return { " …" }, {}
        end
        if have.why then
            return { " " .. have.why }, {}
        end
        local pseudo = core.new_panel(rpath)
        pseudo.entries, pseudo.sel, pseudo.hidden, pseudo.sort = have, 0, src.hidden, src.sort
        pseudo.no_up = true
        s.qv_pseudo = pseudo
        return render_panel(nil, width, height, pseudo)
    end
    -- a file on another machine: its copy (downloaded once, kept by the plugin) is read as a local file is
    local shown_src, shown_cur = src, cur
    if cur and not cur.dir and not cur.up and src.remote then
        local rpath = core.path_of(src, cur)
        local key = src.remote .. "\0" .. rpath .. "\0" .. tostring(cur.size) .. "\0" .. tostring(cur.mtime)
        s.qv_rem_file = s.qv_rem_file or {}
        local have = s.qv_rem_file[key]
        if have == nil then
            s.qv_rem_file[key] = false
            require("lvim-commander.remote").preview_copy(src.remote, rpath, cur, function(path, why)
                if S() then
                    S().qv_rem_file[key] = path or { why = why or "no copy" }
                    core.refresh()
                end
            end)
        end
        if not have then
            return { " …" }, {}
        end
        if type(have) == "table" then
            return { " " .. have.why }, {}
        end
        -- the copy is a local file: the same code reads it
        shown_src = { dir = vim.fn.fnamemodify(have, ":h") }
        shown_cur = { name = vim.fn.fnamemodify(have, ":t"), size = cur.size, mtime = cur.mtime }
    end
    local lines, hls, ft = require("lvim-commander.preview").lines(shown_cur, shown_src)
    -- the lines are the preview's cache: the bar and the indent below go on a copy, or every redraw would add another bar
    lines, hls = vim.list_slice(lines), vim.deepcopy(hls or {})
    s.qv_ft = ft
    -- a picture: its lines are the facts and the rows it is drawn over, whole; its window is scrolled instead (sync_picture,
    -- which tells the scrollbar too)
    if shown_cur and require("lvim-commander.preview").picture(shown_cur, shown_src) then
        return lines, hls
    end
    local total = #lines
    local visible = math.max(1, (height or 20) - 2) -- less the winbar row and the bar
    local off = math.max(0, math.min(s.qv_off or 0, math.max(0, total - visible)))
    s.qv_off = off
    s.qv_scroll = { off = off, total = total, rows = visible, top = 2, bottom = 0 } -- (the winbar and the blue bar are above the text)
    if off > 0 then
        lines = vim.list_slice(lines, off + 1)
        local shifted = {}
        for _, h in ipairs(hls) do
            if h[1] - off >= 0 then
                h[1] = h[1] - off
                shifted[#shifted + 1] = h
            end
        end
        hls = shifted
    end
    -- the blue bar over the text, as over a directory: which lines are shown (from – to / all), and at the right end how to scroll
    local last = math.min(total, off + visible)
    local left = total == 0 and " 0 / 0" or (" %d–%d / %d"):format(off + 1, last, total)
    local hint = total > visible and "C-d C-u to scroll " or "" -- nothing to scroll when every line shows
    local gap = math.max(1, (width or 40) - vim.fn.strdisplaywidth(left) - vim.fn.strdisplaywidth(hint))
    -- the text starts where the icons of the rows do (one cell in): a space before every line, the colours move with it
    for i = 1, #lines do
        lines[i] = " " .. lines[i]
    end
    for _, h in ipairs(hls) do
        h[2] = h[2] + 1
        if h[3] and h[3] >= 0 then
            h[3] = h[3] + 1
        end
    end
    table.insert(lines, 1, left .. string.rep(" ", gap) .. hint)
    if total == 0 then
        lines[2] = " No data"
        hls[#hls + 1] = { 1, 1, -1, "LvimCommanderComment", 100 }
    end
    for _, h in ipairs(hls) do
        h[1] = h[1] + 1
    end
    table.insert(hls, 1, { 0, 0, -1, "LvimUiPickerInput", 120 })
    return lines, hls
end

-- ── the picture of the quick view ────────────────────────────────────────────────────────────────────────────────────────────────

--- The facts of a picture (lvim-picker.media's desc) with every value wrapped to `width` columns: a long one goes on in the rows
--- under it (no label there), broken after a `·` where it can be, else at a space.
---@param desc table
---@param width integer
---@return table
local function wrap_facts(desc, width)
    local lw = 0
    for _, row in ipairs(desc.info or {}) do
        lw = math.max(lw, vim.fn.strdisplaywidth(row[1]))
    end
    local vw = math.max(8, width - lw - 3)
    local info = {}
    for _, row in ipairs(desc.info or {}) do
        local label, rest = row[1], tostring(row[2] or "")
        while vim.fn.strdisplaywidth(rest) > vw do
            -- the last break that fits: after a `  ·  `, else a space, else hard
            local cut
            local fit = vim.fn.strcharpart(rest, 0, vw)
            local d = fit:match("^.*()  ·  ")
            if d and d > 1 then
                cut, rest = fit:sub(1, d - 1), rest:sub(d + #"  ·  ")
            else
                local sp = fit:match("^.*() ")
                if sp and sp > 1 then
                    cut, rest = fit:sub(1, sp - 1), rest:sub(sp + 1)
                else
                    cut, rest = fit, rest:sub(#fit + 1)
                end
            end
            info[#info + 1] = { label, cut }
            label = ""
        end
        info[#info + 1] = { label, rest }
    end
    return vim.tbl_extend("force", {}, desc, { info = info })
end

--- A picture's preview scrolls its window (the picture's cells move with the text): `qv_off` rows down, kept inside what is there,
--- and the scrollbar told so.
---@param pan table
local function scroll_picture(pan)
    local s = S()
    if not (s and pan.win and api.nvim_win_is_valid(pan.win)) then
        return
    end
    local total = api.nvim_buf_line_count(pan.buf)
    local rows = api.nvim_win_get_height(pan.win)
    local off = math.max(0, math.min(s.qv_off or 0, total - rows))
    s.qv_off = off
    pcall(api.nvim_win_call, pan.win, function()
        vim.fn.winrestview({ topline = off + 1, lnum = off + 1, col = 0 })
    end)
    s.qv_scroll = total > rows and { off = off, total = total, rows = rows, top = 0, bottom = 0 } or nil
end

---@param pan table
local function sync_picture(pan)
    local s = S()
    local want = s and s.quick and require("lvim-commander.preview").picture(core.current(s.active), s.panels[s.active])
    local old = s and s.placement
    local function drop()
        if old then
            pcall(function()
                old.pl:close()
            end)
            s.placement = nil
        end
    end
    if not want or not (pan.win and api.nvim_win_is_valid(pan.win)) then
        return drop()
    end
    local h = api.nvim_win_get_height(pan.win)
    local info = vim.fn.getwininfo(pan.win)[1] or {}
    local w = math.max(1, api.nvim_win_get_width(pan.win) - (info.textoff or 0))
    -- as lvc: the facts in a column at the left (a long value, as a video's artist, wrapped there) and the picture beside them,
    -- or the facts above the picture — whichever leaves the picture bigger
    local media = require("lvim-picker.media")
    local side, facts, desc, full_rows = false, want.facts or {}, want.desc, nil
    do
        local pw, ph = tonumber(want.picture.width) or 16, tonumber(want.picture.height) or 9
        local okc, cell = pcall(function()
            return require("lvim-image.terminal").cell_size()
        end)
        local cw, chh = 10, 20
        if okc and type(cell) == "table" then
            cw, chh = tonumber(cell.w) or 10, tonumber(cell.h) or 20
        end
        --- the cells a picture fills in an area of c × r cells, keeping its shape
        local function fill(c, r)
            if c < 1 or r < 1 then
                return 0
            end
            local k = math.min(c * cw / pw, r * chh / ph)
            return (pw * k / cw) * (ph * k / chh)
        end
        local function widest(ls)
            local m = 0
            for _, l in ipairs(ls) do
                m = math.max(m, vim.fn.strdisplaywidth(l))
            end
            return m
        end
        -- the column: as narrow as the picture wants for its whole height, but no narrower than its facts fit in that height
        local col_desc, col_facts = desc, facts
        local fw = widest(facts)
        if desc then
            local need = math.ceil(h * chh * pw / (ph * cw))
            for cwid = math.max(20, w - need - 2), fw do
                local d = wrap_facts(desc, cwid)
                local ls = media.lines(d)
                if #ls <= h or cwid == fw then
                    col_desc, col_facts = d, ls
                    break
                end
            end
        end
        -- beside the facts when the picture is not squeezed there (a third of the width at least, and as big as it would be
        -- seen under the facts); else under them on the whole width, as tall as that makes it, and the preview scrolls
        local side_cols = w - widest(col_facts) - 2
        if side_cols >= w / 3 and fill(side_cols, h) >= fill(w, h - #facts) then
            side, facts, desc = true, col_facts, col_desc
        else
            full_rows = math.max(4, math.ceil(w * cw * ph / (pw * chh)))
        end
    end
    if old and old.pic == want.picture and old.win == pan.win and old.buf == pan.buf and old.h == h and old.w == w then
        if pcall(function()
            old.pl:render_placeholder()
        end) then
            pcall(media.paint, pan.buf, old.desc or want.desc)
            return scroll_picture(pan)
        end
    end
    drop()
    local ok, li = pcall(require, "lvim-image")
    if not ok then
        return
    end
    for _, o in ipairs({ "number", "relativenumber", "list", "cursorline", "wrap" }) do
        pcall(function()
            vim.wo[pan.win][o] = false
        end)
    end
    local pl = li.attach(pan.buf, pan.win, want.picture.path or want.picture, {
        header = (not side) and facts or nil,
        gutter = side and facts or nil,
        center = false,
        max_width = w,
        -- (the height of the whole: lvim-image takes the rows of the facts above off it itself)
        max_height = side and h or (full_rows and full_rows + #facts) or math.max(4 + #facts, h),
    })
    if pl then
        s.placement = { pl = pl, pic = want.picture, win = pan.win, buf = pan.buf, h = h, w = w, desc = desc }
        pcall(media.paint, pan.buf, desc)
        scroll_picture(pan)
    end
end

-- ── the winbar of a panel ────────────────────────────────────────────────────────────────────────────────────────────────────────────

---@param t string
---@return string
local function esc(t)
    return (t:gsub("%%", "%%%%"))
end

--- What follows the folder's name in the bar, as in lvc: the folder it is in (`~/.config/`), nothing for `/`.
---@param dir string
---@return string
local function parent_label(dir)
    if dir == "/" then
        return ""
    end
    local up = vim.fn.fnamemodify(dir, ":h")
    local shown = vim.fn.fnamemodify(up, ":~")
    return shown:sub(-1) == "/" and shown or (shown .. "/")
end

--- The groups of the bar's coloured words (the branch, the marks): lvc's colours on the bar's own background — `kind` is the bar group they sit
--- on (`LvimUiPeekFile` for the active panel, `LvimUiPeekFileBar` for the other).
---@param kind string
---@param colour string
---@return string
local function bar_group(kind, colour)
    local bold = kind == "LvimUiPeekFile" -- bold on the active panel's bar only, as lvc
    local name = "LvimCommanderWb" .. kind:gsub("LvimUiPeek", "") .. colour
    local bg = vim.api.nvim_get_hl(0, { name = kind, link = false }).bg
    local fg = vim.api.nvim_get_hl(0, { name = require("lvim-commander.highlights").group(colour), link = false }).fg
    local cur = vim.api.nvim_get_hl(0, { name = name, link = false })
    if cur.bg ~= bg or cur.fg ~= fg or (cur.bold or false) ~= bold then
        vim.api.nvim_set_hl(0, name, { fg = fg, bg = bg, bold = bold })
    end
    return name
end

--- The git part of the bar as statusline text: each word in its colour, then back to the bar's group.
---@param p table
---@param kind string
---@return string
local function git_bar_text(p, kind)
    local segs = require("lvim-commander.git").bar_segments(p)
    if not segs then
        return ""
    end
    local out = {}
    for _, sg in ipairs(segs) do
        out[#out + 1] = ("%%#%s#%s"):format(bar_group(kind, sg[2]), esc(sg[1]))
    end
    out[#out + 1] = "%#" .. kind .. "#  "
    return table.concat(out)
end

---@param idx integer
---@param pan table
---@param previewing boolean
local function set_winbar(idx, pan, previewing)
    local s = S()
    local p = s.panels[idx]
    local icons = require("lvim-commander.icons")
    if previewing and s.qv_pseudo then
        p = s.qv_pseudo -- the directory shown as a panel gets a panel's bar
    elseif previewing then
        local cur = core.current(s.active)
        local label = cur and not cur.up and cur.name or "Quick view"
        vim.wo[pan.win].winbar = "%#LvimUiPeekFile# "
            .. ((cur and not cur.up) and icons.bar(cur.name, cur.dir == true, "LvimUiPeekFile") or "")
            .. esc(label)
            .. " %#LvimUiPeekFileBar#%="
        return
    end
    if p.trash then
        vim.wo[pan.win].winbar = "%#LvimUiPeekFile#  Trash %#LvimUiPeekFileBar#%=%#LvimUiPeekFile# " .. #(p.trash_items or {}) .. " items "
        return
    end
    local tail = vim.fn.fnamemodify(p.dir, ":t")
    tail = tail ~= "" and tail or "/"
    -- as lvc: the sort, and `· hidden` only while the hidden files show
    -- the row of the cursor of the rows shown (`..` is none), as lvc's bar has it: "7/25", with a filter "7/12 (25)"
    local rows_ = core.rows(p)
    local shown, pos = 0, 0
    for i, e in ipairs(rows_) do
        if not e.up then
            shown = shown + 1
            if i <= (p.sel or 0) then
                pos = pos + 1
            end
        end
    end
    local all = 0
    for _, e in ipairs(p.entries or {}) do
        if not e.up then
            all = all + 1
        end
    end
    local count = (p.query ~= "" and all ~= shown) and ("%d/%d (%d) · "):format(pos, shown, all) or ("%d/%d · "):format(pos, shown)
    local right = ("%s%s%s%s%s"):format(
        count,
        p.sort,
        p.hidden and " · hidden" or "",
        p.reverse and " ↑" or "",
        (p.query ~= "" and ("  /" .. p.query) or "")
    )
    local branch = require("lvim-commander.git").bar(p)
    local where = p.remote and ("⇄ " .. p.remote .. ":" .. p.dir)
        or (p.arc and ("▣ " .. p.arc.name .. p.dir:sub(#p.arc.root + 1)) or parent_label(p.dir))
    -- the path gives way, as in lvc: what is left of the width after the name, the branch and the info; cut at its end with `…`
    local width = api.nvim_win_get_width(pan.win)
    local branch_s = branch and ("  " .. branch) or ""
    local used = 1 + 2 + vim.fn.strdisplaywidth(tail) + 2 + vim.fn.strdisplaywidth(branch_s) + 2 + vim.fn.strdisplaywidth(right) + 1
    local room = math.max(0, width - used)
    if vim.fn.strdisplaywidth(where) > room then
        where = room > 1 and (vim.fn.strcharpart(where, 0, room - 1) .. "…") or ""
    end
    if s.active == idx and not previewing then
        -- the active panel, as in lvc: the whole bar is on the tone of the name's chip (the icon, the name, the path, the branch and the
        -- info at the right end stand on one background)
        vim.wo[pan.win].winbar = ("%%#LvimUiPeekFile# %s%s  %s%%=%s%s "):format(
            icons.bar(tail, true, "LvimUiPeekFile"),
            esc(tail),
            esc(where),
            git_bar_text(p, "LvimUiPeekFile"),
            esc(right)
        )
        return
    end
    -- the other panel, as in lvc: the name on its chip, everything else (the path, the branch, the info, the rest of the width) on the bar's
    -- own one tone
    vim.wo[pan.win].winbar = ("%%#LvimUiPeekFile# %s%s %%#LvimUiPeekFileBar# %s%%=%s%s "):format(
        icons.bar(tail, true, "LvimUiPeekFile"),
        esc(tail),
        esc(where),
        git_bar_text(p, "LvimUiPeekFileBar"),
        esc(right)
    )
end

-- ── the tabs ────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

local header_spec -- defined with the surface below

function M.retitle()
    local s = S()
    if s and s.st and s.st.set_header then
        pcall(s.st.set_header, header_spec())
    end
end

-- ── remembering the tabs ───────────────────────────────────────────────────────────────────────────────────────────────────────────

--- The name the tabs are kept under: the current lvim-space project, else one shared set.
---@return string, string?
local function project_key()
    local ok, st = pcall(require, "lvim-space.api.state")
    local okd, data = pcall(require, "lvim-space.api.data")
    if ok and okd and st.project_id then
        local p = data.find_project_by_id(st.project_id)
        if p and p.path then
            return "project-" .. tostring(st.project_id), p.path
        end
    end
    return "no-project", nil
end

---@param key string
---@return string
local function store_path(key)
    return vim.fn.stdpath("state") .. "/lvim-commander/" .. key .. ".json"
end

function M.save_tabs()
    local s = S()
    if not (s and s.key) then
        return
    end
    s.tabs[s.tab] = { panels = s.panels, active = s.active, name = s.tabs[s.tab] and s.tabs[s.tab].name, quick = s.quick, split = s.split }
    local out = { tab = s.tab, tabs = {}, cols = core.config.cols, above = s.above or nil }
    for _, t in ipairs(s.tabs) do
        local l, r = t.panels[1], t.panels[2]
        out.tabs[#out.tabs + 1] = {
            left = l.dir, right = r.dir, active = t.active, name = t.name, quick = t.quick, split = t.split,
            hidden = { l.hidden, r.hidden }, sort = { l.sort, r.sort },
        }
    end
    local path = store_path(s.key)
    vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
    pcall(vim.fn.writefile, { vim.json.encode(out) }, path)
end

---@param key string
---@return table?
local function read_tabs(key)
    local ok, lines = pcall(vim.fn.readfile, store_path(key))
    if not ok then
        return nil
    end
    local okj, j = pcall(vim.json.decode, table.concat(lines, "\n"))
    return okj and type(j) == "table" and type(j.tabs) == "table" and #j.tabs > 0 and j or nil
end

---@param i integer
--- Is the preview shown above the panels: `<C-w>` put it there (`above`, remembered) and the quick view is on (`vv` hides it there too).
---@return boolean
function M.above_shown()
    local s = S()
    return (s and s.above and s.quick) and true or false
end

function M.switch_tab(i)
    local s = S()
    if not s or i < 1 or i > #s.tabs or i == s.tab then
        return
    end
    local was = M.above_shown()
    s.tabs[s.tab] = { panels = s.panels, active = s.active, name = s.tabs[s.tab].name, quick = s.quick, split = s.split }
    s.tab = i
    s.panels, s.active, s.quick = s.tabs[i].panels, s.tabs[i].active or 1, s.tabs[i].quick == true
    s.split = s.tabs[i].split -- each tab keeps where its divider was left
    if s.st and s.st.set_split then
        s.st.set_split(s.split or 0.5)
    end
    s.visual, s.qv_off = nil, 0
    for idx = 1, 2 do
        core.load(idx, (core.current(idx) or {}).name)
    end
    M.retitle()
    M.save_tabs()
    -- a tab with the quick view off has no preview above: the layout changes with the tab
    if was ~= M.above_shown() then
        return M.rebuild()
    end
    if s.st and s.st.focus_block then
        s.st.focus_block(s.active == 2 and "right" or "left")
    end
end

function M.new_tab()
    local s = S()
    s.tabs[s.tab] = { panels = s.panels, active = s.active, name = s.tabs[s.tab].name, quick = s.quick, split = s.split }
    local function copy(p)
        local n = core.new_panel(p.dir)
        n.hidden, n.sort, n.reverse = p.hidden, p.sort, p.reverse
        return n
    end
    s.tabs[#s.tabs + 1] = { panels = { copy(s.panels[1]), copy(s.panels[2]) }, active = s.active, split = s.split }
    M.switch_tab(#s.tabs)
end

function M.close_tab()
    local s = S()
    if #s.tabs <= 1 then
        return
    end
    table.remove(s.tabs, s.tab)
    local i = math.min(s.tab, #s.tabs)
    s.tab = i
    s.panels, s.active = s.tabs[i].panels, s.tabs[i].active or 1
    s.split = s.tabs[i].split
    if s.st and s.st.set_split then
        s.st.set_split(s.split or 0.5)
    end
    for idx = 1, 2 do
        core.load(idx, (core.current(idx) or {}).name)
    end
    M.retitle()
    M.save_tabs()
end

---@param name string?  nil / "" = the directory's name again
function M.rename_tab(name)
    local s = S()
    s.tabs[s.tab] = s.tabs[s.tab] or {}
    s.tabs[s.tab].name = (name and name ~= "") and name or nil
    M.retitle()
    M.save_tabs()
end

---@param d integer  -1 | 1 (past the end it wraps round)
function M.move_tab(d)
    local s = S()
    if #s.tabs < 2 then
        return
    end
    s.tabs[s.tab] = { panels = s.panels, active = s.active, name = s.tabs[s.tab].name, quick = s.quick, split = s.split }
    local j = (s.tab - 1 + d) % #s.tabs + 1
    s.tabs[s.tab], s.tabs[j] = s.tabs[j], s.tabs[s.tab]
    s.tab = j
    M.retitle()
    M.save_tabs()
end

-- ── the preview above ──

--- The rows the preview above may take: what the user made it (lvim-ui), else half of the screen.
---@param frame table?
---@return integer
local function above_height(frame)
    return (frame and frame.peek_cap) or math.floor(vim.o.lines * 0.5)
end

--- The provider of the preview above the active panel: the quick view of the entry under the cursor, drawn into
--- the window lvim-ui floats over the list (as the picker's preview).
---@return table
local function above_provider()
    return {
        cursorline = false,
        hide_cursor = true,
        size = function()
            return math.max(30, math.floor(vim.o.columns * 0.8)), above_height()
        end,
        ---@param ctx table  { win, buf, frame? }
        update = function(ctx)
            local s = S()
            if not (s and ctx.win and api.nvim_win_is_valid(ctx.win)) then
                return
            end
            local width = api.nvim_win_get_width(ctx.win)
            local ok, lines, hls = xpcall(render_quick, debug.traceback, width, above_height(ctx.frame))
            if not ok then
                vim.schedule(function()
                    vim.notify("lvim-commander: " .. tostring(lines), vim.log.levels.ERROR)
                end)
                return
            end
            local pan = { win = ctx.win, buf = ctx.buf }
            require("lvim-ui.surface").paint(pan, lines, hls)
            -- the window of the quick view: the player (`vp`) plays over it
            s.qv_win = ctx.win
            sync_picture(pan)
            set_winbar(s.active, pan, true)
            vim.wo[ctx.win].wrap = not s.qv_pseudo and not s.placement and core.config.preview_wrap ~= false
            vim.wo[ctx.win].showbreak = ""
            require("lvim-ui.preview").set_syntax(ctx.buf, s.qv_ft)
        end,
    }
end

-- ── the surface ──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────

--- The provider of panel `idx`.
---@param idx integer
---@return table
local function provider(idx)
    return {
        cursorline = false,
        hide_cursor = true,
        size = function()
            return math.max(30, math.floor(vim.o.columns * (S() and S().zoom and 0.8 or 0.4))), math.max(10, math.floor(vim.o.lines * 0.6))
        end,
        render = function(width, height)
            local s = S()
            local previewing = s and s.quick and idx ~= s.active and not s.zoom and not s.above
            local ok, a, b = xpcall(function()
                if previewing then
                    return render_quick(width, height)
                end
                return render_panel(idx, width, height)
            end, debug.traceback)
            if not ok then
                vim.schedule(function()
                    vim.notify("lvim-commander: " .. tostring(a), vim.log.levels.ERROR)
                end)
                return {}, {}
            end
            return a, b
        end,
        -- the scrollbar of the panel (lvim-ui): the rows of the panel (or of the folder / text shown in its place) over what shows
        scroll = function(pan)
            local s = S()
            if not (s and pan.win and api.nvim_win_is_valid(pan.win)) then
                return nil
            end
            local h = api.nvim_win_get_height(pan.win)
            local previewing = s.quick and idx ~= s.active and not s.zoom and not s.above
            if previewing then
                if s.qv_pseudo then
                    return { off = s.qv_off or 0, total = #core.rows(s.qv_pseudo), rows = math.max(1, h - 3), top = 2, bottom = 1 }
                end
                return s.qv_scroll
            end
            local p = s.panels[idx]
            if not p then
                return nil
            end
            return { off = (p.top or 1) - 1, total = #core.rows(p), rows = math.max(1, h - 3), top = 2, bottom = 1 }
        end,
        on_click = function(_, _, line)
            require("lvim-commander.commands").select_row(idx, line)
        end,
        on_focus = function()
            if S() then
                -- back from a group's bar: the main one returns
                if S().group_bar and S().st then
                    S().group_bar = nil
                    pcall(S().st.set_footer, { bars = { { items = M.footer_items() } } })
                end
                S().active = idx
                M.retitle()
                core.refresh()
            end
        end,
        keys = function(map, pan)
            pan.after_paint = function()
                local s = S()
                local p = s and s.panels[idx]
                if not (p and pan.win and api.nvim_win_is_valid(pan.win)) then
                    return
                end
                pcall(api.nvim_win_set_cursor, pan.win, { math.max(1, math.min(api.nvim_buf_line_count(pan.buf), p.sel - (p.top or 1) + 2)), 0 })
                local previewing = s.quick and idx ~= s.active and not s.zoom and not s.above
                if previewing then
                    s.qv_win = pan.win
                    sync_picture(pan)
                elseif s.placement and s.placement.buf == pan.buf then
                    sync_picture(pan)
                end
                set_winbar(idx, pan, previewing)
                -- the quick view of a text file continues a long line on the next rows (not a directory: its rows are columns)
                pcall(function()
                    vim.wo[pan.win].wrap = previewing and not s.qv_pseudo and not s.placement and core.config.preview_wrap ~= false
                    vim.wo[pan.win].showbreak = ""
                end)
                -- the quick view of a text file is highlighted by its filetype (without attaching a language server)
                local ui_preview = require("lvim-ui.preview")
                pcall(ui_preview.set_syntax, pan.buf, previewing and s.qv_ft or nil)
            end
            require("lvim-commander.commands").bind(map, idx)
        end,
    }
end

--- The footer: the groups of the keys, as lvc's bar shows them (`t` tabs, `m` marks …).
---@return table[]
local function footer_items()
    local groups = {
        { "t", "tabs" }, { "m", "marks" }, { "a", "actions" }, { "y", "yank" }, { "p", "paste" }, { "f", "find" },
        { "g", "go" }, { "o", "operations" }, { "b", "bookmarks" }, { "v", "view" }, { "x", "git" }, { "r", "remote" },
    }
    local items = {}
    for _, g in ipairs(groups) do
        -- a click starts the group, as its first letter does
        items[#items + 1] = {
            key = g[1],
            name = g[2],
            run = function()
                vim.schedule(function()
                    if S() then
                        require("lvim-commander.commands").read_chord(S().active, g[1])
                    end
                end)
            end,
        }
    end
    return items
end

M.footer_items = footer_items

--- The header bar: `FILES` and the tabs (the active one lit; a click goes to it), the running operations on the right.
---@return table
header_spec = function()
    local s = S()
    -- the blue of the search bar: FILES lit, the tabs on the bar's tint, the active tab as lit as FILES
    local items = { { type = "separator", text = "FILES", style = { padding = { 1, 1 }, hl = "LvimCommanderChip" } } }
    -- the tab under the cursor is lit like FILES (lvc); no padding in the box, so the bar does not bracket it (`[1 name]`) — the spaces are in the caption
    local box = { padding = { 0, 0 }, normal = "LvimCommanderTabOff", active = "LvimCommanderTabOn", hover = "LvimCommanderChip", hover_active = "LvimCommanderChip" }
    for i, t in ipairs(s.tabs) do
        local pn = (i == s.tab) and s.panels or t.panels
        local name = t.name or vim.fn.fnamemodify(pn[(i == s.tab and s.active or t.active) or 1].dir, ":t")
        items[#items + 1] = { type = "separator", text = "", style = { padding = { 0, 0 }, hl = "LvimCommanderBar" } }
        items[#items + 1] = {
            type = "button",
            text = " " .. i .. " " .. (name ~= "" and name or "/") .. " ",
            active = i == s.tab,
            style = { text = box, icon = box },
            run = function()
                M.switch_tab(i)
            end,
        }
    end
    local job = require("lvim-commander.ops").status()
    if job then
        items[#items + 1] = { type = "separator", text = "⟳ " .. job, style = { padding = { 2, 1 }, hl = "DiagnosticWarn" } }
    end
    return { bars = { { items = items, align = "left" } } }
end

--- Build the surface from the state (`zoom`: only the active panel).
---@param layout? string
function M.build(layout)
    local s = S()
    -- the surface focuses its first panel as it opens, which would make it the active one
    local want = s.active
    local surface = require("lvim-ui.surface")
    local pbord = surface.CONTENT_BORDER
    local blocks
    -- one panel: the zoom, and the preview above the active panel (`above == true`); `above == "both"` keeps the
    -- two panels under the preview
    local above = M.above_shown()
    local single = s.zoom or (above and s.above == true)
    if single then
        blocks = { { id = s.active == 2 and "right" or "left", provider = provider(s.active), border = pbord } }
        if above then
            blocks[2] = { id = "preview", provider = above_provider(), border = pbord }
        end
    else
        blocks = {
            { id = "left", provider = provider(1), border = pbord, size = { width = { fixed = math.min(0.85, math.max(0.15, s.split or 0.5)) } } },
            { id = "right", provider = provider(2), border = pbord },
        }
        if above then
            blocks[3] = { id = "preview", provider = above_provider(), border = pbord }
        end
    end
    s.layout = layout or s.layout
    core.trail_start()
    s.st = surface.open({
        mode = "float",
        position = s.layout == "area" and "cmdline" or (s.layout == "bottom" and "bottom") or nil,
        header = header_spec(),
        header_air = false,
        border = surface.FRAME_BORDER,
        scrollbar = core.config.scrollbar,
        -- the line between the panels: dragged with the mouse, moved with <S-Left> / <S-Right> (as in lvc), kept per tab
        preview_side = above and "dynamic" or nil,
        split_key = "lvim-commander",
        -- where the preview is belongs to the commander (`preview_pos`), not to the chassis' rotation / hiding
        keys = { preview_next = false, preview_prev = false, toggle_preview = false },
        divider = (not single) and {
            first = "left",
            second = "right",
            weight = s.split,
            on_change = function(w)
                local cur = S()
                if cur then
                    cur.split = w
                    M.save_tabs()
                end
            end,
        } or nil,
        -- the surface would close on q / <Esc> by itself; the commander binds `q` (close) and `<Esc>` (back out, never close) as commands
        close_keys = {},
        content = { blocks = blocks },
        footer = { bars = { { items = footer_items() } } },
        on_close = function()
            if S() and S().st == s.st then
                -- who closed it: kept for the one case that is not the person's own (a menu over it, a plugin) — see `:LvimCommanderWhy`
                core.closed_by = {
                    time = os.date("%H:%M:%S"),
                    trace = debug.traceback("the surface closed", 2),
                    win = vim.api.nvim_get_current_win(),
                    buf = vim.api.nvim_buf_get_name(0),
                    ft = vim.bo.filetype,
                    mode = vim.fn.mode(1),
                    tab = vim.api.nvim_get_current_tabpage(),
                    cmd = vim.fn.histget(":", -1),
                    wins = vim.tbl_map(function(w) return ("%d:%s"):format(w, vim.bo[vim.api.nvim_win_get_buf(w)].filetype) end, vim.api.nvim_tabpage_list_wins(0)),
                    log = core.trail_dump(),
                }
                core.trail_stop()
                M.save_tabs()
                core.S = nil
            end
        end,
    })
    for i = 1, 2 do
        core.load(i, (core.current(i) or {}).name)
    end
    if s.st and s.st.focus_block then
        s.st.focus_block(want == 2 and "right" or "left")
    end
end

--- Rebuild the window (zoom, layout): the state stays.
function M.rebuild()
    local s = S()
    local st = s.st
    s.st = nil
    if s.placement then
        pcall(function()
            s.placement.pl:close()
        end)
        s.placement = nil
    end
    if st and st.close then
        pcall(st.close)
    end
    core.S = s
    M.build()
end

--- Open the commander.
---@param opts? { left?: string, right?: string, layout?: string }
function M.open(opts)
    opts = opts or {}
    if S() then
        M.close()
    end
    -- what the settings panels kept (columns, their order, …) is read even when `setup()` was never called
    if not core.settings_applied then
        require("lvim-commander.settings").apply()
    end
    local cwd = vim.uv.cwd() or "/"
    local key, root = project_key()
    -- `left` asks for a fresh pair of panels; `dir` keeps what was saved and adds to it
    local saved = (not opts.left) and read_tabs(key) or nil
    local s = {
        panels = nil, active = 1, quick = false, qv_off = 0, zoom = false, above = false,
        opener = api.nvim_get_current_win(), tabs = {}, tab = 1, key = key, jobs = {}, undo = {}, redo = {},
    }
    core.S = s
    if saved then
        if type(saved.cols) == "table" and #saved.cols > 0 then
            core.config.cols = saved.cols
        end
        for _, t in ipairs(saved.tabs) do
            local l, r = core.new_panel(t.left), core.new_panel(t.right)
            l.hidden, r.hidden = (t.hidden or {})[1] == true, (t.hidden or {})[2] == true
            l.sort, r.sort = (t.sort or {})[1] or core.config.sort, (t.sort or {})[2] or core.config.sort
            s.tabs[#s.tabs + 1] = { panels = { l, r }, active = t.active or 1, name = t.name, quick = t.quick, split = tonumber(t.split) }
        end
        s.tab = math.max(1, math.min(#s.tabs, saved.tab or 1))
        s.above = saved.above == "both" and "both" or saved.above == true
    else
        local start = opts.left or opts.dir or root or cwd
        s.tabs[1] = { panels = { core.new_panel(start), core.new_panel(opts.right or start) }, active = 1 }
    end
    if opts.dir then
        local hijack = require("lvim-commander.hijack")
        local tab, side = hijack.place(s.tabs, core.new_panel(opts.dir).dir, core.new_panel)
        s.tab, s.tabs[tab].active = tab, side
    end
    s.panels, s.active, s.quick = s.tabs[s.tab].panels, s.tabs[s.tab].active or 1, s.tabs[s.tab].quick == true
    s.split = s.tabs[s.tab].split
    require("lvim-commander.highlights").setup()
    require("lvim-commander.ops").setup()
    core.hooks.refresh = function()
        local cur = S()
        if not (cur and cur.st) then
            return
        end
        for _, pan in ipairs(cur.st.panels or {}) do
            if pan.refresh then
                pcall(pan.refresh)
            end
        end
        -- the preview above is not one of the docked panels
        local pv = M.above_shown() and cur.st.preview_panel
        if pv and pv.refresh then
            pcall(pv.refresh)
        end
    end
    core.hooks.retitle = M.retitle
    M.build(opts.layout)
end

--- Put the scrollbars on or off as `core.config.scrollbar` says, on the open commander (the settings panel's switch).
function M.apply_scrollbar()
    local s = S()
    if not (s and s.st) then
        return
    end
    local sb = require("lvim-ui.scrollbar")
    for _, pan in ipairs(s.st.panels or {}) do
        local on = sb.enabled(core.config.scrollbar, pan.id == "preview" and "preview" or "list")
        if on then
            sb.attach(pan, true)
            sb.update(pan)
        else
            sb.detach(pan)
        end
    end
end

--- Close the commander.
function M.close()
    local s = S()
    if not s then
        return
    end
    M.save_tabs()
    core.unwatch()
    if core.config.cd_on_quit then
        local p = s.panels[s.active]
        if p and not p.remote and not p.trash and vim.fn.isdirectory(p.dir) == 1 then
            pcall(vim.cmd, "cd " .. vim.fn.fnameescape(p.dir))
        end
    end
    if s.placement then
        pcall(function()
            s.placement.pl:close()
        end)
    end
    local st = s.st
    core.S = nil
    if st and st.close then
        pcall(st.close)
    end
end

--- Open `path` in the window the commander was opened from and stay in the commander.
---@param path string
function M.open_file_keep(path)
    local opener = S() and S().opener
    if not (opener and api.nvim_win_is_valid(opener)) then
        vim.notify("lvim-commander: the window the commander was opened from is gone", vim.log.levels.WARN)
        return
    end
    local ok, err = pcall(api.nvim_win_call, opener, function()
        vim.cmd("edit " .. vim.fn.fnameescape(path))
    end)
    if not ok then
        vim.notify("lvim-commander: " .. tostring(err), vim.log.levels.WARN)
    end
end

--- The place a file is opened from: close the commander, go back to the window it came from.
---@param path string
---@param how? string
function M.open_file(path, how)
    local opener = S() and S().opener
    M.close()
    if opener and api.nvim_win_is_valid(opener) then
        pcall(api.nvim_set_current_win, opener)
    end
    vim.cmd((how or core.config.open) .. " " .. vim.fn.fnameescape(path))
end

return M
