#!/bin/bash
# install.sh — wire this repo into ~/.config/, ~/.local/bin/, and system theme.
# Idempotent: existing files/dirs are timestamp-backed-up before linking.

set -e
REPO=$(dirname "$(readlink -f "$0")")
TS=$(date +%s)

source "$REPO/lib/colors.sh"
source "$REPO/lib/machine.sh"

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
for name in kitty arch-menu btop environment.d fastfetch fish hypr hyprland-preview-share-picker mako nvim swayosd uwsm waybar xdg-desktop-portal xdg-desktop-portal-termfilechooser thefuck yazi; do
  link_to "$REPO/$name" "$HOME/.config/$name"
done

# yazi plugins (pinned in yazi/package.toml; fetched into yazi/plugins, which git ignores)
if command -v ya >/dev/null 2>&1; then
  ( cd "$HOME/.config/yazi" && ya pkg install >/dev/null 2>&1 ) \
    && gray "  yazi plugins installed (ya pkg install)" \
    || gray "  ya pkg install failed (offline? run it in ~/.config/yazi)"
fi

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

# EasyEffects: presets for the speakers (output) and the microphone (input), and the
# impulse responses the convolver looks up by file name. Whole folders, so a preset
# saved in the app lands in the repo.
for d in output input irs; do
  link_to "$REPO/easyeffects/$d" "$HOME/.local/share/easyeffects/$d"
done

