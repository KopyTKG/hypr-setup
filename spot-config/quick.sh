#!/bin/bash
# quick.sh — the states behind spot-config/quick.toml.
#
#   quick.sh state <name>          print on or off; fail if it cannot be told
#   quick.sh set <name> on|off     make it so, and wait until it is
#
# The desktop mod's switches (waybar, idle, nightlight, touchpad, gaps) are
# read and set through it. The rest only flip: set asks first, so that it never
# flips the wrong way, and waits, because some start their program in the
# background.

MOD='^(waybar|idle|nightlight|touchpad|gaps)$'

ON_BATTERY='^on batt: +on$'

state() {
  local out
  [[ $1 =~ $MOD ]] && { spot get --fresh "desktop.$1"; return; }
  case $1 in
    notifications)
      out=$(makoctl mode 2>/dev/null) || return 1
      grep -q do-not-disturb <<<"$out" && echo off || echo on ;;
    battery-wallpaper)
      out=$(arch-wallpaper status) || return 1
      grep -qE "$ON_BATTERY" <<<"$out" && echo on || echo off ;;
    *) echo "quick.sh: unknown name '$1'" >&2; return 2 ;;
  esac
}

flip() {
  case $1 in
    notifications)     arch-toggle-notification-silencing ;;
    battery-wallpaper) arch-wallpaper battery toggle ;;
  esac
}

case ${1:-} in
  state) state "${2:-}" ;;
  set)
    name=${2:-} want=${3:-}
    [[ $want == on || $want == off ]] || { echo "quick.sh: set <name> on|off" >&2; exit 2; }
    now=$(state "$name") || { echo "quick.sh: cannot tell the state of $name" >&2; exit 1; }
    [[ $now == "$want" ]] && exit 0
    if [[ $name =~ $MOD ]]; then
      spot call desktop.set "$name" "$want" >/dev/null || exit
    else
      flip "$name" >/dev/null 2>&1
    fi
    for _ in {1..30}; do
      [[ $(state "$name") == "$want" ]] && exit 0
      sleep 0.1
    done
    echo "quick.sh: $name did not turn $want" >&2
    exit 1 ;;
  *) echo "usage: quick.sh state <name> | set <name> on|off" >&2; exit 2 ;;
esac
