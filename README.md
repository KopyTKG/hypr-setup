# hypr-setup

Personal Arch + Hyprland setup. Plain Arch, no distro overlays: start from a headless install. Tailwind **stone** monochrome palette across every UI surface; ANSI/syntax colors preserved.

**Keybinds:** press **SUPER+F1** for Hyprland's binds drawn on a keyboard ([keycap](https://github.com/TheKrewApp/keycap), a window of its own: hold a modifier to see its layer, point at a key, type to search; build it with `just install` in its repo, else SUPER+F1 shows the table), or **SUPER+SHIFT+F1** for the table of every keybind of the setup (Hyprland, dialogs, launcher, shell, waybar clicks; type to filter), or read [`KEYBINDS.md`](KEYBINDS.md). Apps show their own keys (F1 in yazi, `?` in most terminal UIs).

## Layout

```
kitty/                     the terminal config (stone chrome, full ANSI palette; its graphics protocol drives yazi previews)
btop/                      stone theme
bin/                       arch-* helper scripts (linked into ~/.local/bin)
chromium/                  flags + system policy for browser theme color
environment.d/             systemd user env (FZF_DEFAULT_OPTS, ...)
fastfetch/                 system info
kde/                       Stone.colors: the stone palette for Qt/KDE apps (Dolphin), written into ~/.config/kdeglobals
hypr/                      Hyprland Lua config (hyprland.lua → defaults/ + personal overrides) + hyprlock/hypridle
arch-menu/                 user-editable arch-menu config (bookmarks.conf, keybinds.conf)
mako/                      notification daemon (stone-styled)
nvim/                      submodule → gitlab.com/kopytkg/nvim
spot-config/               linked into ~/.config/spot/ (menu, power, password, keyboard, display, …)
applications/              .desktop launchers linked into ~/.local/share/applications/ (e.g. Disk Usage → gdu)
plymouth-theme-arch-stone/ boot/shutdown splash (Arch logo on stone-950)
sddm-theme-stone/          Qt6 login-screen theme
swayosd/                   audio/brightness OSD
easyeffects/               EasyEffects presets (output; input = microphone noise cancelling) + impulse responses (linked into ~/.local/share/easyeffects)
hyprland-preview-share-picker/  the window shown when an app asks to share the screen
uwsm/                      session environment (PATH, TERMINAL, EDITOR, mise, the Qt platform theme, KDE's menu prefix)
waybar/                    status bar + tray-menu CSS
bash/                      interactive bash config — boot .bashrc + 8 topic files (env, shell opts, aliases, dev stack, utils, tools, prompt)
starship.toml              starship prompt (Tokyo Night, current dev stack)
bootstrap.sh               vanilla Arch → desktop: yay, pacman/AUR, GPU pick, services, install.sh
install.sh                 wire everything into ~/.config/, ~/.local/bin/, system theme
```

## Requirements

Start from a plain Arch install without a desktop (`base`, a user with `sudo`, network); `bootstrap.sh` does the rest. Packages come from `extra`, `multilib` and the AUR.

**Hyprland session** — `hyprland` `hypridle` `hyprlock` `hyprpicker` `hyprshot` `hyprsunset` `uwsm` `xdg-desktop-portal-hyprland` `sddm` `hyprpolkitagent` `plymouth`

**Bar / launcher / notifications** — `waybar` `mako` `swaybg` `swayosd`

**Terminal & CLI** — `kitty` (the terminal: every `arch-*` installer + TUI runs here under `--class arch-*`; `xdg-terminals.list`, linked from the repo, makes it the terminal `xdg-terminal-exec` uses) · `xdg-terminal-exec` · `gum` `jq` `python` (required by the helper scripts) · `fzf` (the shell's pickers, `fssh`) · `neovim` · `fastfetch` · `starship` (prompt) · `thefuck` (type `fuck` to correct the last command, fish) · `bash-completion` · `git` `openssh` `curl` `tar` `wl-clipboard`

**Waybar tray TUIs** — `btop` (CPU/mem) · `bluetui` + `bluez bluez-utils` (bluetooth) · `impala` + `iwd` (wifi) · `wiremix` (audio) · `jolt` (battery, SUPER+CTRL+P / click battery) · `s-tui` (temperature graphs, click the temperature) · `yazi` (file manager in the terminal, SUPER+SHIFT+F)

**Audio / input / misc** — `pipewire-pulse` (provides `pactl`) · `easyeffects` + `lsp-plugins-lv2 calf mda.lv2 x42-plugins-lv2 zam-plugins-lv2` (the plugins behind its effects) · `qpwgraph` (PipeWire patchbay) · `brightnessctl` · `libnotify` (`notify-send`) · `fcitx5`

**Fonts** — `ttf-cascadia-mono-nerd` (hard-coded in waybar + kitty)

**Shell QoL (referenced by `.bashrc`)** — `lazygit` (alias `lz`) · `eza` · `bat` · `fd` (powers `FZF_DEFAULT_COMMAND`) · `ripgrep` · `git-delta` · `tree` · `net-tools` (`netstat`) · `lsof`

**Keyring / SSH agent** — `kwallet` + `kwallet-pam` (KWallet is the Secret Service, opened at login without a prompt) · `libsecret` (`secret-tool`, used by `arch-askpass` for passphrase caching) · `gcr-4` (provides `gcr-ssh-agent.socket`, the user systemd ssh-agent)

**Dev toolchains (work stack)** — most are managed by `mise` (`mise use --global …`); pacman covers the rest: `jdk-openjdk` `kotlin` `maven` `gradle` (Java/Kotlin/Android) · `texlive-meta` (LaTeX) · `bun` (RN/Expo/Preact). The Development install entry in `arch-menu` wraps `mise use --global` over a fzf-pick.

**Apps reached from default keybinds** — `chromium` (used by `arch-launch-webapp` + the Enterprise theme policy; `brave` works as a swap) · optional flatpaks: `dev.vencord.Vesktop` (SUPER+D) · `com.spotify.Client` (SUPER+M) · `org.mozilla.thunderbird` (SUPER+E). SUPER+W dismisses the spot dialogs the daemon shows (`spot --dismiss`, spot ≥ 0.14.1), else closes the window, but never while a spot layer is on screen: a password popup runs on its own and closes with Escape

**Viewers & dialogs** — `okular` (PDF, EPUB, DjVu, comics) · `gwenview` (images), KDE apps in the same stone colours as Dolphin · archives in `ark` or the `extract` fish function / yazi · the calculator key opens `qalc` in a floating terminal. `filezilla` for FTP / SFTP. Polkit prompts from GUI apps are handled by `hyprpolkitagent`; our own privileged actions are spot mods' root commands (spot's password popup, through `/etc/spot/escalate`). `install.sh` points `xdg-mime` at these apps (plus CSV + office docs → `onlyoffice`), only for types you have not picked an app for.

