#!/bin/bash
# bootstrap.sh — plain headless Arch (post-pacstrap, no DM/audio/Wayland) → full desktop.
#
# Phases:
#   [0/6] sudo check + keepalive
#   [1/6] yay (AUR helper)
#   [2/6] pacman -S the extra/multilib stack (Hyprland, audio, Wayland, dev tools)
#   [3/6] yay -S the AUR / chaotic-aur bits (spot, keycap, mpvpaper, AUR-only TUIs)
#   [4/6] GPU drivers (interactive — gum choose AMD/Intel/Nvidia/skip)
#   [5/6] Enable + configure system services (sddm, bluetooth, iwd, resolved)
#   [6/6] Hand off to ./install.sh (symlink configs, enable gcr-ssh-agent, …)
#
# Idempotent: pacman/yay run with --needed; service is-enabled checks;
# config files only written when missing.
# Run as your normal user (NOT root). sudo is called where required.

set -e
REPO=$(dirname "$(readlink -f "$0")")

source "$REPO/lib/colors.sh"
source "$REPO/lib/machine.sh"

if [[ $EUID -eq 0 ]]; then
  red "Don't run as root. yay refuses, and install.sh expects to write into \$HOME."
  red "Run as your normal user: bash $0"
  exit 1
fi

if ! command -v pacman >/dev/null; then
  red "pacman not found — this script is Arch-only."
  exit 1
fi

cyan "[0/6] sudo check"
sudo -v
( while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done ) 2>/dev/null &
SUDO_KEEPALIVE_PID=$!
trap 'kill $SUDO_KEEPALIVE_PID 2>/dev/null || true' EXIT

# Secure Boot: what is unsigned before anything is installed, to compare at the end.
unsigned_before=
if uses_sbctl; then unsigned_before=$(unsigned_boot_files); fi

# ============================================================================
# [1/6] yay
# ============================================================================
cyan "[1/6] yay"
if command -v yay >/dev/null; then
  gray "  ✓ yay already installed ($(yay --version | head -1))"
else
  gray "  installing base-devel + git, then building yay-bin from AUR"
  sudo pacman -S --needed --noconfirm base-devel git
  tmp=$(mktemp -d)
  git clone https://aur.archlinux.org/yay-bin.git "$tmp/yay-bin"
  ( cd "$tmp/yay-bin" && makepkg -si --noconfirm )
  rm -rf "$tmp"
  green "  → yay installed"
fi

