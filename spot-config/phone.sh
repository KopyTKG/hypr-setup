#!/bin/bash
# phone.sh — the phone menu's rows and what picking one does (spot-config/phone.toml),
# through KDE Connect.
#
#   phone.sh rows            "LABEL<TAB>KEY" lines
#   phone.sh unpair-rows     the paired phones, for the Unpair page
#   phone.sh pick KEY        do it (KEY is ACTION:DEVICE)
#   phone.sh send FILE...    send files to the connected phone (yazi: c p)
#
# SMS and calls are in phone-sms.py.
#
# Talks to kdeconnectd on your session bus, which starts it when it is not running.
# A script and not a spot mod on purpose: a mod given that bus could do anything you
# can. A device's name comes from the network, so it is only ever shown.

BUS=org.kde.kdeconnect
ROOT=/modules/kdeconnect
DEV=org.kde.kdeconnect.device
here=$(dirname "$(readlink -f "$0")")

esc()  { local s=${1//&/&amp;}; s=${s//</&lt;}; printf %s "${s//>/&gt;}"; }
say()  { notify-send -a spot -- "$1" "$(esc "${2-}")"; }
fail() { notify-send -u critical -a spot -- "Phone: not done" "$(esc "$1")"; exit 1; }

call() { busctl --user --json=short --timeout=10 -- call "$BUS" "$@"; }

# dev_call DEVICE PLUGIN METHOD [SIGNATURE ARG...]   PLUGIN "" is the device itself
dev_call() {
  local path=$ROOT/devices/$1 iface=$DEV
  [[ -n $2 ]] && path+=/$2 iface+=.$2
  local method=$3; shift 3
  call "$path" "$iface" "$method" "$@"
}
# All properties as one JSON object {name: value}
props() {
  local path=$ROOT/devices/$1 iface=$DEV
  [[ -n ${2-} ]] && path+=/$2 iface+=.$2
  call "$path" org.freedesktop.DBus.Properties GetAll s "$iface" 2>/dev/null | jq -c '.data[0] | map_values(.data)'
}

ids() { call "$ROOT" "$BUS.daemon" devices 2>/dev/null | jq -r '.data[0][]' | grep -xE '[A-Za-z0-9_-]+'; }

# One line per device: ID<TAB>STATE<TAB>NAME
# STATE: on (paired, connected), off (paired, away), asks (wants to pair), asked, new
devices() {
  local id
  while read -r id; do
    props "$id" | jq -r --arg id "$id" '
      (if .isPaired then (if .isReachable then "on" else "off" end)
       elif .isPairRequestedByPeer then "asks"
       elif .isPairRequested then "asked"
       elif .isReachable then "new" else "gone" end) as $s
      | select($s != "gone")
      | [$id, $s, (.name | gsub("[[:cntrl:]]"; " ") | .[:60])] | join("\t")'
  done < <(ids)
}

# The same, after a short wait for phones to answer when none is connected.
look() {
  local out _
  out=$(devices)
  if ! grep -qE $'\t(on|asks|asked|new)\t' <<<"$out"; then
    call "$ROOT" "$BUS.daemon" forceOnNetworkChange >/dev/null 2>&1
    for _ in {1..6}; do
      sleep 0.25
      out=$(devices)
      grep -qE $'\t(on|asks|asked|new)\t' <<<"$out" && break
    done
  fi
  [[ -z $out ]] || printf '%s\n' "$out"
}

name_of() { props "$1" | jq -r '.name | gsub("[[:cntrl:]]"; " ") | .[:60]'; }
code_of() { props "$1" | jq -r '.verificationKey // ""'; }

battery() {
  props "$1" battery | jq -r 'select(.charge >= 0) | "   \(.charge)%" + (if .isCharging then " ↑" else "" end)'
}

# Ports 1714-1764 missing from ufw's rules (world-readable; absent: no ufw).
firewall_shut() {
  [[ -r /etc/ufw/user.rules && -r /etc/ufw/ufw.conf ]] || return 1
  grep -qi '^ENABLED=yes' /etc/ufw/ufw.conf && ! grep -q '1714:1764' /etc/ufw/user.rules
}

rows() {
  local list id state name plugins suffix on
  command -v kdeconnectd >/dev/null || { printf 'KDE Connect is not installed\tnone\n'; return; }
  list=$(look)
  on=$(grep -c $'\ton\t' <<<"$list")
  while IFS=$'\t' read -r id state name; do
    case $state in
      on)
        suffix=; (( on > 1 )) && suffix="  ·  $name"
        plugins=$(dev_call "$id" "" loadedPlugins 2>/dev/null | jq -r '.data[0][]')
        has() { grep -qx "kdeconnect_$1" <<<"$plugins"; }
        printf '󰄜  %s%s\tping:%s\n' "$name" "$(battery "$id")" "$id"
        has findmyphone && printf '󰂞  Ring it%s\tring:%s\n' "$suffix" "$id"
        has clipboard   && printf '󰆒  Send the clipboard%s\tclip:%s\n' "$suffix" "$id"
        has share       && printf '󰈪  Send files…%s\tfile:%s\n󰍩  Send a link or text…%s\ttext:%s\n' "$suffix" "$id" "$suffix" "$id"
        has sms         && printf '󰊌  Messages…%s\tsms:%s\n󰙓  New SMS…%s\tnewsms:%s\n' "$suffix" "$id" "$suffix" "$id"
        has telephony   && has share && printf '󰏲  Call…%s\tcall:%s\n' "$suffix" "$id"
        has sftp        && printf '󰉋  Browse its files%s\tbrowse:%s\n' "$suffix" "$id"
        has lockdevice  && printf '󰌾  Lock it%s\tlock:%s\n' "$suffix" "$id" ;;
      asks)
        printf '󰄬  Accept %s, if it shows %s\taccept:%s\n' "$name" "$(code_of "$id")" "$id"
        printf '󰅖  Refuse %s\trefuse:%s\n' "$name" "$id" ;;
      asked) printf '…  Waiting for %s to accept %s\tnone\n' "$name" "$(code_of "$id")" ;;
      new)   printf '󰌹  Pair with %s\tpair:%s\n' "$name" "$id" ;;
      off)   printf '○  %s   not connected\tnone\n' "$name" ;;
    esac
  done <<<"$list"
  [[ -n $list ]] || printf 'No phone found: open KDE Connect on it, same Wi-Fi\tnone\n'
  if ! (( on )) && firewall_shut; then
    printf '󰻌  The firewall has no KDE Connect rule: open it\tfirewall\n'
  fi
}

