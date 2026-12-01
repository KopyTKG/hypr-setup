#!/bin/bash
# yazi, Ctrl+O: "open with" for one file, with its name as the title.
file=$1
[[ -e $file ]] || exit 1
name=${file##*/}
(( ${#name} > 40 )) && name="${name:0:37}…"
SPOT_TARGET=$file SPOT_TITLE="$name open with…" exec spot "$HOME/.config/spot/open-with.toml"