# ============================================================================
# [2/6] pacman packages
# ============================================================================
cyan "[2/6] pacman -S --needed (extra/multilib)"
PACMAN_PKGS=(
  # Hyprland session
  hyprland hypridle hyprlock hyprpicker hyprshot hyprsunset uwsm
  xdg-desktop-portal-hyprland sddm hyprpolkitagent plymouth
  # bar / launcher / notifications
  waybar mako swaybg swayosd
  # terminal & CLI (xdg-terminal-exec is AUR-only as -git, installed below)
  kitty cliphist unicode-emoji fzf gum jq python neovim fastfetch starship trash-cli
  # fish helpers: frecency cd, per-project env, searchable history
  zoxide direnv atuin
  # `fuck` corrects the last command (fish/config.fish)
  thefuck
  # disk usage: gdu = the explorer (System -> Disk), dust = the biggest folders in a terminal
  gdu dust
  # fish is the login shell (config in fish/); bash kept as fallback
  fish bash-completion
  # tray TUIs (bluetui/impala/wiremix/jolt moved out of AUR — they're in extra now)
  btop yazi libnotify brightnessctl fcitx5 bluetui impala wiremix jolt s-tui
  # audio (pipewire stack — wireplumber is REQUIRED on modern Arch)
  pipewire pipewire-alsa pipewire-pulse wireplumber
  # the Spotify widget (spot-config/player.toml): song and controls, sound wave
  playerctl cava
  # EasyEffects (equalizer and effects on the whole output) + the plugins behind its effects, which are
  # only optional dependencies: lsp = equalizer, compressor, delay, loudness; calf = limiter, exciter,
  # bass enhancer; mda = bass loudness; x42 = autotune; zam = maximizer
  easyeffects lsp-plugins-lv2 calf mda.lv2 x42-plugins-lv2 zam-plugins-lv2
  # patchbay: see and draw the connections between apps, effects and devices
  qpwgraph
  # streaming and recording; its browser source (alerts, overlays) comes with it
  obs-studio
  # wayland fallbacks for Qt + X11 apps
  qt6-wayland xorg-xwayland
  # bluetooth + wifi backends
  bluez bluez-utils iwd
  # firewall (System -> Firewall; installed, not switched on) and power profiles (Power menu)
  ufw power-profiles-daemon
  # the launcher's "=" calculator (qalc), video player, zip files
  libqalculate mpv unzip
  # fonts
  ttf-cascadia-mono-nerd
  # git / net basics
  git openssh curl tar wl-clipboard
  # passwords: KWallet (ksecretd) unlocked at login by kwallet-pam · libsecret (secret-tool) · gcr-4 (SSH agent)
  kwallet kwallet-pam libsecret gcr-4
  # FIDO2 security keys (browser, ed25519-sk SSH, pam-u2f); set up with arch-fido
  libfido2 pam-u2f
  # shell QoL (referenced by .bashrc)
  lazygit eza bat fd ripgrep git-delta tree net-tools lsof
  # dev toolchains
  jdk-openjdk kotlin maven gradle texlive-meta bun go
  # default-keybind apps
  chromium
  # Flatpak apps (installed after the AUR step)
  flatpak
  # viewers, KDE like Dolphin (the stone colours from kdeglobals): documents (PDF, EPUB, DjVu,
  # comics) in okular, images in gwenview; archives in ark (below) or the `extract` fish function
  okular gwenview
  qrencode                       # spot-config/qr.toml
  # Dolphin (folders, SUPER+F; open/save dialogs through the KDE portal) and what it needs outside Plasma:
  # kio-extras = previews and sftp/smb; thumbnailers for images, PDFs, video; kimageformats = webp/avif/psd;
  # kio-admin = "Open as Administrator"; ark = Extract and Compress in the right-click menu;
  # archlinux-xdg-menu = the application tree behind "Open With";
  # breeze + plasma-integration = the style and the Qt platform theme that reads the colours in kdeglobals
  dolphin kio-extras kdegraphics-thumbnailers ffmpegthumbs kimageformats kio-admin ark archlinux-xdg-menu
  xdg-desktop-portal-kde breeze breeze-icons plasma-integration
  # ark's formats beyond zip/tar (libarchive): RAR (unrar, unarchiver), ARJ, LRZ, LZO; 7Z is 7zip (yazi's line)
  unrar unarchiver arj lrzip lzop
  # konsole: only for Dolphin's F4 terminal panel (its part); "Open Terminal Here" stays kitty (arch-kterm)
  konsole
  # FTP / SFTP client
  filezilla
  kdeconnect sshfs               # spot-config/phone.toml (sshfs: browse the phone's files)
  avahi nss-mdns                 # .local names (NAS, printers) and finding SMB servers; nsswitch set in [5/6]
  # yazi power-ups: image/PDF/video previews (kitty graphics protocol + chafa fallback + ffmpegthumbnailer + poppler),
  # archives (ouch, 7zip), Markdown/media info previews, drag & drop out of yazi (ripdrag, AUR: below)
  chafa ffmpegthumbnailer ouch 7zip ratarmount gvfs gvfs-smb python-gobject glow mediainfo perl-image-exiftool
  # installer/migrator helpers
  mise snapper
  # auto-mount + user dirs + manuals + pacman QoL + hw inspect
  udisks2 xdg-user-dirs man-db man-pages pacman-contrib pciutils usbutils
)
# LTS kernel, in addition to the one installed. Not under Secure Boot (it would need
# signing), nor where there is an LTS kernel already (linux-cachyos-lts).
if secure_boot; then
  gray "  Secure Boot is on: no extra kernel"
elif pacman -Qq | grep -E '^linux-.*lts$' | grep -qvx linux-lts; then
  gray "  an LTS kernel is already installed"
else
  PACMAN_PKGS+=(linux-lts linux-lts-headers)
fi
sudo pacman -S --needed --noconfirm "${PACMAN_PKGS[@]}"

