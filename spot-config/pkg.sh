#!/bin/bash
# pkg.sh — installing and removing from spot: packages (repositories, AUR,
# Flatpak), fonts and mise dev tools.
#
#   pkg.sh remove                pick an installed package, remove it
#   pkg.sh remove-fonts          the same, of the installed fonts
#   pkg.sh remove-tools          pick an installed mise tool@version, uninstall it
#   pkg.sh uninstall "<src> <name>"...     what the terminal runs for the first two
#   pkg.sh tool-uninstall <tool@version>... and for the last
#
# Tab ticks several (spot >= 0.10.4; an older spot takes the selected row only).
#   pkg.sh fonts                 pick a font package, install it
#   pkg.sh tools                 pick a mise tool, then a version, use it globally
#   pkg.sh tool-install <tool> <version>   what that terminal runs
#   pkg.sh search <words>        rows for spot: label<TAB>"standard|aur|flatpak name"<TAB>comment
#   pkg.sh activate "<src> <name>"...  open a terminal that installs them with shelly
#   pkg.sh install "<src> <name>"...   what that terminal runs
#
# Names and descriptions come from the repositories, the AUR and Flathub, so they are text,
# never part of a command: a name must look like a package name to be installed.

self=$(readlink -f "$0")
LIMIT=30

good_name() { [[ $1 =~ ^[a-zA-Z0-9@_+][a-zA-Z0-9@._+-]*$ ]]; }
good_tool() { [[ $1 =~ ^[a-zA-Z0-9@_+][a-zA-Z0-9@._+:/-]*$ ]]; }
# A Flatpak application id: reverse-DNS, at least three parts.
good_app() { [[ $1 =~ ^[A-Za-z_][A-Za-z0-9_-]*(\.[A-Za-z0-9_][A-Za-z0-9_-]*){2,}$ ]]; }
good_version() { [[ $1 =~ ^[a-zA-Z0-9_][a-zA-Z0-9._+-]*$ ]]; }

# pick <title> <placeholder> [spot flags]: one of the lines on stdin
pick() {
  local title=$1 hint=$2; shift 2
  SPOT_TITLE=$title SPOT_PLACEHOLDER=$hint spot "$@" "$(dirname "$self")/pick.toml"
}

# pick_many: the same, with tick boxes: each ticked line, or the selected one
pick_many() {
  SPOT_TITLE=$1 SPOT_PLACEHOLDER=$2 spot "$(dirname "$self")/pick-many.toml"
}

# pairs "<source> <name>"... : fail unless every one is a package that can be
# named; sets the arrays standard, aur and flatpak.
pairs() {
  local v source name rest
  standard=() aur=() flatpak=()
  (( $# )) || return 1
  for v in "$@"; do
    read -r source name rest <<<"$v"
    [[ -z $rest ]] && good_name "$name" || return 1
    case $source in
      standard) standard+=("$name") ;;
      aur)      aur+=("$name") ;;
      flatpak)  good_app "$name" || return 1; flatpak+=("$name") ;;
      *)        return 1 ;;
    esac
  done
}

# The Flatpak applications installed: "id  version  [Flatpak]  name".
flatpak_rows() {
  command -v flatpak >/dev/null 2>&1 || return 0
  flatpak list --app --columns=application,version,name 2>/dev/null |
    awk -F'\t' 'NF { printf "%s  %s  [Flatpak]  %s\n", $1, ($2 == "" ? "-" : $2), $3 }'
}

# What is installed: what you asked for first, then what came as a dependency;
# Flatpak applications after.
# "name  version", with [AUR] for packages no repository has.
installed_rows() {
  local foreign
  foreign=$(pacman -Qmq | tr '\n' ' ')
  { pacman -Qe | sed 's/^/0 /'; pacman -Qd | sed 's/^/1 /'; } |
    awk -v foreign="$foreign" '
      BEGIN { split(foreign, a, " "); for (i in a) aur[a[i]] = 1 }
      { print $2 "  " $3 (aur[$2] ? "  [AUR]" : "") ($1 == 1 ? "  dependency" : "") }'
  flatpak_rows
}