cyan "[3/7] Link bin/arch-* into ~/.local/bin/"
for f in "$REPO/bin"/*; do
  link_to "$f" "$HOME/.local/bin/$(basename "$f")"
done
# keybind-legend was kept in the repo for a while: its link goes once the copy is gone.
l="$HOME/.local/bin/keybind-legend"
[[ -L $l && ! -e $l && $(readlink "$l") == "$REPO/vendor/"* ]] && rm -f "$l"
rm -f "$HOME/.cache/hypr/keybind-legend.html"
# A script the repo no longer has (now a spot mod) leaves a broken link: drop it.
for l in "$HOME/.local/bin"/arch-*; do
  [[ -L $l && ! -e $l && $(readlink "$l") == "$REPO/bin/"* ]] && rm -f "$l"
done

# spot-config's styles use the theme's colour names, so one has to be in use: with
# none the menus look unstyled. A theme you chose stays.
if command -v spot >/dev/null 2>&1 && json=$(spot theme --json 2>/dev/null); then
  case $(jq -r '.current // "none"' <<<"$json" 2>/dev/null) in
    none|'') spot theme redline >/dev/null && gray "  spot theme: redline (change: spot theme <name>)" || true ;;
  esac
else
  red "  spot is missing or older than 0.26.0: upgrade it (yay -S spot-bin), its styles need it"
fi

# The bar's colours, from the spot theme in use: style.css imports what this writes.
"$HOME/.local/bin/arch-waybar-theme"

# XDG autostart overrides (uwsm runs ~/.config/autostart)
mkdir -p "$HOME/.config/autostart"
for f in "$REPO/autostart"/*.desktop; do
  link_to "$f" "$HOME/.config/autostart/$(basename "$f")"
done

# Launchers (.desktop) shipped by the repo: the spot launcher lists them.
mkdir -p "$HOME/.local/share/applications"
for f in "$REPO/applications"/*.desktop; do
  [[ -e $f ]] || continue
  link_to "$f" "$HOME/.local/share/applications/$(basename "$f")"
done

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

# Timers: the update check (feeds waybar's custom/updates module), the battery
# and temperature monitors. Link the units, reload, enable.
if [[ -d "$REPO/systemd/user" ]]; then
  for unit in "$REPO/systemd/user"/*; do
    link_to "$unit" "$HOME/.config/systemd/user/$(basename "$unit")"
  done
  # A unit the repo no longer has (arch-keybinds-cache.timer, now gone) leaves a broken
  # link, perhaps still enabled: stop and disable it, then drop the link.
  for l in "$HOME/.config/systemd/user"/*; do
    if [[ -L $l && ! -e $l && $(readlink "$l") == "$REPO/systemd/user/"* ]]; then
      # disable needs the unit's file, which is gone: drop its .wants links by hand
      systemctl --user stop "$(basename "$l")" >/dev/null 2>&1 || true
      rm -f "$HOME/.config/systemd/user"/*.wants/"$(basename "$l")"
      rm -f "$l" && gray "  $(basename "$l"): gone from the repo, removed"
    fi
  done
  rm -rf "$HOME/.cache/arch-keybinds"   # what arch-keybinds cached (it is gone)
  systemctl --user daemon-reload 2>/dev/null || true
  mkdir -p "$HOME/.cache/arch-update-check"   # the updates spot mod's grant: must exist when it starts
  timers=(arch-update-check.timer arch-temps-monitor.timer)
  if has_battery; then
    timers+=(arch-battery-monitor.timer)
  else
    gray "  no battery: arch-battery-monitor.timer left off"
  fi
  for timer in "${timers[@]}"; do
    systemctl --user enable --now "$timer" 2>/dev/null \
      && gray "  $timer enabled" \
      || gray "  $timer: enable failed (check 'systemctl --user status $timer')"
  done
fi

# The bar, the idle lock and the spot daemon start with graphical-session.target
# (uwsm): the desktop spot mod turns waybar on and off as a service. hypridle
# always runs (it locks before suspend); idle locking off is idle-inhibit.service,
# linked above and never enabled.
# Not --now: in a session that started them the old way they already run, and
# a second copy would join them; they start as services at the next login.
# arch-kwallet-pam moved from graphical-session-pre to graphical-session: drop the old
# .wants link by hand (reenable would also remove the linked unit file itself)
rm -f "$HOME/.config/systemd/user/graphical-session-pre.target.wants/arch-kwallet-pam.service"
for unit in arch-kwallet-pam.service spot.service hypridle.service waybar.service; do
  systemctl --user enable "$unit" 2>/dev/null \
    && gray "  $unit enabled (from the next login)" \
    || gray "  $unit: enable failed (check 'systemctl --user status $unit')"
done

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

# Qt / KDE theme for Dolphin, its open/save dialogs and KDE Connect: the stone
# scheme (kde/Stone.colors), breeze-dark icons, the Breeze style, the same fonts
# as GTK and kitty. Written key by key, so what KDE apps keep in kdeglobals
# themselves (file dialog settings, recent places) stays.
mkdir -p "$HOME/.local/share/color-schemes"
link_to "$REPO/kde/Stone.colors" "$HOME/.local/share/color-schemes/Stone.colors"
if command -v kwriteconfig6 >/dev/null 2>&1; then
  # Plasma reads the same file: keep the one from before the first run
  kdeglobals=${XDG_CONFIG_HOME:-$HOME/.config}/kdeglobals
  if [[ -f $kdeglobals && ! -e $kdeglobals.before-hypr-setup ]]; then
    cp -p "$kdeglobals" "$kdeglobals.before-hypr-setup"
    gray "    backup: $kdeglobals.before-hypr-setup"
  fi
  # kde_set GROUP KEY VALUE; a sub-group is written as in the file, Colors:Header][Inactive
  kde_set() {
    local args=() g
    IFS=$'\x1f' read -ra parts <<<"${1//][/$'\x1f'}"
    for g in "${parts[@]}"; do args+=(--group "$g"); done
    kwriteconfig6 --file kdeglobals "${args[@]}" --key "$2" -- "$3"
  }
  group=
  while IFS= read -r line; do
    case $line in
      '#'*|'') ;;
      '['*']')  group=${line#[}; group=${group%]} ;;
      *=*)      [[ -n $group ]] && kde_set "$group" "${line%%=*}" "${line#*=}" ;;
    esac
  done < "$REPO/kde/Stone.colors"
  # translated names of the Breeze Dark scheme written by earlier versions
  sed -i '/^Name\[[^]]*\]=/d' "${XDG_CONFIG_HOME:-$HOME/.config}/kdeglobals"
  kde_set Icons Theme breeze-dark
  kde_set KDE widgetStyle Breeze
  kde_set General font            'Adwaita Sans,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
  kde_set General menuFont        'Adwaita Sans,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
  kde_set General toolBarFont     'Adwaita Sans,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
  kde_set General smallestReadableFont 'Adwaita Sans,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
  kde_set General fixed           'CaskaydiaMono Nerd Font,11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1'
  # Dolphin's "Open Terminal Here" and every Terminal=true app it opens (nvim for
  # text files): KDE calls "<terminal> -e <cmd>" and defaults to konsole, which is
  # not installed; arch-kterm translates for xdg-terminal-exec (xdg-terminals.list).
  kde_set General TerminalApplication arch-kterm
  kde_set General TerminalService kitty.desktop
  gray "  kdeglobals: stone colours, breeze-dark icons, fonts, terminal (arch-kterm)"
else
  red "  kwriteconfig6 missing (comes with dolphin, bootstrap.sh) — Qt apps keep their default look"
fi

# Passwords: KWallet (ksecretd) is the Secret Service, for Chromium, IntelliJ, the SSH
# agent + arch-askpass, SMB, Nextcloud and the Flatpak portal. pam_kwallet5 starts and
# unlocks it at the SDDM login (hypr/autostart.lua runs pam_kwallet_init). Moving the
# secrets out of gnome-keyring is a one-time step, kde/keyring-to-kwallet.py; until
# then gnome-keyring keeps answering and KWallet only translates to it.
if command -v kwriteconfig6 >/dev/null 2>&1; then
  kwriteconfig6 --file kwalletrc --group Wallet --key "First Use" false   # no wizard
  for key in "Default Wallet" "Local Wallet"; do                          # the wizard's "__1_"
    [[ $(kreadconfig6 --file kwalletrc --group Wallet --key "$key") == __*_ ]] &&
      kwriteconfig6 --file kwalletrc --group Wallet --key "$key" --delete
  done
  ss_pid=$(busctl --user status org.freedesktop.secrets 2>/dev/null | sed -n 's/^PID=//p')
  ss_owner=$( [[ -n $ss_pid ]] && cat "/proc/$ss_pid/comm" 2>/dev/null )
  if [[ $ss_owner == ksecretd ]] || ! command -v gnome-keyring-daemon >/dev/null 2>&1; then
    kwriteconfig6 --file kwalletrc --group KSecretD --key Enabled true
    # A user D-Bus file wins over gnome-keyring's: asking for the Secret Service starts KWallet.
    mkdir -p "$HOME/.local/share/dbus-1/services"
    for f in "$REPO"/dbus-1/services/*.service; do
      link_to "$f" "$HOME/.local/share/dbus-1/services/$(basename "$f")"
    done
    gray "  KWallet holds the passwords (Secret Service: ksecretd)"
  else
    kwriteconfig6 --file kwalletrc --group KSecretD --key Enabled false
    # a KDE wallet daemon started with the other setting (it starts again on demand)
    if pgrep -u "$UID" -x ksecretd >/dev/null; then
      pkill -u "$UID" -x kwalletd6; pkill -u "$UID" -x ksecretd
    fi
    red "  passwords still in gnome-keyring: move them once with kde/keyring-to-kwallet.py (see README → Passwords)"
  fi
fi

# Saved SMB shares (yazi's ~/.config/smb-shares.conf) as Places in Dolphin: they open
# straight away, where the Network view waits ~10 s for WS-Discovery every time.
python3 -I "$REPO/kde/smb-places.py" || true

# The running session (uwsm/env sets these from the next login): the KDE platform
# theme, and the menu file behind Dolphin's "Open With" (uwsm's hyprland- has none).
systemctl --user set-environment QT_QPA_PLATFORMTHEME=kde XDG_MENU_PREFIX=arch- 2>/dev/null || true
command -v dbus-update-activation-environment >/dev/null 2>&1 &&
  dbus-update-activation-environment --systemd QT_QPA_PLATFORMTHEME=kde XDG_MENU_PREFIX=arch- 2>/dev/null || true
# KDE reads its own service cache for "Open With" and default apps, not mimeapps.list
# directly: rebuild it with the new menu prefix.
if command -v kbuildsycoca6 >/dev/null 2>&1; then
  XDG_MENU_PREFIX=arch- kbuildsycoca6 --noincremental >/dev/null 2>&1 \
    && gray "  KDE service cache rebuilt (Open With)" \
    || gray "  kbuildsycoca6 failed (harmless; Dolphin rebuilds it when it starts)"
fi
[[ -f /etc/xdg/menus/arch-applications.menu ]] ||
  red "  /etc/xdg/menus/arch-applications.menu missing (package archlinux-xdg-menu): Open With stays empty"
# Open/save dialogs moved to the KDE portal (xdg-desktop-portal/hyprland-portals.conf):
# a running portal keeps the old one until it restarts.
systemctl --user try-restart xdg-desktop-portal.service 2>/dev/null &&
  gray "  xdg-desktop-portal restarted (open/save dialogs: Dolphin's)" || true

# A default of ours, only for types you have not chosen an application for
# (menu → System → Default apps): running install.sh again keeps your choices.
unset_default() { # <desktop file> <type>...
  local app=$1 t list=${XDG_CONFIG_HOME:-$HOME/.config}/mimeapps.list types=()
  shift
  for t in "$@"; do
    awk -v t="$t" '/^\[/ { s = $0 } s == "[Default Applications]" && index($0, t "=") == 1 { found = 1 } END { exit !found }' "$list" 2>/dev/null ||
      types+=("$t")
  done
  (( ${#types[@]} == 0 )) || xdg-mime default "$app" "${types[@]}"
}

# Route folders / documents / images at Dolphin, Okular and Gwenview
if command -v xdg-mime >/dev/null 2>&1; then
  # zathura and swayimg were the setup's viewers until Okular and Gwenview, not your
  # choice: drop them, so the gaps below are filled with the new ones
  if [[ -f $HOME/.config/mimeapps.list ]]; then
    sed -i -E '/=(org\.pwmt\.zathura|swayimg)\.desktop;?$/d' "$HOME/.config/mimeapps.list"
  fi
  # Folders: Dolphin, also where yazi was the default (yazi was the setup's choice
  # until Dolphin came back, not yours); another app you picked stays.
  if [[ -f /usr/share/applications/org.kde.dolphin.desktop ]]; then
    [[ $(xdg-mime query default inode/directory 2>/dev/null) == yazi.desktop ]] &&
      xdg-mime default org.kde.dolphin.desktop inode/directory
    unset_default org.kde.dolphin.desktop inode/directory || true
  else
    unset_default yazi.desktop inode/directory || true
  fi
  unset_default okularApplication_pdf.desktop application/pdf || true
  unset_default okularApplication_epub.desktop application/epub+zip || true
  unset_default org.kde.gwenview.desktop \
    image/png image/jpeg image/gif image/webp image/bmp image/tiff image/x-xpixmap \
    image/svg+xml image/avif image/heif image/jxl || true
  gray "  default apps → Dolphin / Okular / Gwenview (where none was chosen)"

  # Spreadsheets / office docs → OnlyOffice (else Krita hijacks text/csv, etc.)
  # Flatpak build preferred; the native onlyoffice-bin entry is the fallback.
  onlyoffice=
  for id in org.onlyoffice.desktopeditors onlyoffice-desktopeditors; do
    for dir in /var/lib/flatpak/exports/share/applications "$HOME/.local/share/flatpak/exports/share/applications" /usr/share/applications; do
      [[ -f $dir/$id.desktop ]] && { onlyoffice=$id.desktop; break 2; }
    done
  done
  if [[ -n $onlyoffice ]]; then
    unset_default "$onlyoffice" \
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
    gray "  office docs / csv → onlyoffice (where none was chosen)"
  fi
fi

# Lock-screen picture (hyprlock reads ~/.cache/arch-wallpaper/lock.jpg)
"$REPO/bin/arch-wallpaper" lock-sync && gray "  lock screen picture ready"

cyan "[6/7] Install SDDM stone theme (login screen)"
SDDM_INSTALLER=$REPO/sddm-theme-stone/install.sh
if dm=$(other_login_manager); then
  gray "  login manager is $dm: left alone"
elif [[ -x $SDDM_INSTALLER ]]; then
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
if secure_boot; then
  gray "  Secure Boot is on: skipped (it would rebuild the initramfs)"
elif [[ -x $PLYMOUTH_INSTALLER ]]; then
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
mkdir -p "$HOME/.local/state/hypr-display"   # the display spot mod's grant: must exist when it starts
mkdir -p "$HOME/.cache/spot-vpn"             # the vpn spot mod's grants: must exist when it starts
mkdir -p "$HOME/.cache/yay"                  # the cache spot mod's grants: must exist when it starts

# The same for the setup itself (setup.toml): until it is approved, no menu or launcher opens.
if command -v spot >/dev/null 2>&1 &&
   spot configs "$REPO" 2>/dev/null | head -n 1 | grep -q "will not open"; then
  red "spot will not open the menus and the launcher until you approve this setup:  spot configs allow"
fi
mods_notice
