# lvim-commander

A two-panel file commander for Neovim, on the same core as the terminal program `lvim-fuzzy-commander` (lvc), as `lvim-fuzzy-picker` is the
fuzzy finder for Neovim beside lfz. The helper `lvim-commander-host` (built from `lvim-fuzzy-commander-core`) lists directories, runs the file
operations with their undo, the trash and the archives; the shared plugins (`lvim-plugin host`) give git, remotes, devices and the previews;
this plugin only draws, with `lvim-ui`, and shows pictures with `lvim-image`.

- Two panels in a float (or the `area` / `bottom` docks), each with its directory, cursor, marks, filter and history; the quick view shows the
  entry under the cursor in place of the other panel: text, a directory, and what the preview plugins answer for the rest — facts, a table,
  an archive's tree, and **the picture itself** (kitty, through `lvim-image`). A folder or a file on another machine is shown too (the folder is
  listed by the remote plugin, the file is downloaded once, up to its `preview` size, and read as a local one), and so is a folder in the trash.
- The look of the picker: its tinted rows, its mark glyph, its icons and their colours, the yellow bars with the path and the branch, the row
  with the mode, owner, size and date of the entry under the cursor.
- Columns beside the names: git, size, date, permissions, owner, group — each coloured as in lvc (size by magnitude, date by age).
- Operations: copy, move (to the other panel; the target may end in a rename mask `*.md`, `old_**`), rename (several marked: in a buffer, `:w`
  applies), new (a name ending in `/` makes a directory), trash, delete for good, **undo / redo**, links, permissions (octal or symbolic),
  owner, archives. Long ones run in the background with their progress in the title; a target that exists asks; `Esc` cancels.
- The trash (the freedesktop one): `gt`, restore `ar`, delete `aP`, empty `aE`.
- The buffer (yank / cut / paste, kept in a file), paths to the clipboard.
- Tabs (`tN`, `tn`, `tp`, `td`, `te`, `t1`…`t9`, `t<`, `t>`), **remembered per lvim-space project** (one shared set outside a project): the first
  time a project opens at its root, then where it was left.
- git through the git plugin: the marks column, the branch / ahead / behind / counts in the bar, and the `x` group (stage, commit, diff, log,
  branches, stash, fetch, pull, push …).
- Remote files through the remote plugin (`rl`): browse, download on Enter, copy / move both ways, make, rename, delete; devices (`gd`,
  `gC`); archives are walked into (unpacked once into the cache, `h` at the top comes out).
- Bookmarks (`ba`, `bl`, `bd`, `br`), history (`g[`, `g]`), find (`ff`, `fg` with `lvim-picker`, the panel goes to the result), the menu of
  every command (`oo`), help (`?`), user actions and key overrides, settings (`oS`), synchronized browsing (`vb`), zoom (`vz`), visual (`V`).

## Install