unpair_rows() {
  local id state name any=
  while IFS=$'\t' read -r id state name; do
    [[ $state == on || $state == off ]] || continue
    any=1
    printf '󰌸  Unpair %s\tunpair:%s\n' "$name" "$id"
  done < <(devices)
  [[ -n $any ]] || printf 'No paired phone\tnone\n'
}

# wait_pair DEVICE: until it is paired (0), or refused or timed out (1)
wait_pair() {
  local _ s
  for _ in {1..70}; do
    s=$(props "$1" | jq -r 'if .isPaired then "yes" elif .isPairRequested or .isPairRequestedByPeer then "wait" else "no" end')
    [[ $s == yes ]] && return 0
    [[ $s == wait ]] || return 1
    sleep 0.5
  done
  return 1
}

# share DEVICE FILE...: as percent-encoded file:// addresses, so that no file name
# (spaces, #, %, a leading dash) can mean anything else.
share() {
  local id=$1 f path urls=(); shift
  for f; do
    [[ -d $f ]] && fail "$f is a folder: compress it first (yazi: c z)"
    [[ -f $f && -r $f ]] || fail "cannot read $f"
    path=$(realpath -s -- "$f") || fail "cannot read $f"
    urls+=("file://$(printf %s "$path" | od -An -v -tx1 | tr -d ' \n' | sed 's/../%&/g; s/%2f/\//g')")
  done
  dev_call "$id" share shareUrls as "${#urls[@]}" "${urls[@]}" >/dev/null 2>&1 || fail "KDE Connect did not take the files"
  if (( $# == 1 )); then say "Sending to $(name_of "$id")" "${1##*/}"
  else say "Sending to $(name_of "$id")" "$# files"; fi
}

# The connected phone; a list to pick from when there are more.
which_phone() {
  local list n pick
  list=$(look | awk -F'\t' '$2 == "on"')
  [[ -n $list ]] || return 1
  n=$(wc -l <<<"$list")
  if (( n == 1 )); then cut -f1 <<<"$list"; return; fi
  pick=$(awk -F'\t' '{ print NR ". " $3 }' <<<"$list" | SPOT_TITLE="Send to" spot "$here/pick.toml") || exit 0
  sed -n "${pick%%.*}p" <<<"$list" | cut -f1
}

send() {
  local id
  (( $# )) || fail "no files given"
  id=$(which_phone) || fail "no phone is connected"
  [[ -n $id ]] || exit 0
  share "$id" "$@"
}

# In a terminal: pick files in yazi, then send them.
choose() {
  local id=$1 tmp files
  tmp=$(mktemp "${XDG_RUNTIME_DIR:?}/phone-XXXXXX") || exit 1
  yazi --chooser-file="$tmp" "$HOME"
  mapfile -t files <"$tmp"; rm -f "$tmp"
  (( ${#files[@]} )) && share "$id" "${files[@]}"
}

text() {
  local id=$1 t
  t=$(SPOT_BACK="spot $(printf %q "$here/phone.toml")" spot "$here/phone-text.toml") || exit 0
  [[ -n $t ]] || exit 0
  if [[ $t =~ ^https?://[^[:space:]]+$ ]]; then
    dev_call "$id" share shareUrl s "$t" >/dev/null 2>&1 || fail "KDE Connect did not take the link"
  else
    dev_call "$id" share shareText s "$t" >/dev/null 2>&1 || fail "KDE Connect did not take the text"
  fi
  say "Sent to $(name_of "$id")"
}

browse() {
  local id=$1 dir
  if [[ $(dev_call "$id" sftp mountAndWait 2>/dev/null | jq -r '.data[0]') != true ]]; then
    fail "$(dev_call "$id" sftp getMountError 2>/dev/null | jq -r '.data[0] | select(. != "")' | grep . || echo 'its files could not be opened (allow file access in KDE Connect on the phone)')"
  fi
  # The folders the phone shares; its root itself may not be listable.
  dir=$(dev_call "$id" sftp getDirectories 2>/dev/null | jq -r '.data[0] | keys_unsorted[0] // ""')
  [[ -d $dir ]] || dir=$(dev_call "$id" sftp mountPoint 2>/dev/null | jq -r '.data[0]')
  [[ -d $dir ]] || fail "its files are not there after connecting"
  # the folder app you chose (Dolphin by default); yazi if nothing opens folders
  [[ -n $(xdg-mime query default inode/directory 2>/dev/null) ]] && exec xdg-open "$dir"
  exec arch-floatterm yazi yazi "$dir"
}

# people DEVICE call|sms TITLE: whom? phone-sms.py does the rest
people() {
  PHONE_ID=$1 PHONE_DO=$2 SPOT_TITLE=$3 SPOT_BACK="spot $(printf %q "$here/phone.toml")" exec spot "$here/phone-people.toml"
}

pick() {
  local do=${1%%:*} id=${1#*:} name
  case $do in
    none)     return ;;
    firewall) exec spot "$here/firewall.toml" ;;
  esac
  [[ $id =~ ^[A-Za-z0-9_-]+$ ]] || fail "unknown device"
  name=$(name_of "$id"); [[ -n $name ]] || fail "that phone is gone"
  case $do in
    ping)   dev_call "$id" ping sendPing >/dev/null 2>&1 || fail "$name did not take the ping" ;;
    ring)   dev_call "$id" findmyphone ring >/dev/null 2>&1 || fail "$name cannot be rung" ;;
    clip)   dev_call "$id" clipboard sendClipboard >/dev/null 2>&1 || fail "the clipboard was not sent"
            say "Clipboard sent to $name" ;;
    file)   exec arch-floatterm yazi "$here/phone.sh" choose "$id" ;;
    text)   text "$id" ;;
    sms)    PHONE_ID=$id SPOT_BACK="spot $(printf %q "$here/phone.toml")" exec spot "$here/phone-messages.toml" ;;
    newsms) people "$id" sms "New SMS" ;;
    call)   people "$id" call "Call" ;;
    browse) browse "$id" ;;
    lock)   dev_call "$id" lockdevice setLocked b true >/dev/null 2>&1 || fail "$name cannot be locked" ;;
    pair)
      dev_call "$id" "" requestPairing >/dev/null 2>&1 || fail "could not ask $name"
      say "Pairing with $name" "Accept on the phone only if it shows $(code_of "$id")"
      wait_pair "$id" && say "Paired with $name" || fail "$name did not accept" ;;
    accept)
      dev_call "$id" "" acceptPairing >/dev/null 2>&1
      wait_pair "$id" && say "Paired with $name" || fail "pairing with $name failed" ;;
    refuse) dev_call "$id" "" cancelPairing >/dev/null 2>&1 || fail "could not refuse $name" ;;
    unpair) dev_call "$id" "" unpair >/dev/null 2>&1 || fail "could not unpair $name"
            say "Unpaired $name" ;;
    *)      fail "unknown action" ;;
  esac
}

case ${1-} in
  rows)        rows ;;
  unpair-rows) unpair_rows ;;
  pick)        pick "${2-}" ;;
  send)        shift; send "$@" ;;
  choose)      choose "${2:?}" ;;
  *)           echo "usage: phone.sh rows | unpair-rows | pick KEY | send FILE..." >&2; exit 2 ;;
esac
