#!/bin/bash
# qr.sh — the QR code app (spot-config/qr.toml) and its history.
#
#   qr.sh           open the dialog, with the history
#   qr.sh make      what the dialog runs: the typed text, else the picked one
#   qr.sh clear     forget the history
#
# History: the last 20 texts, newest first, in $XDG_STATE_HOME/spot-qr/history,
# readable by you only. NOT remembered: Wi-Fi codes with a password and one-time
# password setup links (otpauth:), which would keep secrets in a plain file.

KEEP=20
dir=${XDG_STATE_HOME:-$HOME/.local/state}/spot-qr
history=$dir/history
config=$(dirname "$(readlink -f "$0")")/qr.toml

secret() {  # secret <text>
  local t=${1,,}
  [[ $t == otpauth:* || $t == otpauth-migration:* ]] && return 0
  [[ $t == wifi:* && $t =~ [:\;]p:[^\;] ]]
}

remember() {  # remember <text>
  secret "$1" && return 0
  (( ${#1} <= 2000 )) || return 0
  ( umask 077
    mkdir -p "$dir" || exit 0
    tmp=$(mktemp "$dir/history.XXXXXX") || exit 0
    { printf '%s\n' "$1"; [[ -f $history ]] && grep -vxF -e "$1" -- "$history"; } | head -n "$KEEP" > "$tmp"
    mv -f "$tmp" "$history" )
}

make() {
  local text=${SPOT_VALUE_TEXT:-${SPOT_VALUE_PAST:-}} png
  text=${text//$'\n'/ }
  [[ -n $text ]] || { echo "Type something first" >&2; return 1; }
  png=$(mktemp "${XDG_RUNTIME_DIR:?}/qr-XXXXXX.png") || return 1
  printf %s "$text" | qrencode -t PNG -s 12 -m 4 -l M -o "$png" || { rm -f "$png"; return 1; }
  remember "$text"
  # The picture lives in memory and goes when its dialog closes. Back there runs
  # this app again.
  QR_PNG=$png SPOT_BACK=$(printf %q "$(dirname "$config")/qr.sh") setsid -f sh -c 'spot "$1"; rm -f "$QR_PNG"' sh "$(dirname "$config")/qr-show.toml" >/dev/null 2>&1
}

case ${1:-} in
  "")    { [[ -f $history ]] && cat -- "$history"; } | spot "$config"; exit 0 ;;
  make)  make ;;
  clear) rm -f -- "$history" ;;
  *)     echo "usage: qr.sh [make|clear]" >&2; exit 2 ;;
esac
