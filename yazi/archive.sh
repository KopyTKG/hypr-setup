#!/bin/bash
# archive.sh — archives in yazi.
#
#   archive.sh open <archive>        walk around inside it (ratarmount, read-only)
#   archive.sh extract <archive>...  each into a folder of its own name
#   archive.sh create <file>...      ask for format, name and password
#   archive.sh close                 unmount the archives opened earlier
#
# Passwords are typed into the tool that needs them, never put on a command
# line, where every process could read them. ratarmount only takes one from a
# file: it is written for the moment of mounting, readable by you alone.

mounts=${XDG_RUNTIME_DIR:-/tmp/archive-$UID}/yazi-archive

say() { printf '%s\n' "$*" >&2; }
hold() { read -r -p "[Enter]"; }
fail() { say "$*"; hold; exit 1; }
ask() { local answer; read -r -p "$1 " answer; printf '%s' "$answer"; }

kind() {
  case ${1,,} in
    *.tar | *.tar.* | *.tgz | *.tbz | *.tbz2 | *.txz | *.tzst) echo tar ;;
    *.zip | *.jar | *.cbz) echo zip ;;
    *.rar | *.cbr) echo rar ;;
    *.7z) echo 7z ;;
    *.iso) echo iso ;;
    *) echo other ;;
  esac
}

# stem <path>: its name without the archive endings
stem() {
  local n=${1##*/}
  case ${n,,} in
    *.tar.*) n=${n%.*}; n=${n%.*} ;;
    *) n=${n%.*} ;;
  esac
  printf '%s' "${n:-archive}"
}

# free_name <path>: itself, or with -2, -3… when something is there
free_name() {
  local base=$1 try=$1 i=2
  while [[ -e $try || -L $try ]]; do try=$base-$i; i=$((i + 1)); done
  printf '%s' "$try"
}

# encrypted <archive>: does reading it need a password (zip, rar, 7z)
encrypted() {
  local out
  out=$(7z l -slt -p- -- "$1" 2>&1) || { grep -qi 'password\|encrypted' <<<"$out"; return; }
  grep -q '^Encrypted = +' <<<"$out"
}

extract_one() {
  local file=$1 dir ok=0
  [[ -f $file ]] || { say "not a file: $file"; return 1; }
  dir=$(free_name "$(dirname -- "$file")/$(stem "$file")")
  mkdir -- "$dir" || return 1
  say "$file -> $dir/"
  case $(kind "$file") in
    tar) tar -xf "$file" -C "$dir" && ok=1 ;;
    zip | rar | 7z | iso) 7z x -o"$dir" -- "$file" && ok=1 ;;   # asks for a password itself
    *) ouch decompress --yes --dir "$dir" -- "$file" && ok=1 ;;
  esac
  if (( ! ok )); then
    # Nothing worth keeping is left of a wrong password: empty files at most.
    find "$dir" -type f -empty -delete 2>/dev/null
    find "$dir" -depth -type d -empty -delete 2>/dev/null
    say "could not extract $file"
    return 1
  fi
}

browse() {
  local file=$1 dir pass="" args=() what
  [[ -f $file ]] || fail "not a file: $file"
  file=$(readlink -f -- "$file")
  what=$(kind "$file")
  if ! command -v ratarmount >/dev/null 2>&1; then
    say "Looking inside needs ratarmount:  shelly install standard ratarmount"
    [[ $(ask "Extract it instead? [y/N]") == [yY] ]] && { extract_one "$file" || hold; }
    return
  fi
  mkdir -p -m 700 -- "$mounts" || fail "cannot make $mounts"
  dir=$mounts/$(stem "$file").$(stat -c '%d-%i-%Y' -- "$file")
  if ! mountpoint -q -- "$dir"; then
    mkdir -p -- "$dir" || fail "cannot make $dir"
    if [[ $what =~ ^(zip|rar|7z)$ ]] && encrypted "$file"; then
      if [[ $what == 7z ]]; then
        rmdir -- "$dir"
        say "An encrypted 7z cannot be looked into, only extracted."
        [[ $(ask "Extract it? [y/N]") == [yY] ]] && { extract_one "$file" || hold; }
        return
      fi
      read -r -s -p "Password: " REPLY; echo
      pass=$(mktemp -p "$mounts" .pw.XXXXXX) || fail "cannot store the password"
      trap 'rm -f -- "$pass"' EXIT
      printf '%s\n' "$REPLY" >"$pass"
      REPLY=""
      args=(--password-file "$pass")
    fi
    say "Opening ${file##*/}…"
    ratarmount "${args[@]}" "$file" "$dir" >/dev/null 2>"$mounts/.last-error" || { rmdir -- "$dir" 2>/dev/null; fail "could not open it: $(tail -n 3 "$mounts/.last-error")"; }
    [[ -z $pass ]] || rm -f -- "$pass"
    # A wrong password mounts too, and shows nothing readable.
    if [[ -n $pass ]] && ! find "$dir" -type f -print -quit | xargs -r -d '\n' head -c 1 -- >/dev/null 2>&1; then
      fusermount3 -u -- "$dir" 2>/dev/null; rmdir -- "$dir" 2>/dev/null
      fail "wrong password?"
    fi
  fi
  ya emit cd "$dir"
}

