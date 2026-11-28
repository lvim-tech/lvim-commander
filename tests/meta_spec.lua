-- lvim-commander.meta: the colours come from the helper and the git plugin (the tables lvc draws with), and nothing here writes one down.
-- The helper and the plugin host are stand-ins (shell scripts that answer JSON lines), so the test needs no build.

local function stand_in(name, body)
    local d = vim.fn.tempname()
    vim.fn.mkdir(d, "p")
    vim.fn.writefile(vim.split("#!/bin/sh\n" .. body, "\n"), d .. "/" .. name)
    vim.fn.setfperm(d .. "/" .. name, "rwxr-xr-x")
    return d
end

local helper = stand_in("lvim-commander-host", [==[
while IFS= read -r line; do
  id=$(printf '%s' "$line" | sed 's/.*"id":\([0-9]*\).*/\1/')
  case "$line" in *'"method":"quit"'*) exit 0 ;; esac
  printf '{"id":%s,"result":{"kinds":[{"name":"dir","text":"DIR","colour":"blue"},{"name":"file","text":"FILE","colour":"yellow"}],"owner":{"root":"red","other":"orange"},"group":"teal","dir_size":"blue","dim":"comment","perms":{"chars":{"r":"yellow","x":"green"},"type":{"d":"blue"},"type_other":"orange"},"size":{"units":{"K":"green"},"bytes":"comment"},"age":{"steps":[[86400,"green"]],"older":"comment"},"columns":[{"key":"kind","alias":"type","info":"type info","colour":"blue"},{"key":"mode","alias":"perms","info":"perms info","colour":"yellow"},{"key":"size","alias":"size","info":"size info","colour":"cyan"}]}}\n' "$id"
done
]==])
local plugin_host = stand_in("lvim-plugin", [==[
while IFS= read -r line; do
  id=$(printf '%s' "$line" | sed 's/.*"id":\([0-9]*\).*/\1/')
  case "$line" in *'"method":"quit"'*) exit 0 ;; esac
  printf '{"id":%s,"result":[{"op":"meta","x":{"chars":{"U":"red"},"default":"green"},"y":{"chars":{"R":"cyan"},"default":"yellow"},"bar":{"branch":"magenta","state":"red bold","ahead":"green","behind":"red","counts":[["staged","+","green"]]}}]}\n' "$id"
done
]==])

local old = vim.env.PATH
vim.env.PATH = helper .. ":" .. plugin_host .. ":" .. old
package.loaded["lvim-commander.host"] = nil
package.loaded["lvim-commander.plugins"] = nil
package.loaded["lvim-commander.meta"] = nil
package.loaded["lvim-commander.columns"] = nil
package.loaded["lvim-commander.git"] = nil

describe("lvim-commander.meta: the tables of the helper and the git plugin")

it("asks once and keeps what it was told", function()
    local meta = require("lvim-commander.meta")
    truthy(meta.get() == nil, "nothing before the answer")
    local done
    meta.ensure(function()
        done = true
    end)
    vim.wait(3000, function()
        return done
    end, 10)
    truthy(done, "answered")
    eq("blue", meta.get().kinds[1].colour)
    eq("teal", meta.get().group)
    eq("red", meta.git().x.chars.U)
    -- asked again: at once, no second ask
    local again
    meta.ensure(function()
        again = true
    end)
    truthy(again, "kept")
end)

it("gives the columns by the names this plugin has always used, and the colours of git from the plugin", function()
    local columns = require("lvim-commander.columns")
    eq({ "type", "perms", "size" }, columns.all())
    local git = require("lvim-commander.git")
    eq("LvimCommanderRed", git.x_hl("U"))
    eq("LvimCommanderGreen", git.x_hl("M"), "the default")
    eq("LvimCommanderCyan", git.y_hl("R"))
    eq("LvimCommanderYellow", git.y_hl("Z"), "the default")
    local segs = git.bar_segments({ git = { branch = "main", state = "rebase", ahead = 1, behind = 0, counts = { staged = 2 } } })
    eq("magenta", segs[1][2])
    eq("red", segs[2][2], "`red bold` is `red`")
    eq("green", segs[3][2])
    eq(" +2", segs[4][1])
    vim.env.PATH = old
    package.loaded["lvim-commander.meta"] = nil
    package.loaded["lvim-commander.host"] = nil
    package.loaded["lvim-commander.plugins"] = nil
end)