**Dolphin (file manager)** — SUPER+F (yazi in a floating terminal is SUPER+SHIFT+F), the folder handler (`inode/directory`, which replaces yazi there), `org.freedesktop.FileManager1` (D-Bus; what IntelliJ's *Open In → Files*, browsers' *Show in folder* and other apps call), and the open/save dialogs of every app that asks the portal (`xdg-desktop-portal-kde`, selected in `xdg-desktop-portal/hyprland-portals.conf`; `install.sh` restarts the portal; `termfilechooser` there brings back yazi). Outside Plasma it needs: `plasma-integration` (the Qt platform theme; `uwsm/env` sets `QT_QPA_PLATFORMTHEME=kde`, else Qt apps ignore the colours and stay light), `breeze` + `breeze-icons`, `archlinux-xdg-menu` with `XDG_MENU_PREFIX=arch-` in `uwsm/env` (uwsm sets `hyprland-`, which has no menu file, so *Open With* came out empty; `install.sh` rebuilds KDE's service cache with it), `kio-extras` + `kdegraphics-thumbnailers` + `ffmpegthumbs` + `kimageformats` (previews), `kio-admin` (*Open as Administrator*), `ark` (*Extract* and *Compress* in the right-click menu; with `7zip`, `unrar`, `unarchiver`, `arj`, `lrzip` and `lzop` it handles every format it knows). Look: `install.sh` writes [`kde/Stone.colors`](kde/Stone.colors) (stone backgrounds, stone-50 text, spot's blue for the selection and focus, kitty's red/yellow/green) into `~/.config/kdeglobals` key by key (what KDE apps keep there stays), with breeze-dark icons, Adwaita Sans like GTK and CaskaydiaMono Nerd Font for monospace. `TerminalApplication=arch-kterm`: KDE runs `<terminal> -e <cmd>` and defaults to konsole, which is not installed; `bin/arch-kterm` translates for `xdg-terminal-exec` (*Open Terminal Here*, and `Terminal=true` apps such as nvim for text files). `konsole` is installed only for Dolphin's F4 terminal panel (it embeds konsole's part); terminals Dolphin opens are still kitty. KDE Connect adds *Send to phone* to its right-click menu. Passwords Dolphin saves (SMB, SFTP) go to KWallet like every other password (see *Keyring / SSH agent*); `install.sh` turns off its "new wallet" wizard. SMB speed: `bootstrap.sh` sets `mdns4_minimal` in `/etc/nsswitch.conf` (`mdns_minimal` also asked for an IPv6 address the NAS never answers: 5 s per `.local` lookup) and turns LLMNR off in systemd-resolved (names without a dot, such as `lab-nas` from the NAS's WS-Discovery, took 16 s to fail and Dolphin stopped responding). The Network view itself always takes about 10 s (Dolphin's SMB support listens that long for WS-Discovery replies); the shares saved in `~/.config/smb-shares.conf` (yazi's `g s` list) are put into Dolphin's Places under Remote by [`kde/smb-places.py`](kde/smb-places.py) (run by `install.sh`; adds only), and open in a fraction of a second.

**yazi (power setup)** — config in `yazi/` (linked to `~/.config/yazi`): stone theme, natural sort with folders first, two visible panes, files 2 : preview 8 (parent column hidden; a very wide preview for images, `T` maximizes it), git status signs, full border, owner:group in the status bar, user@host in the header. Previews: images / video thumbnails / PDFs use kitty's graphics protocol (sharp, in-terminal). Under Alacritty yazi falls back to `chafa` text blocks; `ueberzugpp` must NOT be installed (it positions its overlay window with `hyprctl keyword`, which the Lua Hyprland config does not accept, so it tiled into the layout and glitched everything); folders as an `eza` tree, Markdown via `glow`, JSON via `jq`, archives listed with `ouch`. Openers: PDF → zathura (or Chromium), images → swayimg, video/audio → mpv, archives → looked into, or extracted (below). Extra keys (yazi lists them all on `~` or F1): `l` smart enter, `T` maximize preview, `f` jump-to-char, `F` filter, `M` mount/eject disks, `cm` chmod, `E` nvim, `Ctrl+G` lazygit, `Ctrl+N` drag out (ripdrag), `Ctrl+O` open with… (a spot dialog titled with the file's name; Obsidian opens files inside its vaults, and others go to nvim (or Typora where installed), through [`bin/arch-obsidian-open`](bin/arch-obsidian-open): the default app, then what fits the type; `Ctrl+D` there sets the default; [`spot-config/open-with.toml`](spot-config/open-with.toml), spot ≥ 0.10.10), `Alt+D` diff, `gp/gr/gv/gw/gm/gt` jump to places. Plugins are pinned in `yazi/package.toml` (from `yazi-rs/plugins`) and installed by `install.sh` with `ya pkg install`; `yazi/plugins/` is git-ignored. The same config drives the file open/save dialog when `termfilechooser` is the portal's choice (Dolphin's is the default). Archives ([`yazi/archive.sh`](yazi/archive.sh)): `Enter` looks inside without extracting (`ratarmount`; password-protected zip and rar ask), `c x` extracts each into its own folder, `c z` creates zip / 7z / tar.zst / tar.gz / tar.xz / tar.bz2 / tar, with an optional password for zip and 7z, `c u` closes what you looked into. SMB shares ([`yazi/smb.py`](yazi/smb.py)): `g s` connects (a saved share, a new one, or a server found on the network) and goes there, `g u` disconnects; the list is `~/.config/smb-shares.conf`, kept out of this repository, and gvfs stores passwords in the login keyring.