close_all() {
  local dir n=0
  for dir in "$mounts"/*; do
    [[ -d $dir ]] || continue
    mountpoint -q -- "$dir" && { fusermount3 -u -- "$dir" 2>/dev/null || continue; n=$((n + 1)); }
    rmdir -- "$dir" 2>/dev/null
  done
  say "closed $n archive(s)"
}

create() {
  (( $# )) || fail "nothing selected"
  local format name out password="" parent first=$1 f
  local -a files=()
  parent=$(dirname -- "$first")
  for f; do
    [[ -e $f || -L $f ]] || fail "not there: $f"
    # Names as seen from their folder, and never read as options.
    if [[ $(dirname -- "$f") == "$parent" ]]; then files+=("./${f##*/}"); else files+=("$(readlink -f -- "$f")"); fi
  done
  cat <<'MENU'
Format:
  1) zip        opens anywhere; password possible
  2) 7z         small; password possible, can hide the file names
  3) tar.zst    fast and small
  4) tar.gz     opens on any Unix
  5) tar.xz     smallest, slow
  6) tar.bz2
  7) tar        not compressed
MENU
  case $(ask "Which [1]?") in
    "" | 1) format=zip ;; 2) format=7z ;; 3) format=tar.zst ;; 4) format=tar.gz ;;
    5) format=tar.xz ;; 6) format=tar.bz2 ;; 7) format=tar ;;
    *) fail "no such format" ;;
  esac
  name=$(stem "$first"); [[ -d $first ]] && name=${first##*/}
  (( $# > 1 )) && name=${parent##*/}
  local typed
  typed=$(ask "Name [$name]:")
  name=${typed:-$name}
  [[ $name != */* && $name != -* ]] || fail "a name, not a path or an option"
  name=${name%."$format"}
  out=$parent/$name.$format
  [[ ! -e $out ]] || fail "$out exists already"
  if [[ $format == zip || $format == 7z ]]; then
    [[ $(ask "Protect with a password? [y/N]") == [yY] ]] && password=1
  fi
  out=$(readlink -f -- "$parent")/$name.$format
  (
    cd -- "$parent" || exit 1
    case $format in
      zip) 7z a -tzip ${password:+-mem=AES256 -p} "$out" -- "${files[@]}" ;;
      7z) 7z a -t7z ${password:+-mhe=on -p} "$out" -- "${files[@]}" ;;
      *) tar -caf "$out" -- "${files[@]}" ;;
    esac
  ) || { rm -f -- "$out"; fail "could not create $out"; }
  # 7z asks for a new password once: a typo there would lock the files away.
  if [[ -n $password ]]; then
    say "Type the password once more, to check it."
    7z t -- "$out" || { rm -f -- "$out"; fail "the two did not match: nothing was made"; }
  fi
  say "made $out ($(du -h -- "$out" | cut -f1))"
  sleep 1
}

case ${1:-} in
  open) browse "${2:?}" ;;
  extract)
    shift; (( $# )) || exit 2
    bad=0
    for f; do extract_one "$f" || bad=1; done
    (( bad )) && hold ;;
  create) shift; create "$@" ;;
  close) close_all ;;
  *) echo "usage: archive.sh open|extract|create|close (see the top of this file)" >&2; exit 2 ;;
esac
