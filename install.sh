#!/bin/bash
# install.sh — wire this repo into ~/.config/, ~/.local/bin/, and system theme.
# Idempotent: existing files/dirs are timestamp-backed-up before linking.

set -e
REPO=$(dirname "$(readlink -f "$0")")
TS=$(date +%s)

source "$REPO/lib/colors.sh"

link_to() {
  local src=$1 dst=$2
  mkdir -p "$(dirname "$dst")"
  if [[ -L $dst && "$(readlink -f "$dst")" == "$(readlink -f "$src")" ]]; then
    gray "  ✓ $dst (already linked)"
    return
  fi
  if [[ -e $dst || -L $dst ]]; then
    mv "$dst" "$dst.bak.$TS"
    gray "    backup: $dst → $dst.bak.$TS"
  fi
  ln -s "$src" "$dst"
  green "  → $dst"
}

cyan "[1/7] Link config dirs into ~/.config/"
for name in kitty arch-menu btop environment.d fastfetch fish hypr mako nvim swayosd waybar xdg-desktop-portal xdg-desktop-portal-termfilechooser yazi; do
  link_to "$REPO/$name" "$HOME/.config/$name"
done

# yazi plugins (pinned in yazi/package.toml; fetched into yazi/plugins, which git ignores)
if command -v ya >/dev/null 2>&1; then
  ( cd "$HOME/.config/yazi" && ya pkg install >/dev/null 2>&1 ) \
    && gray "  yazi plugins installed (ya pkg install)" \
    || gray "  ya pkg install failed (offline? run it in ~/.config/yazi)"
fi

# Alacritty, walker and elephant are gone (kitty and spot replaced them): drop their
# config links if they still point into this repo.
for old in alacritty walker elephant; do
  if [[ -L $HOME/.config/$old && $(readlink "$HOME/.config/$old") == "$REPO/$old" ]]; then
    rm "$HOME/.config/$old" && gray "  removed the old ~/.config/$old link"
  fi
done

cyan "[2/7] Link standalone config files"
link_to "$REPO/spot-config"                  "$HOME/.config/spot"

