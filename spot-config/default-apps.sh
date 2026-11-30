#!/bin/bash
# default-apps.sh — which application opens what, in one place (menu → System →
# Default apps): a tree of the formats of default-apps.conf, folded, each opening
# to its extensions. Pick a line, then the application.
#
#   default-apps.sh          the tree
#   default-apps.sh rows     its lines: row<TAB>group<TAB>types
#
# Linux sets applications per file type, not per extension: extensions of one
# type (.jpg and .jpeg) are one line and change together. The last group holds
# every other extension the system knows.

here=$(dirname "$(readlink -f "$0")")
conf=${DEFAULT_APPS_CONF:-$here/default-apps.conf}
list=${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list

trim() { local s=$1; s=${s#"${s%%[![:space:]]*}"}; printf '%s' "${s%"${s##*[![:space:]]}"}"; }
good_type() { [[ $1 =~ ^[a-zA-Z0-9][a-zA-Z0-9.+_-]*/[a-zA-Z0-9][a-zA-Z0-9.+_-]*$ ]]; }

# formats: "name<TAB>types" of the conf, only lines that make sense
formats() {
  local name types t good
  while IFS='|' read -r name types; do
    name=$(trim "$name")
    [[ -n $name && $name != \#* ]] || continue
    good=()
    for t in $types; do good_type "$t" && good+=("$t"); done
    (( ${#good[@]} )) && printf '%s\t%s\n' "$name" "${good[*]}"
  done <"$conf"
}

# chosen: type → desktop file, as the user's own list has it. Reading it once is
# much quicker than asking xdg-mime about every type.
declare -A chosen exts names seen
read_chosen() {
  local line value section=""
  [[ -r $list ]] || return 0
  while IFS= read -r line; do
    case $line in
      \[*\]) section=$line ;;
      *=*) [[ $section == "[Default Applications]" ]] && { value=${line#*=}; chosen[${line%%=*}]=${value%%;*}; } ;;
    esac
  done <"$list"
}

app_of() { printf '%s' "${chosen[$1]:-$(xdg-mime query default "$1" 2>/dev/null)}"; }

# name_of <x.desktop>: leaves what it calls itself in $name
name_of() {
  local dir file IFS=:
  name="nothing set"
  [[ -n $1 ]] || return 0
  if [[ -z ${names[$1]:-} ]]; then
    names[$1]="${1%.desktop} (not installed)"
    for dir in ${XDG_DATA_HOME:-$HOME/.local/share} ${XDG_DATA_DIRS:-/usr/local/share:/usr/share} /var/lib/flatpak/exports/share; do
      file=$dir/applications/$1
      [[ -r $file ]] || continue
      names[$1]=$(sed -n '/^\[Desktop Entry\]/,/^\[/ s/^Name=//p' "$file" | head -n 1)
      break
    done
  fi
  name=${names[$1]}
}

# extensions: "type<TAB>.ext .ext…" from the shared MIME database. Where types
# claim one extension with the same weight (.ts, .ogg), each of them has it.
extensions() {
  local dir IFS=:
  for dir in ${XDG_DATA_HOME:-$HOME/.local/share} ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do
    [[ -r $dir/mime/globs2 ]] && cat "$dir/mime/globs2"
  done |
    awk -F: '!/^#/ && $3 ~ /^\*\.[A-Za-z0-9_+.-]+$/ {
        e = substr($3, 2); w = $1 + 0
        if (!(e in best) || w > best[e]) { best[e] = w; types[e] = " " $2 }
        else if (w == best[e] && index(types[e] " ", " " $2 " ") == 0) types[e] = types[e] " " $2
      }
      END { for (e in types) { n = split(types[e], t, " "); for (i = 1; i <= n; i++) print t[i] "\t" e } }' |
    LC_ALL=C sort -u |
    awk -F'\t' '$1 != t { if (t != "") print t "\t" s; t = $1; s = $2; next } { s = s " " $2 } END { if (t != "") print t "\t" s }'
}

# line <left> <right> <group> <types>: one line of the tree. What is picked comes
# back as the row alone, so no two rows may read the same.
line() {
  local row
  printf -v row '%-22s  %s' "$1" "$2"
  [[ -z ${seen[$row]:-} ]] || row="$row  ($4)"
  seen[$row]=1
  printf '%s\t%s\t%s\n' "$row" "$3" "$4"
}

rows() {
  local group types t n e other first
  local -A listed
  read_chosen
  while IFS=$'\t' read -r t e; do exts[$t]=$e; done < <(extensions)

  while IFS=$'\t' read -r group types; do
    n=0
    for t in $types; do listed[$t]=1; n=$((n + 1)); done
    first=$(app_of "${types%% *}")
    name_of "$first"
    if (( n > 1 )); then
      # Said when they do not agree: only your own choices are counted.
      other=0
      for t in $types; do [[ -n ${chosen[$t]:-} && ${chosen[$t]} != "$first" ]] && other=$((other + 1)); done
      line "All $group" "$name$( (( other )) && printf '  (%s differ)' "$other")" "$group" "$types"
    fi
    for t in $types; do
      name_of "$(app_of "$t")"
      line "${exts[$t]:-$t}" "$name" "$group" "$t"
    done
  done < <(formats)

  # Every other extension. Asking the system about each would take minutes, so
  # only your own choices are named.
  while IFS=$'\t' read -r e t; do
    good_type "$t" && [[ -z ${listed[$t]:-} ]] || continue
    name=""
    [[ -z ${chosen[$t]:-} ]] || name_of "${chosen[$t]}"
    line "$e" "${name:-$t}" "Other extensions" "$t"
  done < <(for t in "${!exts[@]}"; do printf '%s\t%s\n' "${exts[$t]}" "$t"; done | LC_ALL=C sort)
}

# set_for <desktop id> <type>...
set_for() {
  local id=$1
  shift
  [[ $id =~ ^[a-zA-Z0-9_][a-zA-Z0-9._+-]*$ ]] || { notify-send "Default apps" "not an application: $id"; return 0; }
  xdg-mime default "$id.desktop" "$@" || notify-send "Default apps" "could not set it"
}

case ${1:-} in
  rows) rows ;;
  "")
    last="" # the types of the line chosen before: the tree reopens there
    while true; do
      table=$(rows)
      at=""
      [[ -z $last ]] || at=$(awk -F'\t' -v t="$last" '$3 == t { print $1; exit }' <<<"$table")
      picked=$(awk -F'\t' '{ print $2 "\t" $1 }' <<<"$table" | SPOT_DEFAULT_PICK=$at spot "$here/default-apps.toml") || exit 0
      [[ -n $picked ]] || exit 0
      types=$(awk -F'\t' -v r="$picked" '$1 == r { print $3; exit }' <<<"$table")
      [[ -n $types ]] || exit 0
      last=$types
      title=$(trim "${picked:0:22}")
      # shellcheck disable=SC2086 # one argument per type
      id=$(SPOT_BACK= SPOT_TITLE=$title SPOT_MIME=${types%% *} SPOT_TARGET=. spot --back "$here/default-app-pick.toml")
      case $? in
        0) [[ -n $id ]] && set_for "$id" $types ;;
        4) ;;          # Back: to the tree
        *) exit 0 ;;
      esac
    done ;;
  *) echo "usage: default-apps.sh [rows]" >&2; exit 2 ;;
esac