Needs Neovim 0.13 and the Lua plugins `lvim-ui`, `lvim-utils` and `lvim-picker` (repository `lvim-tech/lvim-fuzzy-picker`, which itself
needs `lvim-tech/lvim-fuzzy-nvim`). lvim-pack installs them by itself (from `lua/lvim-commander/pack.lua`); with any other manager list them.
No other program or checkout has to be installed first — **not the terminal programs (lvc, lfz),
not the other lvim checkouts**: the helpers the commander runs through (`lvim-commander-host`, the plugin host `lvim-plugin` and its plugins git,
remote, devices, preview, open, and `lvim-player` for sound and video in the preview) are fetched from GitHub and built by `scripts/install.sh` (git and cargo are needed: https://rustup.rs).

- With lvim-pack: `build = "sh scripts/install.sh"` in the plugin's spec — it runs after the install and again whenever the plugin changes.
- By hand: `:LvimCommanderInstall` (in the background), or `sh scripts/install.sh`.
- Not done by either: the first `:LvimCommander` builds them by itself (a few minutes once, with a message), then opens.

The programs go to `~/.local/bin` (`PREFIX=…` changes it), the plugins' `plugin.toml` to `~/.config/lvim-plugins/`; the plugin finds them there
even when that folder is not on Neovim's PATH. `:checkhealth lvim-commander` says what is there.

Required: `lvim-ui`, `lvim-utils`, `lvim-picker` (lvim-fuzzy-picker: the preview client, `ff` / `fg`, the lists, the mark glyph and icon provider).
Optional: `lvim-image` (pictures), `lvim-space` (tabs per project).

```lua
require("lvim-commander").setup({            -- optional: the defaults work
    hidden = false, sort = "name", open = "edit", cols = { "git", "type", "size", "date" },
    hijack_dirs = false,                      -- true | "float" | "area" | "bottom": `nvim dir` / `:edit dir` open here
    scrollbar = true,                         -- a thumb right of each panel when there is more than shows (false, or { list = bool, preview = bool })
    bookmarks = { dotfiles = "~/.config" },
    keys = { copy = { "oc", "<F5>" } },       -- any command's keys, by its id (`?` lists them)
    actions = {                               -- your own commands
        { title = "git log of the file", key = "gL", command = "git log --oneline -- {}", mode = "wait" },
    },
})
```

`:LvimCommander [toggle] [float|area|bottom] [left] [right]`. With `hijack_dirs` a directory opened in Neovim is shown by the commander instead of netrw or the built-in listing: the
saved tabs are kept, and the directory gets the tab that already shows it, else a new one. The plugin has to be set up at
startup for this (not lazy on its commands). Placeholders of an action: `{}` the entry, `{+}` the marked, `{name}`, `{dir}`, `{other}`;
`$LVC_FILE`, `$LVC_DIR`, `$LVC_OTHER_DIR`. Modes: `wait` / `tty` (in a terminal), `silent`, `control` (every line it prints is an instruction:
`cd`, `other-cd`, `select`, `mark`, `reload`, `message`, `error`). An action may also be a function: `run = function(ctx) … end`.

## Keys

The first letter of a group (`o` operations, `a` actions, `t` tabs, `m` marks, `y` yank, `p` paste, `g` go, `v` view, `b` bookmarks, `f` find, `x`
git, `r` remote) then the command's letter: `tn` is the next tab; after the first letter the bar at the bottom shows that group's keys, `Esc`
leaves, `<C-j>` goes down onto that bar (`h`/`l` move along it, `<CR>` chooses, `<C-k>` returns to the panel); the git group `x` has two levels, as in lvc: `x` then a sub-group (`a` files, `c` commit, `d` inspect, `b` branch, `p` sync, `s` stash), then the command (`xaa` stages). The mouse works: a click selects a row (and makes its panel the active one), a double click enters, the wheel moves, the tabs on the
top bar are buttons. `?` lists everything, `oo` is a menu of every command.

### Moving and opening

| Keys | |
|---|---|
| `j` `<Down>` | move down |
| `k` `<Up>` | move up |
| `gg` `<Home>` | top of the panel |
| `G` `<End>` | bottom of the panel |
| `<PageDown>` | page down |
| `<PageUp>` `<C-b>` | page up |
| `<C-d>` | half a page down (the quick view when it is open) |
| `<C-u>` | half a page up (the quick view when it is open) |
| `<CR>` `l` `<Right>` | enter a directory / open a file |
| `<BS>` `h` `-` `<Left>` | up one directory |
| `<Tab>` | the other panel |
| `<C-x>` | open in a split |
| `<C-v>` | open in a vertical split |
| `<C-t>` | open in a tab |
| `O` | open the file and stay in the commander |
| `oe` | edit |
| `<C-q>` | the marked files to the quickfix list |

### Marks and the filter

| Keys | |
|---|---|
| `<Space>` `<Insert>` | mark and move down |
| `ma` | mark all |
| `m*` | invert the marks |
| `m+` | mark by glob |
| `m-` | unmark by glob |
| `V` | visual: mark the rows as you move |
| `/` `<C-f>` | filter the panel (fuzzy): type, Enter keeps it, Esc clears it |
| `q` | close |
| `<Esc>` | clear the filter, the marks, the visual mode / cancel the operation (never closes) |
| `aq` | quit |

### The view

| Keys | |
|---|---|
| `<S-Left>` `<S-Right>` `<C-Left>` `<C-Right>` | move the line between the panels (3 % a step; drag it with the mouse); each tab keeps its own |
| `vv` `<F2>` | the quick view on / off (where `<C-w>` put it, beside or above the panels; remembered) |
| `<C-w>` | turns through three: the two panels → the preview above the active panel (as in the picker) → the preview above both panels; remembered |
| `J` `<C-e>` | scroll the quick view down |
| `K` `<C-y>` | scroll the quick view up |
| `.` `vh` | hidden files |
| `vs` | sort by name / ext / size / time |
| `vS` | reverse the sort |
| `vw` | swap the panels |
| `vr` `or` | reload the panels |
| `vz` | zoom: the active panel has the whole window |
| `vi` | info about the entry |
| `vp` | play the sound or the video ([lvim-player](https://github.com/lvim-tech/lvim-player), over the quick view; `q` / `Esc` close it) |
| `vf` | view the file (a sound or a video: the player, paused) |
| `vc` | the columns beside the names: tick, move |
| `vl` | the long view: permissions, owner and group on / off |
| `vH` | hide / show the keys of a group in the bar |
| `vd` | compare the two directories (name, size, time) |
| `vD` | diff the file under the cursor with the one of the same name in the other panel |
| `vb` | synchronized browsing: the other panel follows |

### Operations

| Keys | |
|---|---|
| `oc` | copy to the other panel |
| `om` | move to the other panel |
| `oN` | rename (several marked: in a buffer) |
| `on` | new file / directory (a name ending in /) |
| `od` `<Del>` | to the trash |
| `oD` | delete for good |
| `ot` | the running operations |
| `au` `u` | undo the last operation |
| `aU` `R` | redo what the last undo took back |
| `ae` | extract the archive into the other panel |
| `aO` | open the file with a program of your choice (Enter opens it once, `d` makes it the default for the extension) |
| `az` | compress the marked |
| `am` | permissions |
| `ao` | owner and group |
| `aL` | symbolic links in the other panel |
| `al` | retarget a symbolic link |
| `ar` | in the trash: restore |
| `aP` | in the trash: delete the items for good |
| `aE` | in the trash: empty it |

### The buffer and the clipboard

| Keys | |
|---|---|
| `yy` | put the marked into the buffer, to copy |
| `yx` | put the marked into the buffer, to move |
| `pp` | paste the buffer here |
| `po` | paste the buffer into the other panel |
| `pc` | paste the buffer as copies |
| `pl` | paste the buffer as symbolic links |
| `ph` | paste the buffer as hard links |
| `pr` | paste the buffer with the target as a field (a rename mask) |
| `pm` | paste what the system clipboard holds |
| `pv` | what the buffer holds |
| `pd` | empty the buffer |
| `yp` | the path to the clipboard |
| `yn` | the name to the clipboard |
| `yd` | the directory to the clipboard |

### Going places

| Keys | |
|---|---|
| `gc` | go to a directory |
| `gt` | the trash |
| `g[` | back in the history |
| `g]` | forward in the history |
| `gi` `os` | the other panel goes where this one is |
| `go` | the directory under the cursor in the other panel |
| `ba` | keep this place as a bookmark |
| `bl` | bookmarks: go to one |
| `bd` | delete a bookmark |
| `br` | rename a bookmark |
| `ff` | find files (lvim-picker) from this directory |
| `fg` | grep (lvim-picker) from this directory |
| `gd` | devices: disks, mounts, phones (mount, go into) |
| `gC` | connect to smb:// sftp:// ftp:// dav:// with gvfs |
| `rl` | remote: connect (the connections list) |
| `rc` | remote: connect (the connections list) |
| `ra` | remote: a new connection (written into the shared file) |
| `re` | remote: change the connections (opens the file) |
| `rd` | remote: delete a connection |
| `rx` | remote: disconnect and come back |
| `gG` | from a remote back to your own folders |

### Tabs

| Keys | |
|---|---|
| `tN` | a new tab |
| `tn` | the next tab |
| `tp` | the previous tab |
| `td` | close the tab |
| `te` `oR` | rename the tab (empty: the directory's name again) |
| `t<` | move the tab left |
| `t>` | move the tab right |
| `t1` … `t9` | go to tab N (`t2` is tab 2) |
| `ti` | the other running lvc: go to its directory, bring it here, copy / move the marked to it |

### git (the git plugin)

| Keys | |
|---|---|
| `xaa` | git: stage |
| `xau` | git: unstage |
| `xad` | git: discard the changes (asks) |
| `xar` | git: remove (asks) |
| `xai` | git: ignore |
| `xaA` | git: stage all |
| `xaU` | git: unstage all |
| `xcc` | git: commit (asks the message) |
| `xca` | git: amend |
| `xdd` | git: diff of the item |
| `xds` | git: staged diff of the item |
| `xdl` | git: log of the item |
| `xdL` | git: log of the repository |
| `xbl` | git: branches (Enter switches) |
| `xbn` | git: new branch |
| `xpf` | git: fetch |
| `xpp` | git: pull (fast-forward only) |
| `xpP` | git: push |
| `xss` | git: stash |
| `xam` | git: move / rename |
| `xsl` | git: stashes (Enter pops) |
| `xtl` | git: tags (Enter shows) |
| `xtn` | git: new tag (a message after a space makes it annotated) |
| `xSl` | git: submodules (Enter goes in) |
| `xSu` | git: update the submodules |
| `xSU` | git: update all the submodules |
| `xm` | git: merge / rebase in progress (continue, abort, resolve) |
| `xR` | git: read again |

### Shell, menu, help

| Keys | |
|---|---|
| `ax` `:` | run a command in this directory |
| `as` `<C-o>` | a shell in this directory |
| `op` | cd Neovim to this directory and close |
| `oi` | the list of notifications |
| `oS` | settings (kept) |
| `oo` | the menu: every operation and user action |
| `?` `g?` | every key |


## Files

State is JSON under `stdpath("state")/lvim-commander/`: `<project>.json` (tabs), `bookmarks.json`, `buffer.json`, `settings.json`. It is not lvc's
TOML: the two programs do not share tabs.

## Modules

`core` (state, panels, loading), `ops` (operations, undo, the buffer), `commands` (every command as data), `ui` (the window, bars, quick view, tabs),
`preview`, `icons`, `git`, `remote`, `instructions` (what a plugin answers), `host` and `plugins` (the clients of the two helper processes),
`settings`, `health`. Tests: `make test` (`tests/`).

## License

BSD-3-Clause.