# Chromium needs the full path of the extension, so this one is written, not
# linked: @REPO@ becomes wherever this repo is. Run again after editing it.
write_chromium_flags() {
  local src=$REPO/chromium/chromium-flags.conf dst=$HOME/.config/chromium-flags.conf text
  text=$(<"$src"); text=${text//@REPO@/"$REPO"}
  if [[ ! -L $dst && -f $dst && $(<"$dst") == "$text" ]]; then
    gray "  ✓ $dst (already written)"
    return
  fi
  if [[ -L $dst && $(readlink "$dst") == "$src" ]]; then
    rm "$dst"                       # the link of earlier versions: never write through it
  elif [[ -e $dst || -L $dst ]]; then
    mv "$dst" "$dst.bak.$TS"
    gray "    backup: $dst → $dst.bak.$TS"
  fi
  mkdir -p "$(dirname "$dst")"
  printf '%s\n' "$text" > "$dst"
  green "  → $dst"
}
write_chromium_flags
link_to "$REPO/bash/.bashrc"   "$HOME/.bashrc"
link_to "$REPO/starship.toml"  "$HOME/.config/starship.toml"
link_to "$REPO/xdg-terminals.list" "$HOME/.config/xdg-terminals.list"   # which terminal xdg-terminal-exec uses

cyan "[3/7] Link bin/arch-* into ~/.local/bin/"
for f in "$REPO/bin"/*; do
  link_to "$f" "$HOME/.local/bin/$(basename "$f")"
done

# Launchers (.desktop) shipped by the repo: the spot launcher lists them.
mkdir -p "$HOME/.local/share/applications"
for f in "$REPO/applications"/*.desktop; do
  [[ -e $f ]] || continue
  link_to "$f" "$HOME/.local/share/applications/$(basename "$f")"
done

# Omarchy leftovers in ~/.local/share/applications:
# - "Disk Usage.desktop" ran `dust -r` in a fake TUI.float terminal (xdg-terminal-exec
#   ignores that class); applications/arch-disk.desktop replaces it. Only the
#   Omarchy one is moved aside, identified by its command.
legacy="$HOME/.local/share/applications/Disk Usage.desktop"
if [[ -f $legacy && ! -L $legacy ]] && grep -q 'dust -r' "$legacy" && grep -q 'TUI\.float' "$legacy"; then
  mv "$legacy" "$legacy.bak.$TS"
  gray "    old Disk Usage launcher → $legacy.bak.$TS"
fi
# - web apps that still call omarchy-launch-webapp (it only resolves while
#   ~/.local/share/omarchy/bin is on PATH) -> arch-launch-webapp. Idempotent.
"$REPO/bin/arch-webapp-migrate" || red "  (webapp launcher migration failed; run arch-webapp-migrate by hand)"

# spot itself is the spot-bin AUR package (installed by bootstrap.sh); only its
# config is linked above.
if ! command -v spot >/dev/null 2>&1; then
  red "    spot not installed — yay -S spot-bin (bootstrap.sh does this)"
fi

cyan "[4/7] Apply system-wide browser theme policy"
if [[ -x "$REPO/bin/arch-apply-browser-theme" ]]; then
  "$REPO/bin/arch-apply-browser-theme" || red "  (browser theme policy: skipped, manual run may be needed)"
fi

cyan "[5/7] Apply systemd user env + gsettings"
# Push FZF_DEFAULT_OPTS into the live systemd user session
if [[ -f "$HOME/.config/environment.d/fzf.conf" ]]; then
  line=$(head -1 "$HOME/.config/environment.d/fzf.conf")
  val="${line#FZF_DEFAULT_OPTS=}"
  systemctl --user set-environment "FZF_DEFAULT_OPTS=$val" || true
  gray "  systemd FZF_DEFAULT_OPTS set"
fi

# Enable gcr-ssh-agent socket (lazy-activated; provides SSH_AUTH_SOCK at
# $XDG_RUNTIME_DIR/gcr/ssh). environment.d/ssh-agent.conf points SSH_AUTH_SOCK
# and SSH_ASKPASS at this socket + the TUI arch-askpass.
if systemctl --user list-unit-files gcr-ssh-agent.socket >/dev/null 2>&1; then
  systemctl --user enable --now gcr-ssh-agent.socket 2>/dev/null \
    && gray "  gcr-ssh-agent.socket enabled" \
    || gray "  gcr-ssh-agent.socket: already enabled or failed (check 'systemctl --user status gcr-ssh-agent.socket')"
fi

# Update-check timer (feeds waybar's custom/updates module): link the units,
# reload, and enable the timer so it fires on boot + every 30 min.
if [[ -d "$REPO/systemd/user" ]]; then
  for unit in "$REPO/systemd/user"/*; do
    link_to "$unit" "$HOME/.config/systemd/user/$(basename "$unit")"
  done
  systemctl --user daemon-reload 2>/dev/null || true
  systemctl --user enable --now arch-update-check.timer 2>/dev/null \
    && gray "  arch-update-check.timer enabled" \
    || gray "  arch-update-check.timer: enable failed (check 'systemctl --user status arch-update-check.timer')"
fi

# GTK / libadwaita theme
gsettings set org.gnome.desktop.interface color-scheme 'prefer-dark'  || true
gsettings set org.gnome.desktop.interface accent-color 'slate'         || true
gsettings set org.gnome.desktop.interface icon-theme 'Adwaita'         || true
gsettings set org.gnome.desktop.interface cursor-theme 'Adwaita'       || true
gsettings set org.gnome.desktop.interface gtk-theme 'Adwaita-dark'     || true
gray "  gsettings applied (color-scheme=prefer-dark, accent=slate, icons/cursor=Adwaita)"

# GTK 3 & 4 settings.ini (not in repo — written in place)
for ver in 3.0 4.0; do
  d=$HOME/.config/gtk-$ver
  mkdir -p "$d"
  cat > "$d/settings.ini" <<EOF
[Settings]
gtk-application-prefer-dark-theme=1
gtk-theme-name=Adwaita-dark
gtk-icon-theme-name=Adwaita
gtk-cursor-theme-name=Adwaita
EOF
done
gray "  gtk-3.0 + gtk-4.0 settings.ini written"

# Route folders / PDFs / images at yazi, zathura and swayimg
if command -v xdg-mime >/dev/null 2>&1; then
  xdg-mime default yazi.desktop inode/directory || true
  xdg-mime default org.pwmt.zathura.desktop application/pdf application/epub+zip || true
  xdg-mime default swayimg.desktop \
    image/png image/jpeg image/gif image/webp image/bmp image/tiff image/x-xpixmap || true
  # drop leftovers that point at removed KDE apps
  if [[ -f $HOME/.config/mimeapps.list ]]; then
    sed -i -E '/org\.kde\.(dolphin|okular|gwenview|ark|kcalc)/d' "$HOME/.config/mimeapps.list"
  fi
  gray "  default apps → yazi / zathura / swayimg"

  # Spreadsheets / office docs → OnlyOffice (else Krita hijacks text/csv, etc.)
  # Flatpak build preferred; the native onlyoffice-bin entry is the fallback.
  onlyoffice=
  for id in org.onlyoffice.desktopeditors onlyoffice-desktopeditors; do
    for dir in /var/lib/flatpak/exports/share/applications "$HOME/.local/share/flatpak/exports/share/applications" /usr/share/applications; do
      [[ -f $dir/$id.desktop ]] && { onlyoffice=$id.desktop; break 2; }
    done
  done
  if [[ -n $onlyoffice ]]; then
    xdg-mime default "$onlyoffice" \
      text/csv application/csv text/comma-separated-values \
      application/vnd.oasis.opendocument.spreadsheet \
      application/vnd.openxmlformats-officedocument.spreadsheetml.sheet \
      application/vnd.ms-excel \
      application/vnd.oasis.opendocument.text \
      application/vnd.openxmlformats-officedocument.wordprocessingml.document \
      application/msword \
      application/vnd.oasis.opendocument.presentation \
      application/vnd.openxmlformats-officedocument.presentationml.presentation \
      application/vnd.ms-powerpoint || true
    gray "  office docs / csv → onlyoffice"
  fi
fi

# Lock-screen picture (hyprlock reads ~/.cache/arch-wallpaper/lock.jpg)
"$REPO/bin/arch-wallpaper" lock-sync && gray "  lock screen picture ready"

cyan "[6/7] Install SDDM stone theme (login screen)"
SDDM_INSTALLER=$REPO/sddm-theme-stone/install.sh
if [[ -x $SDDM_INSTALLER ]]; then
  if sudo -n true 2>/dev/null || [[ -t 0 ]]; then
    sudo bash "$SDDM_INSTALLER" || red "  SDDM theme install failed (run manually: sudo bash $SDDM_INSTALLER)"
  else
    red "  Skipping — needs sudo. Run manually:  sudo bash $SDDM_INSTALLER"
  fi
else
  red "  sddm-theme-stone/install.sh missing"
fi

cyan "[7/7] Install Arch Stone Plymouth theme (boot/shutdown splash)"
PLYMOUTH_INSTALLER=$REPO/plymouth-theme-arch-stone/install.sh
if [[ -x $PLYMOUTH_INSTALLER ]]; then
  if sudo -n true 2>/dev/null || [[ -t 0 ]]; then
    sudo bash "$PLYMOUTH_INSTALLER" || red "  Plymouth theme install failed (run manually: sudo bash $PLYMOUTH_INSTALLER)"
  else
    red "  Skipping — needs sudo. Run manually:  sudo bash $PLYMOUTH_INSTALLER"
  fi
fi

green "done. Restart waybar / chromium / running terminals to pick up everything."
green "      Reboot to see new SDDM login + Plymouth boot splash."

# spot mods run only once approved, on each machine, by you at a terminal. This
# only tells you which ones are waiting; it never approves anything. Last, so that
# it is not lost above the rest.
mods_notice() {
  command -v spot >/dev/null 2>&1 || return 0
  local names list name waiting=()
  names=$(python3 -I -c 'import sys, tomllib; print(*tomllib.load(open(sys.argv[1], "rb")).get("mods", []), sep="\n")' \
    "$REPO/spot-config/mods.toml" 2>/dev/null) || { red "spot mods: could not read spot-config/mods.toml"; return 0; }
  # Parsers that dialogs and menus use directly need approving too.
  names+=" $(sed -n 's/^parse *= *"\([a-z0-9_-]*\)".*/\1/p' "$REPO"/spot-config/*.toml 2>/dev/null)"
  names=$(printf '%s\n' $names | sort -u)
  list=$(spot mods 2>/dev/null) || list=
  for name in $names; do
    grep -Eq "^$name +(provider|parser) +approved [0-9]" <<<"$list" || waiting+=("$name")
  done
  (( ${#waiting[@]} )) || return 0
  red "spot mods waiting for your approval (until then bar modules and menu pages that use them are empty):"
  for name in "${waiting[@]}"; do red "      spot mods allow $name"; done
  red "      then restart waybar. 'spot mods' shows their state."
}
mods_notice
