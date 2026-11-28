--- The preview of the selected entry (the quick view): a directory's entries, a text file's head, and for everything else what the
--- preview plugins answer (facts, a table, an archive's tree). Asked off the main thread and remembered per path.
---@module "lvim-commander.preview"

local M = {}

local cache = {} ---@type table<string, string[]>
local pictures = {} ---@type table<string, { picture: table, facts: string[], desc: table }>
local PIC_ROWS = 14
local asked = {} ---@type table<string, boolean>

local HEAD = 200

--- A file's first lines when it is text (no NUL in its head), else nil.
---@param path string
---@return string[]?
local function text_head(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local chunk = f:read(8192) or ""
    f:close()
    if chunk:find("\0", 1, true) then
        return nil
    end
    local out = {}
    for line in io.lines(path) do
        out[#out + 1] = (line:gsub("\r$", ""):gsub("\t", "    "))
        if #out >= HEAD then
            break
        end
    end
    return out
end

local dirs = {} ---@type table<string, table[]>
local dirs_asked = {} ---@type table<string, boolean>

--- A directory's entries for the quick view (listed once by the helper and remembered; `nil` until they arrive, then the panel redraws).
---@param path string
---@param hidden boolean
---@param sort string
---@return table[]?
function M.dir_entries(path, hidden, sort)
    local key = path .. "|" .. tostring(hidden) .. "|" .. sort
    if dirs[key] then
        return dirs[key]
    end
    if not dirs_asked[key] then
        dirs_asked[key] = true
        require("lvim-commander.host").request("list", { dir = path, hidden = hidden, sort = sort }, function(list)
            dirs[key] = list or {}
            require("lvim-commander.core").refresh()
        end)
    end
    return nil
end

--- Forget the remembered directories (after an operation).
function M.forget()
    dirs, dirs_asked = {}, {}
end

--- Lines (and highlights) the preview panel shows for entry `e` of panel `p`, and the filetype of a text file.
--- The picture the preview plugins made for the entry (with the facts shown beside it), when it has one.
---@param e table?
---@param p table
---@return { picture: table, facts: string[], desc: table }?
function M.picture(e, p)
    if not e or e.dir or p.remote or p.trash then
        return nil
    end
    local path = (p.dir == "/" and "" or p.dir) .. "/" .. e.name
    return pictures[path]
end

---@param e table?
---@param p table
---@return string[], table[], string?
function M.lines(e, p)
    if not e then
        return { " (nothing selected)" }, {}
    end
    if p.remote then
        return { " " .. e.name, " (on " .. p.remote .. ")" }, {}
    end
    if p.trash and not e.trash_item then
        return { " " .. e.name, " (in the trash)" }, {}
    end
    -- an item of the trash is a file or folder of the trash directory: read where it is
    local path = e.trash_item and require("lvim-commander.core").path_of(p, e)
        or e.up and vim.fn.fnamemodify(p.dir, ":h")
        or ((p.dir == "/" and "" or p.dir) .. "/" .. e.name)
    if e.dir then
        -- the entries as the panel shows them: folders first, each with its icon
        local dirs, files = {}, {}
        for _, n in ipairs(vim.fn.readdir(path)) do
            if vim.fn.isdirectory(path .. "/" .. n) == 1 then
                dirs[#dirs + 1] = n
            else
                files[#files + 1] = n
            end
        end
        local out, hls = {}, {}
        local icons = require("lvim-commander.icons")
        for _, group in ipairs({ { dirs, true }, { files, false } }) do
            for _, n in ipairs(group[1]) do
                if #out >= HEAD then
                    break
                end
                local glyph, ghl = icons.of(n, group[2])
                local gtxt = glyph and glyph ~= "" and (glyph .. " ") or ""
                out[#out + 1] = " " .. gtxt .. n .. (group[2] and "/" or "")
                if gtxt ~= "" and ghl and ghl ~= "" then
                    hls[#hls + 1] = { #out - 1, 1, 1 + #glyph, ghl, 210 }
                end
                if group[2] then
                    hls[#hls + 1] = { #out - 1, 1 + #gtxt, 1 + #gtxt + #n, "Directory", 205 }
                end
            end
        end
        return #out > 0 and out or { " (empty)" }, hls
    end
    local head = text_head(path)
    if head then
        return head, {}, vim.filetype.match({ filename = path })
    end
    if cache[path] then
        return cache[path], {}
    end
    if not asked[path] then
        asked[path] = true
        local ok, media = pcall(require, "lvim-picker.media")
        if ok then
            media.plugin(path, function(ins)
                local lines = { " " .. e.name }
                if ins then
                    local d = media.from_plugin(ins)
                    lines = d.lines
                    if d.picture then
                        -- the facts, then blank rows the picture is drawn over
                        pictures[path] = { picture = d.picture, facts = vim.list_slice(lines, 1), desc = d }
                        lines = vim.list_extend(vim.list_slice(lines, 1), vim.fn["repeat"]({ "" }, PIC_ROWS))
                    end
                end
                cache[path] = #lines > 0 and lines or { " " .. e.name }
                require("lvim-commander.core").refresh()
            end)
        else
            cache[path] = { " " .. e.name, " (binary)" }
        end
    end
    return { " …" }, {}
end

return M
