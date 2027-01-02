#!/bin/sh
# emoji-grid.sh <category> — the tiles of one Unicode category for emoji-grid.toml,
# as EMOJI<TAB>EMOJI: fully-qualified forms, without the skin tone variants.
f=/usr/share/unicode/emoji/emoji-test.txt
[ -r "$f" ] || { echo "No emoji data: sudo pacman -S unicode-emoji" >&2; exit 1; }
awk -v want="$1" '/^# group: / { g = substr($0, 10); next }
  g == want && /; fully-qualified/ && !/skin tone/ { sub(/^[^#]*# /, ""); printf "%s\t%s\n", $1, $1 }' "$f"