# ============================================================================
# [3/6] AUR packages
# ============================================================================
cyan "[3/6] yay -S --needed (AUR / chaotic-aur)"
# xdg-terminal-exec is AUR-only-as-git (no stable release exists).
AUR_PKGS=(
  xdg-terminal-exec-git
  # animated wallpaper (video loop under the windows; see bin/arch-wallpaper)
  mpvpaper
  # file open/save dialogs in yazi (portal backend)
  xdg-desktop-portal-termfilechooser
  # spot: TOML+CSS layer-shell dialog runtime (prebuilt release; spot-git builds from head)
  spot-bin
  # keybinds drawn on a keyboard (SUPER+F1)
  keycap-bin
  # drag & drop out of yazi (prebuilt where chaotic-aur is set up, built from the AUR elsewhere)
  ripdrag
  # OBS source per application (game, voice chat, music), relinked when it restarts
  obs-pipewire-audio-capture
  # package installs and removals (menu -> Packages, the `update` command)
  shelly
)
# screen sharing's window picker (hypr/xdph.conf); skipped if any build of it is there
command -v hyprland-preview-share-picker >/dev/null || AUR_PKGS+=(hyprland-preview-share-picker-git)
yay -S --needed --noconfirm "${AUR_PKGS[@]}"

# Flatpak apps, from Flathub
sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
sudo flatpak install -y --noninteractive --or-update flathub com.bitwarden.desktop

# ============================================================================
# [4/6] GPU drivers (interactive)
# ============================================================================
cyan "[4/6] GPU drivers"
detected=$(lspci -nn 2>/dev/null | grep -Ei 'vga|3d|display' || true)
if [[ -n $detected ]]; then
  gray "  Detected:"
  while IFS= read -r line; do gray "    $line"; done <<< "$detected"
else
  gray "  lspci returned no GPU lines (running in a VM?)"
fi

# Only offer drivers for hardware lspci actually found (vendor ids: 1002 AMD,
# 8086 Intel, 10de NVIDIA) and pre-select the first match, so a stray Enter
# can't install the wrong stack. No GPU lines at all (VM) → offer everything.
opts=()
want_amd=0 want_intel=0 want_nvidia=0
[[ $detected == *"[1002:"* ]] && want_amd=1
[[ $detected == *"[8086:"* ]] && want_intel=1
[[ $detected == *"[10de:"* ]] && want_nvidia=1
if (( !want_amd && !want_intel && !want_nvidia )); then
  want_amd=1 want_intel=1 want_nvidia=1
fi
(( want_amd ))    && opts+=("AMD            (vulkan-radeon + lib32 + mesa-utils)")
(( want_intel ))  && opts+=("Intel          (vulkan-intel + intel-media-driver)")
(( want_nvidia )) && opts+=("Nvidia open    (nvidia-open + nvidia-utils)" \
                            "Nvidia closed  (nvidia + nvidia-utils)")
opts+=("Skip")

gpu_pick=$(gum choose --header="Which GPU drivers? (detected hardware only)" \
  --selected="${opts[0]}" "${opts[@]}" 2>/dev/null) || gpu_pick=""

case "$gpu_pick" in
  AMD*)
    sudo pacman -S --needed --noconfirm \
      vulkan-radeon lib32-vulkan-radeon mesa-utils libva-mesa-driver
    ;;
  Intel*)
    sudo pacman -S --needed --noconfirm \
      vulkan-intel lib32-vulkan-intel intel-media-driver mesa-utils
    ;;
  "Nvidia open"*)
    sudo pacman -S --needed --noconfirm \
      nvidia-open nvidia-utils lib32-nvidia-utils nvidia-settings
    red "  ! Nvidia + Wayland is fiddly. Check /etc/modprobe.d/ + Hyprland env after reboot."
    ;;
  "Nvidia closed"*)
    sudo pacman -S --needed --noconfirm \
      nvidia nvidia-utils lib32-nvidia-utils nvidia-settings
    red "  ! Nvidia + Wayland is fiddly. Check /etc/modprobe.d/ + Hyprland env after reboot."
    ;;
  *)
    gray "  skipped — no GPU packages installed"
    ;;
esac

# Which monitor is the main one, resolution, refresh rate, scale and place. Asked once,
# and only on a machine without a laptop panel.
cyan "      Monitors"
"$REPO/bin/arch-monitors" --first || true

# ============================================================================
# [5/6] System services + iwd network config
# ============================================================================
cyan "[5/6] System services + iwd network"