**Installer / migrator only** — `yay` (AUR helper for `term_install`) · `mise` (Development install menu) · `snapper` (migrator pre-snapshot + the `update` command's pre/post bracket)

**Snapshots / rollback** (btrfs root only) — `snapper` (config `root`, created by `bootstrap.sh`) · `limine-snapper-sync` (chaotic-aur — surfaces snapshots as bootable entries in the limine menu). The `update` command (a function in `bash/30-aliases.bash`) brackets every `yay -Syyu` with a snapper `pre`/`post` snapshot pair, so a bad upgrade is one boot-menu pick away from rollback.

**GPU** — picked interactively in `bootstrap.sh` phase 4. AMD: `vulkan-radeon` `lib32-vulkan-radeon` `mesa-utils` `libva-mesa-driver` (no RADV ⇒ no DXVK ⇒ Proton/Unity games fail at graphics init). Intel: `vulkan-intel` `lib32-vulkan-intel` `intel-media-driver`. Nvidia: `nvidia(-open)` `nvidia-utils` `lib32-nvidia-utils` `nvidia-settings` (+ manual Wayland env tweaks).

**Nvim submodule** — `nvim/install.sh` covers its own extras (`base-devel` `unzip` `tree-sitter-cli` `python-pip` `luarocks` `glab` …). Run it once after `./install.sh`.

One-shot bootstrap — `./bootstrap.sh` takes a vanilla Arch box (post-`pacstrap`, no DM/audio/Wayland) all the way to a working desktop. Six phases:

1. **yay** — `base-devel` + `git`, build `yay-bin` from AUR if missing
2. **pacman** — `--needed` install of the extra/multilib stack (Hyprland session, pipewire+wireplumber, qt6-wayland, xorg-xwayland, terminals, fonts, dev toolchains, keyring, tray TUIs `bluetui`/`impala`/`wiremix`, `linux-lts` + headers, …)
3. **AUR** — `spot-bin`, `keycap-bin`, `mpvpaper`, `xdg-desktop-portal-termfilechooser`, `xdg-terminal-exec-git` (prefers `-bin`/stable variants when upstream offers them; only `xdg-terminal-exec` is `-git` because no stable release exists); then Bitwarden from Flathub (`com.bitwarden.desktop`)
4. **GPU** — `lspci` detect, then `gum choose` between **AMD** / **Intel** / **Nvidia open** / **Nvidia closed** / **Skip**. Then, on a desktop, **monitors** — `arch-monitors`: main monitor, resolution, refresh rate, scale, place; run it again after changing monitors
5. **Services + network** — enables `sddm`, `bluetooth`, `iwd`, `systemd-resolved`; writes `/etc/iwd/main.conf` (DHCP+DNS via systemd) and points `/etc/resolv.conf` at the systemd stub; on a btrfs root creates the snapper `root` config, enables `snapper-cleanup.timer` (prunes the `update` snapshots), and (on limine) installs + enables `limine-snapper-sync`; runs `xdg-user-dirs-update`
6. **install.sh** — symlink configs, browser policy, systemd user env, gcr-ssh-agent, SDDM + Plymouth themes

On a machine that already has a desktop (CachyOS with Plasma, say) it leaves alone what is there: NetworkManager (no `iwd`, no `resolv.conf`), another login manager than SDDM, and an LTS kernel. With Secure Boot on it adds no kernel, no Plymouth theme and no `limine-snapper-sync`. The bar, hypridle and spot do not start in Plasma; `kdeglobals` is shared with it, the original is kept as `kdeglobals.before-hypr-setup`.

The package lists are inline at the top of `bootstrap.sh`. Re-running is safe: pacman/yay use `--needed`, services are `is-enabled`-checked, config files are only written when missing.

`linux-lts` is installed alongside whatever kernel you pacstrapped with. mkinitcpio's pacman hook auto-generates `initramfs-linux-lts.img`. The bootloader entry depends on what you use:

- **Limine** (with `limine-mkinitcpio-hook`): entry auto-added by pacman hook — no command needed. Fallback: `sudo limine-update`.
- **GRUB**: `sudo grub-mkconfig -o /boot/grub/grub.cfg`
- **systemd-boot**: copy `/boot/loader/entries/arch.conf` → `arch-lts.conf` and replace `linux` with `linux-lts` in the `linux=`/`initrd=` lines

The final message of `bootstrap.sh` detects which bootloader you have and tells you what to do (or confirms the entry's already there for Limine).

## Install

Fresh box (installs yay + every package + wires the configs):

```bash
git clone --recurse-submodules git@gitlab.com:kopytkg/hypr-setup.git ~/Projects/hypr-setup
cd ~/Projects/hypr-setup
./bootstrap.sh
```

Already have the packages — just wire the configs:

```bash
cd ~/Projects/hypr-setup
./install.sh
```

Already cloned without `--recurse-submodules`? Pull the submodules in:

```bash
git submodule update --init --recursive
```

Pull future nvim updates with:

```bash
git submodule update --remote nvim
```

7-phase bootstrap:

1. Symlink config dirs into `~/.config/`
2. Symlink standalone files (`.bashrc`, `starship.toml`) and write `chromium-flags.conf` with this repo's path in it (re-run after editing the one in `chromium/`)
3. Symlink `bin/arch-*` into `~/.local/bin/`
4. Apply system-wide Chromium / Brave theme policy (writes `/etc/{chromium,brave}/policies/managed/color.json`)
5. Push `FZF_DEFAULT_OPTS` to live systemd user env + write GTK dark-theme settings, enable `gcr-ssh-agent.socket`
6. Install SDDM stone theme (login screen) — needs sudo
7. Install Arch Stone Plymouth theme (boot splash) — needs sudo, rebuilds initramfs

Existing files are backed up to `<path>.bak.<timestamp>` before linking.

## Keyring / SSH agent

**FIDO2 security keys.** `libfido2` and `pam-u2f` are installed by `bootstrap.sh`; browsers use a key without more setup. [`bin/arch-fido`](bin/arch-fido) does the rest, with the key plugged in (`bootstrap.sh` offers login setup when it finds one): `arch-fido register` (again for a backup key), `arch-fido pam on [sudo polkit login lock]` (touch instead of the password, which keeps working; `pam off` undoes it), `arch-fido ssh` (an `ed25519-sk` key), `arch-fido luks add` (disk unlock; needs the `sd-encrypt` initramfs hook), `arch-fido status`. spot's root commands (firewall, …) have no terminal to say "touch the key": [`spot-config/escalate`](spot-config/escalate) shows a notification with the exact command while sudo waits for the touch; not touching brings the password popup. Read it, then install it: `sudo install -D -m 755 -o root -g root spot-config/escalate /etc/spot/escalate`.

**Passwords live in KWallet.** `ksecretd` answers the Secret Service (`org.freedesktop.secrets`), so everything that stores passwords through libsecret uses it without a change of its own: Chromium (its *Safe Storage* key, which encrypts the saved passwords and cookies), IntelliJ, `gcr-ssh-agent` and `arch-askpass`, SMB logins (Dolphin, yazi/gvfs), Nextcloud, and the Flatpak Secret portal (`xdg-desktop-portal/hyprland-portals.conf`). **Opening it at login.** SDDM logs in automatically (`/etc/sddm.conf.d/autologin.conf`; the password typed at boot is the LUKS disk's), so the login has no password to unlock the wallet with: `pam_kwallet5` does nothing and KWallet would ask for its own. So the wallet `kdewallet` has an **empty password** and opens silently; the disk encryption is what protects it while the machine is off (an open wallet is readable by your apps either way). To set it: `busctl --user call org.kde.ksecretd /ksecretd org.kde.kwalletcompat changePassword sxs kdewallet 0 hypr-setup`, leave both fields empty. A login with a typed password (after logging out) works too: `pam_kwallet5` starts `ksecretd` with a key made from that password, `systemd/user/arch-kwallet-pam.service` runs `pam_kwallet_init` once Hyprland is up (earlier, ksecretd crashes without a display), and that `ksecretd` opens the empty-password wallet as well. Meanwhile [`bin/arch-ksecretd`](bin/arch-ksecretd), what D-Bus starts for the Secret Service and the Flatpak Secret portal, waits for the login's `ksecretd` instead of starting a second one. `install.sh` sets `kwalletrc` and links the files in [`dbus-1/services/`](dbus-1/services/), so asking for the Secret Service starts KWallet, never gnome-keyring.

**Moving from gnome-keyring (once):** install `kwallet-pam`, close Chromium, IntelliJ and apps that keep passwords, then run `kde/keyring-to-kwallet.py` in a terminal. It reads every gnome-keyring item into memory, asks your login password twice, stops gnome-keyring, starts `ksecretd` the way the login does, writes every item (same label, attributes, bytes), compares them, waits for KWallet to save its file, restarts it from that file and compares again. gnome-keyring's files are never changed: if a step fails, log out and in and gnome-keyring is back. The Flatpak portal secrets cannot be carried over (ksecretd keeps them where nothing else can write), so those apps ask you to sign in again; their own keyring files are copied to `*.gnome-keyring-backup` first. Afterwards: `shelly remove standard gnome-keyring`, `./install.sh`, log out and in.

`environment.d/ssh-agent.conf` points `SSH_AUTH_SOCK` at `gcr-ssh-agent` (`/run/user/UID/gcr/ssh`) and sets `SSH_ASKPASS=arch-askpass`. From a terminal (`ssh-add` typed at a shell) `arch-askpass` uses `gum input --password` inline. From a no-TTY caller (the `hyprland.start` hook in `hypr/autostart.lua`, gcr-ssh-agent, etc.) it pops `spot ~/.config/spot/password.toml` — a layer-shell GTK4 dialog with a single password field, styled with the same stone palette; the key name shows in the input placeholder.

`arch-askpass` reads/writes the passphrases via `secret-tool` (libsecret), i.e. in KWallet, which opens at login, so:

- **First boot** — hypr's `ssh-add ~/.ssh/dev/dev_sign` on `hyprland.start` (in `hypr/autostart.lua`) triggers `arch-askpass`; a floating TUI prompt asks for the passphrase and stores it under `unique=ssh-store:<keypath>`.
- **Every later boot** — the wallet opens at login → `arch-askpass` returns the cached passphrase silently → keys ready before the first commit / push.

For other keys to lazy-load on first SSH use, add this to your `~/.ssh/config` (top of file, outside any `Host` block):

```
Host *
  AddKeysToAgent yes
```

## The menu (SUPER+ALT+SPACE)

One `spot` menu, [`spot-config/arch-menu.toml`](spot-config/arch-menu.toml) (needs spot ≥ 0.10.9; [`spot-config/daemon.toml`](spot-config/daemon.toml) puts every dialog above fullscreen windows, spot ≥ 0.18.0): pages in one window, filtered as you type (smart matching: `rmt` → Remote). Top level: **Apps · Capture · Toggle · Display · Phone · System · Packages · Config · Links · Remote · Work · Power**. Some rows say what they are set to after their label (spot ≥ 0.20.0): **Phone** the phone's battery, **Power** the profile, **Nightlight temperature**, **VPN** the tunnels up, **Battery** the charge and time left, **Update** how many updates are waiting.

Typing shows the matches on the page first, then those on pages below it with the way to them (*Packages › Install fonts*), also by words that are not shown (`uninstall`, `screenshot`). **‹ Back** (also **Backspace** on an empty search, **Alt+Left**) returns to the entry you came through; **Esc** closes. Dialogs the menu opens (Toggle, Display, Wallpaper, Power, Firewall, Sockets) have a Back to their page. `spot --page packages ~/.config/spot/arch-menu.toml` opens one page.

**Bookmarks** and **Remote** read your files through parser mods that can touch nothing. Approve them once per machine: `spot mods allow bookmarks`, `ssh-groups`, `ssh-hosts`.

The pages:

- **Toggle** — a grid of tiles ([`spot-config/quick.toml`](spot-config/quick.toml)) that light up when on and flip in place, with battery and disk meters.
- **Display** — switches for **Nightlight** and **Wallpaper on battery** that flip in place · monitors (`spot-config/display.toml` over the `display` spot mod: extend on any side, mirror, laptop or external only, each monitor's resolution, scale, rotation and adaptive sync; the mod keeps the layout in `~/.local/state/hypr-display/layout`, which `hypr/monitors.lua` reads at start as data, a monitor a line; needs spot ≥ 0.14.3 and `spot mods allow display`), wallpaper, nightlight temperature.
- **Phone** — `spot-config/phone.toml`, through KDE Connect: battery, ring, send the clipboard, files, a link or text, read and answer SMS, write a new one, start a call, browse its files (in Dolphin, or whatever opens folders), lock, pair and unpair (spot ≥ 0.19.0). The rows come from `phone-live.py`, the menu's backend: it follows KDE Connect on the session bus and updates them the moment the phone connects, leaves, charges or asks to pair, instead of asking every few seconds; picking a row is `phone.sh`. A conversation opens as a normal window (`window = true`; floated in the middle by a rule in `hypr/defaults/apps.lua`) that you can leave open: new messages show up in it as they come (`phone-sms.py live`), Enter sends the reply and the window comes back with it, Esc closes it. SMS and calls are `phone-sms.py`; a call only opens the phone's dialer with the number (on Android 10+ through a notification to tap), and contacts need the Contacts permission in KDE Connect on the phone. In yazi, `c p` sends the selection. Needs KDE Connect on the phone and TCP + UDP 1714:1764 open (System → Firewall has the template). These are scripts and backends of the config, not a spot mod: a mod given the session bus could do anything you can
- **System** — Firewall (`spot-config/firewall.toml`: a spot menu over `ufw` and the `firewall` mod) · Sockets (`spot-config/sockets.toml`: a searchable table; the waybar count and root mode come from the `sockets` spot mod, and the columns from the `ss` parser mod: `spot mods allow sockets` and `spot mods allow ss` once per machine) · Disk (`gdu` on its list of mounted disks, in a floating terminal; Enter explores, `d` deletes) · Files (Dolphin) · **Default apps** (a folded tree of formats, each opening to its extensions; set which application opens a whole format or a single one; the formats are listed in [`spot-config/default-apps.conf`](spot-config/default-apps.conf)) · under **Desktop**: Reload one piece of the desktop · Keybinds · under **Machine**: Battery (jolt) · Temperatures (every sensor, with its limits) · Info (fastfetch).
- **Packages** — Update (the `update` shell command) · under **Install**, in `spot`: **Install packages** (search the repos, the AUR and Flathub as you type, with the selected package's details beside), **Install dev tools** (mise tool, then version), **Install fonts**, **Install kernels** (with headers, in folding groups by source: each repository of `pacman.conf`, chaotic-aur and CachyOS included where configured, and a short list from the AUR; [`spot-config/kernels.sh`](spot-config/kernels.sh)); the install itself runs in a terminal with `shelly` or `mise` · under **Remove**: **Remove packages** (what you installed first, then dependencies, then Flatpak apps), **Remove dev tools**, **Remove fonts**, **Remove kernels** (never the running or the last one), each confirmed in the terminal, and **Clean cache** · **Webapps**: install, edit (`arch-webapp-edit`), remove.
- **Config** — open the Hyprland, bindings, Waybar, Hypridle and Hyprlock files.
- **Links** — Bookmarks from `~/.config/arch-menu/bookmarks.conf` (one `Label | URL` per line) · documentation. Both open in chromium.
- **Remote** — reads `~/.ssh/config` and everything it `Include`s; a host's group is its nearest `# group: NAME` marker, else the folder its config lives in (`~/.ssh/infra/config` → *infra*); git forges (github/gitlab/bitbucket/aur) are skipped; picks a group, then a host, and spawns ssh in a tiled `ssh-session` terminal. **Custom…** is a spot form (`spot-config/remote-custom.toml`): a host (name, alias or address), and optionally user and port (else what `~/.ssh/config` says), checked so nothing typed is read as an ssh option, then ssh in the same tiled terminal, which stays open to show why if ssh fails.
- **Keybinds** — also bound to SUPER+SHIFT+F1; a searchable, **collapsible** spot list (`spot-config/keybinds.toml` over the `keybinds` spot mod, `spot mods allow keybinds` once per machine: one folded group per scope, Enter or Left/Right folds it, typing searches inside folded groups) of the setup's keybinds: the live Hyprland binds (grouped, with key combinations that two binds share marked ⚠), waybar clicks (generated from the waybar config), and the setup's own keys from `arch-menu/keybinds.conf` (dialogs, the launcher, fish and kitty as configured here). Apps' own keys are left to the apps (F1 in yazi, `?` in most terminal UIs). Smart matching: every word has to match (`fish ctrl r`, `launcher calc`), and you can search by the key combination itself, typed any way (`super+3`, `ctrl+shift+c`, `alt tab`). The same data as a document: [`KEYBINDS.md`](KEYBINDS.md) (regenerate with the command at its top).
- **Power** — sleep / lock / logout / restart / shutdown

## arch-* helpers

All under `bin/`, linked into `~/.local/bin/`. Examples:

| script                          | purpose                                                            |
| ------------------------------- | ------------------------------------------------------------------ |
| `spot call battery.check`       | The `battery` spot mod (`spot-config/mods/battery`) warns at 15 % and 7 % battery; `arch-battery-monitor.timer` asks it once a minute. `spot call battery.status` (SUPER+CTRL+ALT+B) says the charge, time left and watts |
| `spot call temps.check`         | The `temps` spot mod (`spot-config/mods/temps`, `spot mods allow temps` once) reads `/sys/class/hwmon`: the bar shows the hottest of CPU, GPU and NVMe, or one near its limit first (amber near it, red at it; the tooltip lists every sensor, a click graphs them in s-tui, a right-click opens System → Temperatures). It warns when one stays at its critical temperature (the driver's limit, else 100 °C for a Ryzen and 95 °C for the rest; the menu marks a default as such) for two checks; `arch-temps-monitor.timer` asks it every 30 s |
| `spot watch --waybar updates.bar` | The `updates` spot mod: the bar's update count, read from the cache `arch-update-check` writes (`arch-update-check.timer`, every 30 min; right-click the count to check now) |
| `spot watch --waybar vpn.bar` | The `vpn` spot mod (`spot mods allow vpn` once per machine): a green icon in the bar while a WireGuard, OpenVPN (TUN or TAP) or other TUN interface is up, hidden otherwise, with a number when more than one is; the tooltip names each one. Click it, or *Menu → System → VPN* (`spot-config/vpn.toml`), to connect or disconnect (connected ones show their interface and addresses): WireGuard configs from `/etc/wireguard` and OpenVPN ones from `/etc/openvpn/client` go through the mod as root, with a password popup each time (their names are read once, also with the password, and again with *Read configs*); `openvpn3` profiles connect without root, in a terminal. The password popup takes this theme only from a root-owned copy (spot after 0.16.2; the command is at the top of [`spot-config/askpass.css`](spot-config/askpass.css)) |
| `spot …/cache.toml`           | Packages → Clean cache. A spot menu over the `cache` mod (`spot mods allow cache`): what `~/.cache/yay` and `/var/cache/pacman/pkg` cost and the free space on `/`; cleans yay's per-package build folders (the mod itself, no password; `completion.cache` and `vcs.json` kept), and pacman's cache as root after your password per step (`paccache -rk2`, `paccache -ruk0`, then the leftover `download-*` folders unless pacman runs); a notification says what was freed. From a shell: `spot call cache.yay`, `spot call cache.pacman`. Needs spot ≥ 0.15.0 and pacman-contrib |
| `spot-config/sockets.toml`     | `ss` with a GUI, spot ≥ 0.14.0: a table of every TCP/UDP socket (proto, state, local, peer, process) with smart matching (`tcp listen 22`, `ssh estab`); Enter copies the local `addr:port`. The waybar sockets click opens it, right-click on its *Listening only* page (`spot --page listening ~/.config/spot/sockets.toml`); *Root mode* names every socket's process: the `sockets` mod runs `ss -H -tunap` as root after spot's password popup, and the page reads what it printed. Without root, process names show only for your own sockets. The rows are `ss` run by the menu and turned into columns by the `ss` parser mod |
| `spot …/firewall.toml`        | System → Firewall and the waybar firewall click. A spot menu over the `firewall` mod (`spot mods allow firewall` once per machine; it reads the world-readable `/etc/ufw/user.rules`, so no password to look, and also drives the waybar shield): the state and default policies, the rules in file order, then *Add rule…* (service templates — SSH, HTTP(S), DNS, DHCP, LocalSend, KDE Connect, mDNS, Samba, Syncthing, WireGuard, dev servers… — each from anywhere or from the local network only, defined in `arch-menu/firewall-services.conf`; or the custom form `firewall-add.toml`: action, direction, protocol, port / range / list, optional From and To), enable / disable, reload, reset. Picking a rule opens *Edit* / *Delete*: Edit is the form filled in, and saves by adding the new rule, then deleting the old one (ufw cannot change a rule in place, so the new rule ends up last; interface, source-port, route and port-less rules are left to the ufw CLI, and Edit / Delete say which one it is). Changes are made by the mod itself, as root: each is a `[[permissions.root]]` entry you approve word for word, run through spot's escalator `/etc/spot/escalate` with a password popup that shows the exact `ufw` command, every time (a template's rules one after the other, a password each). The mod says how it went, as a notification. Needs spot ≥ 0.14.4; after an update that changes the mod, `spot mods allow firewall` again |
| `spot …/ufw.toml`             | The waybar firewall right-click: three spot tiles (enable / disable / reload) on the live state, for a quick toggle without opening the rules table; the `firewall` mod makes the change |
| `spot call desktop.<toggle>`   | The `desktop` spot mod (`spot-config/mods/desktop`, needs spot ≥ 0.14.1): gaps, workspace layout, touchpad, night light, monitor scaling, laptop display, pop-out window, a window's transparency, closing every window (then workspace 1; CTRL+ALT+DELETE), opening apps (`desktop.open spotify` / `discord` / `thunderbird`: SUPER+M / D / E focus the app's window if it is open, else start its flatpak's desktop entry, each listed in the mod's `[permissions.app]`; after an update that changes the mod, run `spot mods allow desktop` again, as every `desktop.*` key fails without a word until then), idle lock (off holds an idle inhibitor, `idle-inhibit.service`; hypridle keeps running to lock before suspend), the bar (`waybar.service`), silencing notifications, the audio output and the keyboard light, through spot's built-in actions. The keybinds, the quick menu (`quick.sh`), the night light dialog and the waybar idle indicator all go through it; `spot get desktop.gaps` (… `touchpad`, `nightlight`, `idle`, `waybar`, `notifications`) says on or off |
| `spot launcher`                 | SUPER+SPACE, Menu → Apps: spot's own app launcher (`spot-config/launcher.toml`, `type = "apps"`; needs spot ≥ 0.5.0; type a prefix first for calculator / files / web / run, see below). Webapps appear on their own: spot rescans the applications folder |
| *(spot's, not here)* | The launcher's prefix sources (`[[sources]]` in `spot-config/launcher.toml`) are spot's scripts in `/usr/lib/spot/sources/` (spot ≥ 0.13.1): `= 2+2` calculator (qalc, Enter copies; `5 ft to cm` converts units), `. report` files and folders under `~` (fd, Enter opens), `@ gtk4` web search with one row per engine (`spot-config/websearch.conf`, edit freely), `> htop` / `>> htop` run a command (completes from PATH; `run-command.sh` reruns a terminal program in a terminal, `>>` forces one) |
| `spot call desktop.passwords [otp]` | SUPER+ALT+P (SUPER+ALT+O for the OTP codes): the Nextcloud password / OTP extension's popup as a small floating window. Webapps are `chromium --app` windows with no toolbar, so the extension buttons cannot be clicked there; the popup is just a page, so it opens as a window of its own (the same login window the extension makes in a normal tab), from `applications/arch-passwords.desktop` / `arch-otp.desktop` (hidden from the launcher), which the `desktop` mod's `[permissions.app]` lists. Search, copy the password, paste it into the webapp. Press the key again to close it |
| `spot …/emoji.toml`           | SUPER+CTRL+E; emoji picker: Unicode's list (`unicode-emoji`) in a collapsible spot list, one folded group per category, search across all; Enter copies and pastes (Shift+Insert) |
| `spot …/clipboard.toml`       | SUPER+CTRL+V; clipboard history: `cliphist` entries (stored by `wl-paste --watch` from autostart), newest first, in a spot menu; Enter copies back (images too) and pastes; *Clear history* at the bottom wipes it |
| `arch-wallpaper`                | Animated wallpaper: `mpvpaper` plays a video/GIF from `~/Videos/Wallpapers` over `swaybg`'s static image. Only on AC power by default (drops to the static image on battery; Menu → Toggle → *Wallpaper on battery* keeps it playing; `watch` daemon from autostart polls every 30 s) and paused while the wallpaper is covered. While the video runs, `swaybg` shows its first frame (so the loop point doesn't flash the static image); the lock screen shows a still frame. `pick` (Menu → Setup → Wallpaper), `set <file>`, `on` / `off`, `battery on|off|toggle`, `status` |
| `arch-webapp-install`           | gum prompt → desktop launcher for any URL via chromium `--app`     |
| `arch-webapp-edit`              | Menu → Webapps → Edit. Pick a web app and change its name, URL or icon (favicon / icon URL / file); renaming also renames the file, icon and window class. Rewrites only Name/Comment/Exec/Icon/StartupWMClass, keeps the rest. Flags for scripts: `arch-webapp-edit <name> [--name N] [--url U] [--icon favicon\|URL\|FILE]`, `--list` |
| `arch-webapp "<Name>"`          | launch a webapp by Name (matches `Name=` in any `~/.local/share/applications/*.desktop` whose Exec calls `arch-launch-webapp`); no args → spot picker over all discovered webapps |
| `spot …/power.toml`             | SUPER+ESC and the power button: lock, suspend, logout, restart, shutdown, battery profile ([`spot-config/power.toml`](spot-config/power.toml)) |
| `arch-launch-webapp <name> <url>` | focus the webapp's window if it is open, else `chromium --app=<url>`. The window is found by the class Chromium derives from the URL (`chrome-<host>_<path>-Default`); `--class` is deliberately not used: it is per Chromium *process*, ignored for app windows, and renamed the browser's own windows when a webapp started Chromium (the webapp key then focused a browser window instead of launching). `<name>` is only a label (`arch-launch-webapp --class-of <url>` prints the class) |
| `arch-apply-browser-theme`      | copy `chromium/policies/managed/color.json` to system policy dir   |
| `arch-kterm`                    | `TerminalApplication` for KDE apps (Dolphin): accepts `-e <cmd>`, opens the `xdg-terminal-exec` terminal in the current folder |
| `arch-askpass`                  | Password prompt (`SSH_ASKPASS`); libsecret-cached. Inline `gum` from a TTY, `spot` password dialog headless |

## Themes

Stone palette (`#0c0a09` bg, `#f5f5f4` border, `#fafaf9` fg, `#a8a29e` muted) is used everywhere:

- **Hyprland** — `looknfeel.lua` overrides for border / opacity / dim
- **Waybar** — pill bg `rgba(28,25,23,0.7)` with `stone-100 @ 50%` border, matching tooltip + tray menu styles
- **Terminal (kitty)** — stone chrome (`primary/cursor/selection/...`); ANSI 16 colors preserved (Tokyo Night)
- **Btop / Mako / SwayOSD** — same chrome
- **Fastfetch** — Arch logo
- **Chromium / Brave** — `BrowserThemeColor = #0a0a0a` via Enterprise Policy
- **SDDM** — `sddm-theme-stone` Qt6 theme (single password field, time/date, hostname); input is `radius: 8` (rounded-lg), border hidden idle / 1px stone-400 on focus
- **Hyprlock** — same input treatment: `rounding = 16`, `outline_thickness = 1`, outer_color stone-400 (muted)
- **Plymouth** — `arch-stone` (stone-950 background + Arch logo)
- **Starship** — Tokyo Night accents (purple cwd, blue branch, yellow status); language modules for Java / Kotlin / .NET / Node / Go / Docker

## Conventions

- Helper scripts are `bin/arch-*`
- Hyprland config is Lua (0.56+; the hyprlang `.conf` format is legacy). Validate with `Hyprland --verify-config -c ~/.config/hypr/hyprland.lua`; LSP stubs via `hypr/.luarc.json`. Scripts talk to it with `hyprctl dispatch 'hl.dsp.…'` / `hyprctl eval 'hl.config(…)'` — the old `dispatch <name> <args>` / `keyword` forms no longer work
- AMD requires `vulkan-radeon` + `lib32-vulkan-radeon` for Proton games (no RADV = no DXVK = no Unity)

## License

MIT, see [`LICENSE`](LICENSE). Parts come from Omarchy, also MIT: see [`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
