#!/bin/bash
# kernels.sh — install and remove kernels, picked in spot (menu → Packages).
#
#   kernels.sh install | remove          pick one or more
#   kernels.sh do-install <package>...   what the terminal then runs
#   kernels.sh do-remove <package>...
#
# A kernel comes with its headers, which out-of-tree modules need. The running
# kernel is never removed, nor the last one; when the running one cannot be told
# (its files went with an update: reboot first), nothing is removed.

self=$(readlink -f "$0")
# Only these, and only from the official repositories (core and extra).
known=(linux linux-lts linux-zen linux-hardened linux-rt linux-rt-lts)
modules=${KERNEL_MODULES:-/usr/lib/modules}

about() {
  case $1 in
    linux)          echo "the Arch default" ;;
    linux-lts)      echo "long-term support" ;;
    linux-zen)      echo "tuned for desktop use" ;;
    linux-hardened) echo "security first, some things stop working" ;;
    linux-rt)       echo "real time" ;;
    linux-rt-lts)   echo "real time, long-term" ;;
  esac
}

is_known() { local k; for k in "${known[@]}"; do [[ $1 == "$k" ]] && return 0; done; return 1; }
installed() { pacman -Qq "$1" >/dev/null 2>&1; }
running() { cat "$modules/$(uname -r)/pkgbase" 2>/dev/null; }
say() { notify-send "Kernels" "$1"; echo "kernels.sh: $1" >&2; }

# pick_many <title>: the ticked "name<TAB>detail" rows of stdin, or the selected one
pick_many() { SPOT_TITLE=$1 SPOT_PLACEHOLDER="Tab ticks several" spot "$(dirname "$self")/pick-detail.toml"; }

# The rows of what the repositories have, then of what can be removed.
install_rows() {
  local k version mark now
  now=$(running)
  for k in "${known[@]}"; do
    version=$(LC_ALL=C pacman -Si "core/$k" 2>/dev/null | awk '$1 == "Version" { print $3; exit }')
    [[ -n $version ]] || version=$(LC_ALL=C pacman -Si "extra/$k" 2>/dev/null | awk '$1 == "Version" { print $3; exit }')
    [[ -n $version ]] || continue
    mark=""
    installed "$k" && mark="✓ installed · "
    [[ $k == "$now" ]] && mark="✓ running · "
    printf '%s\t%s%s · %s\n' "$k" "$mark" "$version" "$(about "$k")"
  done
}

remove_rows() {
  local k now
  now=$(running)
  for k in "${known[@]}"; do
    installed "$k" && [[ $k != "$now" ]] && printf '%s\t%s · %s\n' "$k" "$(LC_ALL=C pacman -Q "$k" | awk '{ print $2 }')" "$(about "$k")"
  done
}

# picked <title> <rows> <command>: pick, then run the command in a terminal
picked() {
  local rows name rest args=()
  rows=$(pick_many "$1" <<<"$2") || exit 0
  while read -r name rest; do
    [[ -n $name ]] || continue
    is_known "$name" || { say "not a kernel: $name"; exit 1; }
    args+=("$name")
  done <<<"$rows"
  (( ${#args[@]} )) || exit 0
  exec uwsm-app -- xdg-terminal-exec "$self" "$3" "${args[@]}"
}

# may_remove <package>...: say why not, or succeed
may_remove() {
  local now k f left=0
  now=$(running)
  [[ -n $now ]] || { echo "Cannot tell which kernel is running (was it just updated?). Reboot first."; return 1; }
  for k in "$@"; do
    is_known "$k" && installed "$k" || { echo "Not an installed kernel: $k"; return 1; }
    [[ $k != "$now" ]] || { echo "$k is the running kernel. Boot another one first."; return 1; }
  done
  for f in "$modules"/*/pkgbase; do
    [[ -r $f ]] || continue
    k=$(<"$f")
    [[ " $* " == *" $k "* ]] || left=$((left + 1))
  done
  (( left )) || { echo "That would leave no kernel."; return 1; }
}

hold() { echo; read -r -p "Press Enter to close."; }

case ${1:-} in
  install) picked "Install kernel" "$(install_rows)" do-install ;;
  remove)
    [[ -n $(running) ]] || { say "cannot tell which kernel is running: reboot first"; exit 1; }
    rows=$(remove_rows)
    [[ -n $rows ]] || { say "only the running kernel is installed: nothing to remove"; exit 0; }
    picked "Remove kernel" "$rows" do-remove ;;
  do-install)
    shift
    (( $# )) || exit 2
    packages=()
    for k in "$@"; do
      is_known "$k" || { echo "kernels.sh: not a kernel: $k" >&2; exit 2; }
      repo=core
      pacman -Si "core/$k" >/dev/null 2>&1 || repo=extra
      packages+=("$repo/$k" "$repo/$k-headers")
    done
    echo "Installing: ${packages[*]}"
    echo "Free on /boot: $(df -h --output=avail /boot 2>/dev/null | tail -n 1 | tr -d ' ')"
    echo
    if shelly install standard "${packages[@]}"; then
      echo
      if installed limine-mkinitcpio-hook; then
        echo "Done. Limine got a boot entry for it: choose it in the boot menu at the next start."
      else
        echo "Done. Check that your boot loader has an entry for it before relying on it."
      fi
    else
      echo "shelly failed (exit $?)"
    fi
    hold ;;
  do-remove)
    shift
    (( $# )) || exit 2
    may_remove "$@" || { hold; exit 1; }
    packages=()
    for k in "$@"; do
      packages+=("$k")
      installed "$k-headers" && packages+=("$k-headers")
    done
    echo "Remove: ${packages[*]}"
    echo "Running, and kept: $(running)"
    read -r -p "[y/N] " yes
    [[ ${yes,,} == y ]] || exit 0
    may_remove "$@" || { hold; exit 1; }   # again: time has passed
    shelly remove standard --no-cascade "${packages[@]}" || echo "shelly failed (exit $?)"
    hold ;;
  *) echo "usage: kernels.sh install | remove" >&2; exit 2 ;;
esac
