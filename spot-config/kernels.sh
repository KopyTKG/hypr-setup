#!/bin/bash
# kernels.sh — install and remove kernels, picked in spot (menu → Packages).
#
#   kernels.sh install | remove          pick one (remove: one or more)
#   kernels.sh do-install <package>...   what the terminal then runs
#   kernels.sh do-remove <package>...
#
# The list is grouped by source (repositories of pacman.conf, then the AUR).
# A kernel comes with its headers, which out-of-tree modules need. The running
# kernel is never removed, nor the last one; when the running one cannot be told
# (its files went with an update: reboot first), nothing is removed.

self=$(readlink -f "$0")
# Repository kernels are whatever has a "-headers" package beside it. The AUR is too
# big to list that way: these are the ones offered from it.
aur=(linux-xanmod linux-xanmod-lts linux-lqx linux-mainline linux-ck)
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

# "group<TAB>repo<TAB>name<TAB>version" of every kernel on offer. A name in several
# places is listed once, from the first: pacman.conf's order, then the AUR.
catalog() {
  {
    pacman -Sl | awk '
      { ver[$1 " " $2] = $3; if ($2 ~ /^linux(-[a-z0-9]+)*$/ && $2 != "linux-api") { r[++n] = $1; p[n] = $2 } }
      END { for (i = 1; i <= n; i++) if ((r[i] " " p[i] "-headers") in ver) {
              g = r[i]; if (g ~ /^cachyos/) g = "cachyos"
              print g "\t" r[i] "\t" p[i] "\t" ver[r[i] " " p[i]] } }'
    command -v yay >/dev/null &&
      LC_ALL=C timeout 15 yay -Si --aur "${aur[@]}" 2>/dev/null |
        awk '$1 == "Name" { n = $3 } $1 == "Version" { print "aur\taur\t" n "\t" $3 }'
  } | awk -F '\t' '!seen[$3]++'
}

# the kernels that are installed, from AUR or anywhere else
kernels_here() {
  local f
  for f in "$modules"/*/pkgbase; do [[ -r $f ]] && cat "$f"; done | sort -u
}

is_kernel() { kernels_here | grep -qxF -- "$1"; }
installed() { pacman -Qq "$1" >/dev/null 2>&1; }
running() { cat "$modules/$(uname -r)/pkgbase" 2>/dev/null; }
say() { notify-send "Kernels" "$1"; echo "kernels.sh: $1" >&2; }

# pick_many <dialog> <title>: the selected row of stdin (or the ticked ones)
pick_many() {
  local hint="Tab ticks several"
  [[ $1 == pick-groups.toml ]] && hint="Type to search, Enter installs"
  SPOT_TITLE=$2 SPOT_PLACEHOLDER=$hint spot "$(dirname "$self")/$1"
}

# What can be installed, grouped by where it comes from, then what can be removed.
install_rows() {
  local group repo k version note now
  now=$(running)
  local -A have=()
  while read -r k; do have[$k]=1; done < <(pacman -Qq)   # once, not per row
  while IFS=$'\t' read -r group repo k version; do
    note=$(about "$k")
    [[ $group == aur ]] && note="built from source, can take hours"
    if [[ $k == "$now" ]]; then
      note="✓ running${note:+ · $note}"
    elif [[ -n ${have[$k]:-} ]]; then
      note="✓ installed${note:+ · $note}"
    fi
    printf '%s\t%s  %s%s\n' "$group" "$k" "$version" "${note:+ · $note}"
  done < <(catalog)
}

remove_rows() {
  local k now
  now=$(running)
  while read -r k; do
    [[ -n $k && $k != "$now" ]] && installed "$k" &&
      printf '%s\t%s\n' "$k" "$(LC_ALL=C pacman -Q "$k" | awk '{ print $2 }')"
  done < <(kernels_here)
}

# picked <dialog> <title> <rows> <command>: pick, then run the command in a terminal
picked() {
  local rows name rest args=()
  if [[ -n $3 ]]; then
    rows=$(pick_many "$1" "$2" <<<"$3") || exit 0
  else   # the dialog reads its own rows
    rows=$(pick_many "$1" "$2" </dev/null) || exit 0
  fi
  while IFS=$' \t' read -r name rest; do
    [[ -n $name ]] && args+=("$name")
  done <<<"$rows"
  (( ${#args[@]} )) || exit 0
  exec uwsm-app -- xdg-terminal-exec "$self" "$4" "${args[@]}"
}

# may_remove <package>...: say why not, or succeed
may_remove() {
  local now k f left=0
  now=$(running)
  [[ -n $now ]] || { echo "Cannot tell which kernel is running (was it just updated?). Reboot first."; return 1; }
  for k in "$@"; do
    is_kernel "$k" && installed "$k" || { echo "Not an installed kernel: $k"; return 1; }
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
  rows) install_rows ;;   # what pick-groups.toml lists, read once its window is up
  install) picked pick-groups.toml "Install kernel" "" do-install ;;
  remove)
    [[ -n $(running) ]] || { say "cannot tell which kernel is running: reboot first"; exit 1; }
    rows=$(remove_rows)
    [[ -n $rows ]] || { say "only the running kernel is installed: nothing to remove"; exit 0; }
    picked pick-detail.toml "Remove kernel" "$rows" do-remove ;;
  do-install)
    shift
    (( $# )) || exit 2
    list=$(catalog)
    packages=() from_aur=()
    for k in "$@"; do
      repo=$(awk -F '\t' -v k="$k" '$3 == k { print $2 }' <<<"$list")
      [[ -n $repo ]] || { echo "kernels.sh: not a kernel on offer: $k" >&2; hold; exit 2; }
      if [[ $repo == aur ]]; then
        from_aur+=("aur/$k" "aur/$k-headers")
      else
        packages+=("$repo/$k" "$repo/$k-headers")
      fi
    done
    echo "Installing: ${packages[*]} ${from_aur[*]}"
    echo "Free on /boot: $(df -h --output=avail /boot 2>/dev/null | tail -n 1 | tr -d ' ')"
    echo
    ok=1
    if (( ${#packages[@]} )); then shelly install standard "${packages[@]}" || ok=0; fi
    if (( ok && ${#from_aur[@]} )); then yay -S "${from_aur[@]}" || ok=0; fi
    echo
    if (( ! ok )); then
      echo "Install failed."
    elif installed limine-mkinitcpio-hook; then
      echo "Done. Limine got a boot entry for it: choose it in the boot menu at the next start."
    else
      echo "Done. Check that your boot loader has an entry for it before relying on it."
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