enable_unit() {
  local svc=$1
  if systemctl is-enabled --quiet "$svc" 2>/dev/null; then
    gray "  ✓ $svc already enabled"
  else
    sudo systemctl enable "$svc" 2>/dev/null \
      && green "  → $svc enabled" \
      || red "  ! failed to enable $svc"
  fi
}

if dm=$(other_login_manager); then
  gray "  login manager is $dm: left alone (choose Hyprland (uwsm) there)"
else
  enable_unit sddm.service
fi
enable_unit bluetooth.service
enable_unit power-profiles-daemon.service
enable_unit ufw.service            # does nothing until `ufw enable` (menu -> System -> Firewall)

# NetworkManager already runs the network (CachyOS, a Plasma install): iwd with its own
# DHCP would fight it, and resolv.conf is its business.
if uses_networkmanager; then
  gray "  NetworkManager runs the network: iwd and resolv.conf left alone"
else
enable_unit iwd.service
enable_unit systemd-resolved.service

# Tell iwd to handle DHCP + DNS itself (so wifi just works after `iwctl connect`).
IWD_CONF=/etc/iwd/main.conf
if [[ ! -f $IWD_CONF ]]; then
  sudo mkdir -p /etc/iwd
  sudo tee "$IWD_CONF" >/dev/null <<'EOF'
[General]
EnableNetworkConfiguration=true

[Network]
NameResolvingService=systemd
EOF
  green "  → $IWD_CONF written"
else
  gray "  ✓ $IWD_CONF already present (left alone)"
fi

# Point /etc/resolv.conf at systemd-resolved's stub (only if not already a symlink).
RESOLV=/etc/resolv.conf
STUB=/run/systemd/resolve/stub-resolv.conf
if [[ -L $RESOLV ]]; then
  if [[ "$(readlink "$RESOLV")" == "$STUB" ]]; then
    gray "  ✓ $RESOLV → systemd stub"
  else
    red "  ! $RESOLV → $(readlink "$RESOLV") (left alone; manual: sudo ln -sf $STUB $RESOLV)"
  fi
else
  sudo ln -sf "$STUB" "$RESOLV"
  green "  → $RESOLV → $STUB"
fi
fi   # uses_networkmanager

# .local names (the NAS for Dolphin's / yazi's SMB, printers) over mDNS, IPv4 only.
# nss-mdns' mdns_minimal also asks for an IPv6 address, which most LAN boxes never
# answer: every lookup then waited 5 s for that to time out (SMB took 5 s to connect,
# 0.1 s after this). mdns4_minimal answers from the IPv4 record alone.
NSS=/etc/nsswitch.conf
if grep -qE '^hosts:.*\bmdns_minimal\b' "$NSS" 2>/dev/null; then
  sudo sed -i -E '/^hosts:/s/\bmdns_minimal\b/mdns4_minimal/' "$NSS" \
    && green "  → $NSS: mdns4_minimal (no 5 s wait for .local names)"
elif ! grep -qE '^hosts:.*\bmdns4?_minimal\b' "$NSS" 2>/dev/null; then
  sudo sed -i -E '/^hosts:/s/\b(resolve|dns)\b/mdns4_minimal [NOTFOUND=return] &/' "$NSS" \
    && green "  → $NSS: mdns4_minimal added (.local names)"
else
  gray "  ✓ $NSS: mdns4_minimal"
fi
enable_unit avahi-daemon.service
# Names without a dot ("lab-nas", what the NAS announces to Dolphin's network view
# over WS-Discovery) went to LLMNR, which nothing on the LAN answers: 16 s per lookup,
# and Dolphin stopped responding on smb:// meanwhile. Off: such names fail at once,
# and SMB finds the box by NetBIOS broadcast or its .local name instead.
LLMNR_CONF=/etc/systemd/resolved.conf.d/20-no-llmnr.conf
if [[ ! -f $LLMNR_CONF ]]; then
  sudo mkdir -p "$(dirname "$LLMNR_CONF")"
  printf '[Resolve]\nLLMNR=no\n' | sudo tee "$LLMNR_CONF" >/dev/null
  sudo systemctl try-restart systemd-resolved.service
  green "  → $LLMNR_CONF (LLMNR off: no 16 s wait for names without a dot)"
else
  gray "  ✓ $LLMNR_CONF"
fi

