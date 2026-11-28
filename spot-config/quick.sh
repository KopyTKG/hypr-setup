#!/bin/bash
# quick.sh — the states behind spot-config/quick.toml.
#
#   quick.sh state <name>          print on or off; fail if it cannot be told
#   quick.sh set <name> on|off     make it so, and wait until it is
#
# Changing goes through the arch-toggle-* scripts, which only flip: set asks
# first, so that it never flips the wrong way, and waits, because some start
# their program in the background.

ON_BATTERY='^on batt: +on$'

state() {
  local t out
  case $1 in
    waybar)  pgrep -x waybar >/dev/null && echo on || echo off ;;
    idle)    pgrep -x hypridle >/dev/null && echo on || echo off ;;
    nightlight)
      pgrep -x hyprsunset >/dev/null || { echo off; return; }
      [[ $(hyprctl hyprsunset identity get 2>/dev/null) == true ]] && { echo off; return; }   # changes nothing
      t=$(hyprctl hyprsunset temperature 2>/dev/null | grep -oE '^[0-9]+') || return 1
      [[ $t == 6000 ]] && echo off || echo on ;;   # 6000 K is arch-toggle-nightlight's "off"
    notifications)
      out=$(makoctl mode 2>/dev/null) || return 1
      grep -q do-not-disturb <<<"$out" && echo off || echo on ;;
    touchpad) [[ -f ${XDG_RUNTIME_DIR:-/tmp}/hypr-touchpad-off ]] && echo off || echo on ;;
    gaps)     [[ -f $HOME/.cache/hypr/gaps-off ]] && echo off || echo on ;;
    battery-wallpaper)
      out=$(arch-wallpaper status) || return 1
      grep -qE "$ON_BATTERY" <<<"$out" && echo on || echo off ;;
    *) echo "quick.sh: unknown name '$1'" >&2; return 2 ;;
  esac
}

flip() {
  case $1 in
    waybar)            arch-toggle-waybar ;;
    idle)              arch-toggle-idle ;;
    nightlight)        arch-toggle-nightlight ;;
    notifications)     arch-toggle-notification-silencing ;;
    touchpad)          arch-toggle-touchpad ;;
    gaps)              arch-toggle-window-gaps ;;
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
    flip "$name" >/dev/null 2>&1
    for _ in {1..30}; do
      [[ $(state "$name") == "$want" ]] && exit 0
      sleep 0.1
    done
    echo "quick.sh: $name did not turn $want" >&2
    exit 1 ;;
  *) echo "usage: quick.sh state <name> | set <name> on|off" >&2; exit 2 ;;
esac
