#!/bin/sh
# What lvim-commander runs through, installed from nothing but git and cargo (no terminal program, no other checkout is needed first):
#   lvim-commander-host   the core (listing, file operations, the trash, archives) over JSON lines
#   lvim-plugin           the plugin host, and the plugins it serves: git, remote, devices, preview, open
#   lvim-player           sound and video in the preview (the quick view, `vp`, and the picker's)
# With lvim-pack: build = "sh scripts/install.sh".  By hand: sh scripts/install.sh   (or :LvimCommanderInstall)
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
parts="commander-host host git remote devices preview open player"
boot=$here/../lvim-fuzzy-plugin/scripts/bootstrap.sh
if [ -f "$boot" ]; then
    sh "$boot" $parts
else
    tmp=$(mktemp) && curl -fsSL https://raw.githubusercontent.com/lvim-tech/lvim-fuzzy-plugin/main/scripts/bootstrap.sh -o "$tmp" || { echo "install: cannot fetch bootstrap.sh (no network?)" >&2; rm -f "$tmp"; exit 1; }
    rc=0; sh "$tmp" $parts || rc=$?; rm -f "$tmp"; [ "$rc" -eq 0 ] || exit "$rc"
fi