# source_of <name>: how shelly is to remove an installed package
source_of() { pacman -Qmq "$1" >/dev/null 2>&1 && echo aur || echo standard; }

# remove_picked <title> <rows>: pick some and remove them in a terminal
remove_picked() {
  local rows name args=()
  [[ -n $2 ]] || { notify-send "$1" "nothing to remove"; return 0; }
  rows=$(pick_many "$1" "Type a name… (Tab ticks several)" <<<"$2") || return 0
  local row
  while IFS= read -r row; do
    read -r name _ <<<"$row"
    [[ -n $name ]] || continue
    good_name "$name" || { notify-send "$1" "not a package: $name"; return 1; }
    if [[ $row == *"  [Flatpak]"* ]]; then args+=("flatpak $name")
    else args+=("$(source_of "$name") $name"); fi
  done <<<"$rows"
  (( ${#args[@]} )) || return 0
  exec uwsm-app -- xdg-terminal-exec "$self" uninstall "${args[@]}"
}

# Every font package of the repositories, Nerd Fonts first.
font_rows() {
  pacman -Slq | grep -E '^(ttf|otf)-|^noto-fonts' | sort -u |
    awk -v have="$(pacman -Qq | tr '\n' ' ')" '
      BEGIN { split(have, a, " "); for (i in a) got[a[i]] = 1 }
      { print (/nerd/ ? 0 : 1) "\t" $0 (got[$0] ? "  ✓ installed" : "") }' |
    sort -s -t$'\t' -k1,1n | cut -f2
}

# flatpak_search <words>: Flathub's catalogue (shelly keeps it), as rows.
flatpak_search() {
  local have
  have=$(flatpak list --app --columns=application 2>/dev/null)
  timeout 8 shelly search flatpak "$1" --json --limit "$LIMIT" 2>/dev/null |
    jq -r --arg q "${1,,}" --arg have "$have" '
      def clean: (. // "") | gsub("[[:cntrl:]]"; " ");
      ($have | split("\n") | map({(.): true}) | add // {}) as $installed
      | [.hits[]? | select(.type == "desktop-application" or .type == null)]
      | sort_by(if (.name | ascii_downcase) == $q then 0 else 1 end)
      | .[]
      | [ (.name | clean) + "  [Flatpak]"
            + (if .verification_verified then "  ✓ verified" else "" end)
            + (if $installed[.app_id] then "  ✓ installed" else "" end),
          "flatpak " + (.app_id | clean),
          (.summary | clean) ]
      | join("\t")'
}

# rows <source> <words>: shelly's JSON as rows; the exact name first, then the
# repositories' own order, or by popularity for the AUR.
rows() {
  local source=$1 words=$2 limit=()
  [[ $source == standard ]] && limit=(--limit "$LIMIT")
  timeout 8 shelly search "$source" "$words" --json "${limit[@]}" 2>/dev/null |
    jq -r --arg source "$source" --arg q "${words,,}" --arg have "$(pacman -Qq 2>/dev/null)" --argjson limit "$LIMIT" '
      def clean: (. // "") | gsub("[[:cntrl:]]"; " ");
      ($have | split("\n") | map({(.): true}) | add // {}) as $installed
      | (if $source == "aur" then sort_by(-(.Popularity // 0)) else . end)
      | sort_by(if (.Name | ascii_downcase) == $q then 0 else 1 end)
      | .[:$limit][]
      | [ (.Name | clean) + "  " + (.Version | clean)
            + "  [" + (if $source == "aur" then "AUR" else (.Repository | clean) end) + "]"
            + (if $installed[.Name] then "  ✓ installed" else "" end),
          $source + " " + (.Name | clean),
          (.Description | clean) ]
      | join("\t")'
}

case ${1:-} in
  search)
    words=${2:-}
    [[ ${#words} -ge 2 && $words != -* ]] || exit 0
    # Both at once; the repositories are shown first.
    aur=$(mktemp "${XDG_RUNTIME_DIR:?}/pkg-XXXXXX") || exit 1
    flat=$(mktemp "${XDG_RUNTIME_DIR:?}/pkg-XXXXXX") || exit 1
    trap 'rm -f "$aur" "$flat"' EXIT
    rows aur "$words" > "$aur" &
    flatpak_search "$words" > "$flat" &
    rows standard "$words"
    wait
    cat "$flat" "$aur" ;;
  remove)       remove_picked "Remove package" "$(installed_rows)" ;;
  remove-fonts) remove_picked "Remove font" "$(installed_rows | grep -E '^(ttf|otf)-|^noto-fonts')" ;;
  uninstall)
    pairs "${@:2}" || { echo "pkg.sh: not a list of packages: ${*:2}" >&2; exit 2; }
    # Asked here, so that nothing rests on whether shelly asks too.
    echo "Remove, with the dependencies nothing else needs:"
    printf '  %s\n' "${standard[@]}" "${aur[@]}" "${flatpak[@]}" | grep -v '^ *$'
    (( ${#standard[@]} )) && echo "Their configuration files in /etc are removed as well (not for AUR packages)."
    (( ${#flatpak[@]} )) && echo "A Flatpak's own data in ~/.var/app stays."
    read -r -p "[y/N] " yes
    [[ ${yes,,} == y ]] || exit 0
    if (( ${#standard[@]} )); then shelly remove standard --remove-config "${standard[@]}" || echo "shelly failed (exit $?)"; fi
    if (( ${#aur[@]} )); then shelly remove aur --cascade "${aur[@]}" || echo "shelly failed (exit $?)"; fi
    for app in "${flatpak[@]}"; do shelly remove flatpak "$app" || echo "shelly failed (exit $?)"; done
    (( ${#flatpak[@]} )) && { shelly purify flatpak --no-confirm >/dev/null 2>&1 || true; }
    echo; read -r -p "Press Enter to close." ;;
  remove-tools)
    rows=$(mise ls --installed 2>/dev/null | awk 'NF >= 2 { print $1 "@" $2 }' | sort -u)
    [[ -n $rows ]] || { notify-send "Remove dev tool" "nothing to remove"; exit 0; }
    picked=$(pick_many "Remove dev tool" "Type a tool… (Tab ticks several)" <<<"$rows") || exit 0
    args=()
    while read -r row; do
      [[ -n $row ]] || continue
      good_tool "${row%@*}" && good_version "${row##*@}" || { notify-send "Remove dev tool" "not a tool and version: $row"; exit 1; }
      args+=("$row")
    done <<<"$picked"
    (( ${#args[@]} )) || exit 0
    exec uwsm-app -- xdg-terminal-exec "$self" tool-uninstall "${args[@]}" ;;
  tool-uninstall)
    (( $# > 1 )) || exit 2
    for row in "${@:2}"; do
      [[ $row == *@* ]] && good_tool "${row%@*}" && good_version "${row##*@}" || { echo "pkg.sh: not a tool@version: $row" >&2; exit 2; }
    done
    echo "Uninstall:"; printf '  %s\n' "${@:2}"
    read -r -p "[y/N] " yes
    [[ ${yes,,} == y ]] || exit 0
    for row in "${@:2}"; do mise uninstall "$row" || echo "mise failed (exit $?)"; done
    read -r -p "Press Enter to close." ;;
  fonts)
    rows=$(font_rows | pick_many "Fonts" "Type a font name… (Tab ticks several)") || exit 0
    args=()
    while read -r name _; do [[ -n $name ]] && args+=("standard $name"); done <<<"$rows"
    (( ${#args[@]} )) || exit 0
    exec "$self" activate "${args[@]}" ;;
  tools)
    while :; do
      tool=$(mise registry 2>/dev/null | awk '{print $1}' | sort -u | pick "Dev tools" "Type a tool…") || exit 0
      [[ -n $tool ]] || exit 0
      good_tool "$tool" || { notify-send "Dev tools" "not a tool: $tool"; exit 1; }
      versions=$(timeout 30 mise ls-remote "$tool" 2>/dev/null | tac)
      [[ -n $versions ]] || { notify-send "Dev tools" "no versions found for $tool"; continue; }
      # Back here goes to the tools, not to whatever opened them.
      version=$(printf 'latest\n%s\n' "$versions" | SPOT_BACK= pick "$tool" "Pick a version…" --back)
      status=$?
      (( status == 4 )) && continue
      (( status == 0 )) || exit 0
      good_version "$version" || exit 0
      exec uwsm-app -- xdg-terminal-exec "$self" tool-install "$tool" "$version"
    done ;;
  tool-install)
    tool=${2:-} version=${3:-}
    good_tool "$tool" && good_version "$version" || { echo "pkg.sh: not a tool and version: $tool $version" >&2; exit 2; }
    mise use --global "$tool@$version" || echo "mise failed (exit $?)"
    echo; read -r -p "Press Enter to close." ;;
  preview)
    # of the row in $SPOT_VALUE: "<source> <name>"
    read -r source name rest <<<"${SPOT_VALUE:-}"
    [[ -z $rest ]] && good_name "$name" || exit 0
    case $source in
      standard)
        LC_ALL=C pacman -Si -- "$name" 2>/dev/null |
          sed -nE 's/^(Name|Version|Repository|Description|URL|Licenses|Depends On|Optional Deps|Download Size|Installed Size|Packager|Build Date) *: /\1: /p; /^ {8,}/p' ;;
      aur)
        timeout 8 shelly search aur "$name" --json 2>/dev/null |
          jq -r --arg n "$name" '[.[] | select(.Name == $n)][0] // empty
            | "Name: \(.Name)", "Version: \(.Version)", "Repository: AUR",
              "Description: \(.Description // "")", "URL: \(.Url // "")",
              "Maintainer: \(.Maintainer // "none (orphaned)")",
              "Votes: \(.NumVotes // 0)   Popularity: \(.Popularity // 0)",
              (if .OutOfDate then "Flagged out of date" else empty end),
              "Depends: \((.Depends // []) | join("  "))"' ;;
      flatpak)
        good_app "$name" || exit 0
        timeout 8 shelly search flatpak "$name" --json --limit 10 2>/dev/null |
          jq -r --arg n "$name" 'def clean: (. // "") | tostring | gsub("[[:cntrl:]]"; " ");
            def size: if . == null then "?" elif . > 1048576 then "\((. / 1048576 | floor)) MiB" else "\((. / 1024 | floor)) KiB" end;
            [.hits[]? | select(.app_id == $n)][0] // empty
            | "Name: \(.name | clean)", "Id: \(.app_id)", "Source: Flatpak (\(.remote | clean))",
              "Developer: \(.developer_name | clean)", "Verified: \(if .verification_verified then "yes" else "no" end)",
              "Summary: \(.summary | clean)", "License: \(.project_license | clean)",
              "Download: \(.download_size | size)   Installed: \(.installed_size | size)",
              "", "Permissions:", ((.permissions // [])[] | "  " + clean)'
        flatpak info -- "$name" >/dev/null 2>&1 && echo && echo "✓ installed: $(flatpak info -- "$name" 2>/dev/null | sed -n 's/^ *Version: //p' | head -n 1)"
        exit 0 ;;
    esac
    pacman -Qq -- "$name" >/dev/null 2>&1 && echo && echo "✓ installed: $(pacman -Q -- "$name")" ;;
  activate)
    pairs "${@:2}" || { notify-send "Package search" "not a package: ${*:2}"; exit 1; }
    exec uwsm-app -- xdg-terminal-exec "$self" install "${@:2}" ;;
  install)
    pairs "${@:2}" || { echo "pkg.sh: not a list of packages: ${*:2}" >&2; exit 2; }
    if (( ${#standard[@]} )); then shelly install standard "${standard[@]}" || echo "shelly failed (exit $?)"; fi
    if (( ${#aur[@]} )); then shelly install aur "${aur[@]}" || echo "shelly failed (exit $?)"; fi
    for app in "${flatpak[@]}"; do shelly install flatpak "$app" || echo "shelly failed (exit $?)"; done
    echo; read -r -p "Press Enter to close." ;;
  *) echo "usage: pkg.sh search <words> | fonts | tools | remove | remove-fonts | remove-tools (see the top of this file)" >&2; exit 2 ;;
esac