# Btrfs snapshots: snapper `root` config + limine boot-menu rollback.
# Powers the `update` shell command (pre/post snapshot bracket around yay -Syyu)
# and lets you boot a pre-upgrade snapshot straight from the limine menu.
if [[ "$(findmnt -no FSTYPE /)" == btrfs ]]; then
  if sudo snapper list-configs 2>/dev/null | grep -qw root; then
    gray "  ✓ snapper 'root' config already present"
  else
    sudo snapper -c root create-config / \
      && green "  → snapper 'root' config created" \
      || red "  ! snapper create-config failed"
  fi

  # Prunes the numbered pre/post pairs the `update` command leaves behind
  # (it tags them --cleanup-algorithm number); without this they accumulate.
  enable_unit snapper-cleanup.timer

  # limine-snapper-sync (chaotic-aur) rewrites limine.conf with snapshot entries;
  # only meaningful when limine is the bootloader.
  if secure_boot; then
    gray "  Secure Boot is on: limine.conf left alone (no limine-snapper-sync)"
  elif [[ -f /boot/limine.conf ]]; then
    yay -S --needed --noconfirm limine-snapper-sync
    enable_unit limine-snapper-sync.service
  else
    gray "  limine.conf not found — skipping limine-snapper-sync (not on limine?)"
  fi
else
  gray "  / is not btrfs — skipping snapper/limine snapshot setup"
fi

# Populate ~/Documents, ~/Downloads, ... (only on first run)
if [[ ! -f $HOME/.config/user-dirs.dirs ]]; then
  xdg-user-dirs-update
  green "  → xdg-user-dirs populated"
else
  gray "  ✓ xdg-user-dirs already populated"
fi

# ============================================================================
# [6/6] hand off to install.sh
# ============================================================================
cyan "[6/6] running install.sh"
if [[ ! -x $REPO/install.sh ]]; then
  red "  $REPO/install.sh not found or not executable"
  exit 1
fi
"$REPO/install.sh"

# A FIDO2 key that is plugged in: offer to set it up (bin/arch-fido; off unless confirmed).
if [[ -n $(fido2-token -L 2>/dev/null) ]] &&
   gum confirm --default=false "FIDO2 key found: use it for sudo, polkit, login and the lock screen? (the password keeps working)"; then
  if grep -qs "^$USER:" /etc/u2f_mappings || "$REPO/bin/arch-fido" register; then
    "$REPO/bin/arch-fido" pam on || red "  ! arch-fido pam on failed"
  else
    red "  ! key not registered: run arch-fido register later"
  fi
fi

# Make fish the login shell (bash config stays as fallback).
FISH_BIN=$(command -v fish || true)
if [[ -n $FISH_BIN && "$SHELL" != "$FISH_BIN" ]]; then
  grep -qxF "$FISH_BIN" /etc/shells || echo "$FISH_BIN" | sudo tee -a /etc/shells >/dev/null
  chsh -s "$FISH_BIN" && green "  → login shell set to fish (re-login to take effect)"
fi

# Packages may have rebuilt boot files: sign them again and compare.
if uses_sbctl; then
  cyan "Secure Boot"
  resign_boot "$unsigned_before"
fi

green "bootstrap complete."
green "  → reboot to land in SDDM with the stone theme + Plymouth splash"
green "  → first time wifi:   iwctl  (or impala — SUPER+CTRL+W in the new session)"
green "  → run nvim/install.sh once for the Neovim submodule's extras"
if pacman -Q linux-lts >/dev/null 2>&1; then
  if pacman -Q limine-mkinitcpio-hook >/dev/null 2>&1 && [[ -f /boot/limine.conf ]]; then
    if grep -q 'linux-lts' /boot/limine.conf 2>/dev/null; then
      green "  → linux-lts entry already in /boot/limine.conf (auto-added by limine-mkinitcpio-hook)"
    else
      green "  → linux-lts installed. Bootloader (limine): sudo limine-update"
    fi
  elif [[ -d /boot/grub ]]; then
    green "  → linux-lts installed. Bootloader (grub): sudo grub-mkconfig -o /boot/grub/grub.cfg"
  elif [[ -d /boot/loader/entries ]]; then
    green "  → linux-lts installed. Bootloader (systemd-boot): create /boot/loader/entries/arch-lts.conf"
  else
    green "  → linux-lts installed. Update your bootloader to add the LTS entry."
  fi
fi
