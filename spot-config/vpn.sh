#!/bin/bash
# vpn.sh — the VPN menu's rows and what picking one does (spot-config/vpn.toml).
#
#   vpn.sh rows          "LABEL<TAB>KEY" lines
#   vpn.sh pick KEY      connect it, or disconnect it when it is connected
#   vpn.sh scan          read the config names again, then reopen the menu
#
# WireGuard and /etc/openvpn/client configs are changed by the vpn spot mod, as
# root. openvpn3 profiles are yours already: no root, and a terminal in case it
# asks for a user name or password.

fail() { notify-send -u critical -a spot -- "VPN: not done" "$1"; exit 1; }
# row STATE NAME KIND KEY [INTERFACE]: a connected one also says where it is.
row() {
  local mark=○ info=
  if [[ $1 == on ]]; then
    mark=●
    [[ -n ${5-} ]] && info="   $5  $(addresses "$5")"
  fi
  printf '%s  %s   %s%s\t%s\n' "$mark" "$2" "$3" "$info" "$4"
}

# An interface's addresses (IPv6 link-local ones left out).
addresses() {
  local a
  a=$(ip -j addr show dev "$1" 2>/dev/null |
    jq -r '[.[].addr_info[]? | select(.scope != "link") | .local] | join(", ")')
  echo "${a:-no address}"
}

# The interface an openvpn-client service opened: its config does not have to be
# named after it, so ask this run's log (readable by wheel, no root).
ovpn_dev() {
  local id
  id=$(systemctl show -p InvocationID --value "openvpn-client@$1.service" 2>/dev/null)
  [[ -n $id ]] || return 0
  journalctl "_SYSTEMD_INVOCATION_ID=$id" -o cat --no-pager 2>/dev/null |
    sed -nE 's/.*(TUN\/TAP|DCO) device ([^ ]+) opened.*/\2/p' | tail -n 1
}

ovpn3_names() { openvpn3 configs-list --json 2>/dev/null | jq -r '.[]?.name // empty' 2>/dev/null; }
ovpn3_live()  { openvpn3 sessions-list 2>/dev/null | sed -n 's/^ *Config name: *//p' | sed 's/  *(.*)$//'; }

rows() {
  local out kind name state live dev
  if ! out=$(spot call vpn.configs 2>/dev/null); then
    printf 'The vpn mod is not running: spot mods allow vpn\tnone\n'
  elif [[ $out == unscanned ]]; then
    printf 'No config names yet: pick "Read configs" below\tnone\n'
  else
    # spot call prints a string's line breaks as "\n"; no name holds a "\".
    out=${out//\\n/$'\n'}
    while read -r kind name state; do
      case $kind in
        wg)   row "$state" "$name" WireGuard "wg:$name" "$name" ;;
        ovpn) state=off dev=
              systemctl -q is-active "openvpn-client@$name.service" && state=on dev=$(ovpn_dev "$name")
              row "$state" "$name" OpenVPN "ovpn:$name" "$dev" ;;
      esac
    done <<<"$out"
  fi
  command -v openvpn3 >/dev/null || return 0
  live=$(ovpn3_live)
  while IFS= read -r name; do
    [[ -n $name ]] || continue
    state=off; grep -qxF -- "$name" <<<"$live" && state=on
    row "$state" "$name" openvpn3 "ovpn3:$name"
  done < <(ovpn3_names)
}

# mod_call up|down KIND NAME
mod_call() { local out; out=$(spot call "vpn.$1" "$2" "$3" 2>&1) || fail "$out"; }

pick() {
  local kind=${1%%:*} name=${1#*:}
  case $kind in
    wg)
      if [[ -e /sys/class/net/$name ]]; then mod_call down wg "$name"; else mod_call up wg "$name"; fi ;;
    ovpn)
      if systemctl -q is-active "openvpn-client@$name.service"; then mod_call down ovpn "$name"
      else mod_call up ovpn "$name"; fi ;;
    ovpn3)
      if grep -qxF -- "$name" <<<"$(ovpn3_live)"; then
        out=$(openvpn3 session-manage --config "$name" --disconnect 2>&1) || fail "$out"
        notify-send -a spot -- VPN "disconnected $name"
      else
        exec uwsm-app -- xdg-terminal-exec bash -c \
          'openvpn3 session-start --config "$1"; read -rp "Press Enter to close."' _ "$name"
      fi ;;
  esac
}

scan() {
  local cache=$HOME/.cache/spot-vpn/configs before out
  [[ -d ${cache%/*} ]] || fail "~/.cache/spot-vpn is missing: run install.sh, then spot mods reload vpn"
  before=$(stat -c %y "$cache" 2>/dev/null)
  out=$(spot call vpn.scan 2>&1) || fail "$out"
  # Wait for the password and the answer, then show the list.
  for _ in {1..120}; do
    sleep 0.5
    [[ $(stat -c %y "$cache" 2>/dev/null) != "$before" ]] && exec spot ~/.config/spot/vpn.toml
  done
}

case ${1-} in
  rows) rows ;;
  pick) pick "${2-}" ;;
  scan) scan ;;
esac
