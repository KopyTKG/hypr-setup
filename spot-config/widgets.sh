#!/bin/bash
# widgets.sh — what the column widgets on workspace 6 read and do
# (system.toml, toggles.toml, audio.toml, updates.toml).

temp() { # <hwmon name>
  local d
  for d in /sys/class/hwmon/hwmon*; do
    [[ $(<"$d/name") == "$1" ]] && { echo $(($(<"$d/temp1_input") / 1000)); return; }
  done
  return 1
}

cpu() { # busy percent over half a second
  local _ user nice system idle iowait irq softirq steal a b t1 t2
  read -r _ user nice system idle iowait irq softirq steal _ </proc/stat
  a=$((idle + iowait)) t1=$((user + nice + system + idle + iowait + irq + softirq + steal))
  sleep 0.5
  read -r _ user nice system idle iowait irq softirq steal _ </proc/stat
  b=$((idle + iowait)) t2=$((user + nice + system + idle + iowait + irq + softirq + steal))
  echo $((100 * ((t2 - t1) - (b - a)) / (t2 - t1)))
}

sink() { # the output sound goes to, by its readable name
  pactl -f json list sinks | jq -r --arg n "$(pactl get-default-sink)" '.[] | select(.name == $n) | .description
      | if length > 22 then .[:21] + "…" else . end'
}

case ${1:-} in
  cpu) cpu ;;
  ram) free | awk '/^Mem:/ { printf "%d\n", 100 * ($2 - $7) / $2 }' ;;
  cputemp) temp k10temp || temp coretemp ;;
  gputemp) temp amdgpu ;;
  disk) df --output=pcent "$2" | tail -n 1 | tr -d ' %' ;;
  wifi)
    [[ -n ${2:-} ]] && exec nmcli radio wifi "$2"
    [[ $(nmcli radio wifi) == enabled ]] && echo on || echo off ;;
  bluetooth)
    [[ -n ${2:-} ]] && { bluetoothctl power "$2" >/dev/null; exit; }
    bluetoothctl show | grep -q 'Powered: yes' && echo on || echo off ;;
  volume) wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{ printf "%d\n", $2 * 100 + 0.5 }' ;;
  mic)
    [[ -n ${2:-} ]] && exec wpctl set-mute @DEFAULT_AUDIO_SOURCE@ "$([[ $2 == on ]] && echo 0 || echo 1)"
    wpctl get-volume @DEFAULT_AUDIO_SOURCE@ | grep -q MUTED && echo off || echo on ;;
  sink) sink ;;
  pending)
    n=$(head -n 1 ~/.cache/arch-update-check/count 2>/dev/null)
    [[ ${n:-0} -gt 0 ]] && echo "$n waiting" || echo "up to date" ;;
  last-upgrade)
    at=$(grep 'starting full system upgrade' /var/log/pacman.log | tail -n 1)
    at=${at#\[}
    date -d "${at%%T*}" '+%-d %B' ;;
  update) # a terminal of its own, which outlives the click
    setsid -f uwsm-app -- xdg-terminal-exec bash -c "fish -c update; read -p 'Press Enter to close.'" >/dev/null 2>&1 ;;
  *) echo "widgets.sh: unknown '${1:-}'" >&2; exit 2 ;;
esac
