# Keybinds

Every keybind of this setup, generated from the keybinds spot mod (the same table SUPER+F1 shows, where you can type to filter): Hyprland's from the live session, the waybar clicks from `waybar/modules.jsonc`, and the setup's own keys (dialogs, the launcher, fish and kitty as configured here) from [`arch-menu/keybinds.conf`](arch-menu/keybinds.conf). Apps show their own keys (F1 in yazi, `?` in most TUIs). Regenerate with:

```sh
spot get keybinds.markdown --json --fresh | python3 -I -c 'import json,sys; print(*json.load(sys.stdin), sep=chr(10))' > ~/Projects/hypr-setup/KEYBINDS.md
```

## Hyprland

### Apps

| Keys | What it does |
|------|--------------|
| `ALT + F2` | Run a command |
| `SUPER + B` | Browser |
| `SUPER + D` | Discord |
| `SUPER + E` | Email |
| `SUPER + F` | File manager (Dolphin) |
| `SUPER + SHIFT + F` | File manager in the terminal (yazi) |
| `SUPER + M` | Music |
| `SUPER + N` | Editor |
| `SUPER + T` | Terminal |
| `SUPER + ALT + P` | Passwords (Nextcloud extension popup) |
| `SUPER + SHIFT + B` | Browser (private) |

### Menus & system

| Keys | What it does |
|------|--------------|
| `SUPER + ESC` | Power menu |
| `SUPER + F1` | Keybinds |
| `SUPER + SPACE` | Launch apps |
| `SUPER + ALT + O` | One-time codes (Nextcloud OTP popup) |
| `SUPER + ALT + SPACE` | Arch menu |
| `SUPER + CTRL + B` | Bluetooth controls |
| `SUPER + CTRL + DELETE` | Toggle laptop display |
| `SUPER + CTRL + E` | Emoji picker |
| `SUPER + CTRL + I` | Toggle locking on idle |
| `SUPER + CTRL + L` | Lock system |
| `SUPER + CTRL + N` | Toggle nightlight |
| `SUPER + CTRL + P` | Battery / power |
| `SUPER + CTRL + T` | Activity |
| `SUPER + CTRL + W` | Wifi controls |
| `SUPER + CTRL + Z` | Zoom in |
| `SUPER + SHIFT + P` | Display settings |
| `SUPER + SHIFT + SPACE` | Toggle top bar |
| `SUPER + CTRL + ALT + B` | Show battery remaining |
| `SUPER + CTRL + ALT + T` | Show time |
| `SUPER + CTRL + ALT + Z` | Reset zoom |

### Windows

| Keys | What it does |
|------|--------------|
| `ALT + TAB` | Focus on next window |
| `SUPER + -` | Expand window left |
| `SUPER + /` | Cycle monitor scaling |
| `SUPER + =` | Shrink window left |
| `SUPER + BACKSPACE` | Toggle window transparency |
| `SUPER + DOWN` | Focus on below window |
| `SUPER + F11` | Fullscreen |
| `SUPER + G` | Toggle window grouping |
| `SUPER + J` | Toggle window split |
| `SUPER + LEFT` | Focus on left window |
| `SUPER + O` | Pop window out (float & pin) |
| `SUPER + P` | Pseudo window |
| `SUPER + RIGHT` | Focus on right window |
| `SUPER + UP` | Focus on above window |
| `SUPER + W` | Close (or dismiss a spot dialog) |
| `ALT + SHIFT + TAB` | Focus on previous window |
| `CTRL + ALT + DELETE` | Close all windows |
| `CTRL + ALT + TAB` | Focus on next monitor |
| `SUPER + ALT + /` | Cycle monitor scaling backwards |
| `SUPER + ALT + 1` | Switch to group window 1 |
| `SUPER + ALT + 2` | Switch to group window 2 |
| `SUPER + ALT + 3` | Switch to group window 3 |
| `SUPER + ALT + 4` | Switch to group window 4 |
| `SUPER + ALT + 5` | Switch to group window 5 |
| `SUPER + ALT + DOWN` | Move window to group on bottom |
| `SUPER + ALT + F` | Full width |
| `SUPER + ALT + G` | Move active window out of group |
| `SUPER + ALT + LEFT` | Move window to group on left |
| `SUPER + ALT + RIGHT` | Move window to group on right |
| `SUPER + ALT + TAB` | Next window in group |
| `SUPER + ALT + UP` | Move window to group on top |
| `SUPER + CTRL + F` | Tiled full screen |
| `SUPER + CTRL + LEFT` | Move grouped window focus left |
| `SUPER + CTRL + RIGHT` | Move grouped window focus right |
| `SUPER + SHIFT + -` | Shrink window up |
| `SUPER + SHIFT + =` | Expand window down |
| `SUPER + SHIFT + BACKSPACE` | Toggle window gaps |
| `SUPER + SHIFT + DOWN` | Swap window down |
| `SUPER + SHIFT + LEFT` | Swap window to the left |
| `SUPER + SHIFT + RIGHT` | Swap window to the right |
| `SUPER + SHIFT + UP` | Swap window up |
| `CTRL + ALT + SHIFT + TAB` | Focus on previous monitor |
| `SUPER + ALT + SHIFT + TAB` | Previous window in group |

### Workspaces

| Keys | What it does |
|------|--------------|
| `SUPER + 0` | Switch to workspace 10 |
| `SUPER + 1` | Switch to workspace 1 |
| `SUPER + 2` | Switch to workspace 2 |
| `SUPER + 3` | Switch to workspace 3 |
| `SUPER + 4` | Switch to workspace 4 |
| `SUPER + 5` | Switch to workspace 5 |
| `SUPER + 6` | Switch to workspace 6 |
| `SUPER + 7` | Switch to workspace 7 |
| `SUPER + 8` | Switch to workspace 8 |
| `SUPER + 9` | Switch to workspace 9 |
| `SUPER + L` | Toggle workspace layout |
| `SUPER + S` | Toggle scratchpad |
| `SUPER + TAB` | Next workspace |
| `SUPER + ALT + S` | Move window to scratchpad |
| `SUPER + CTRL + TAB` | Former workspace |
| `SUPER + SHIFT + 0` | Move window to workspace 10 |
| `SUPER + SHIFT + 1` | Move window to workspace 1 |
| `SUPER + SHIFT + 2` | Move window to workspace 2 |
| `SUPER + SHIFT + 3` | Move window to workspace 3 |
| `SUPER + SHIFT + 4` | Move window to workspace 4 |
| `SUPER + SHIFT + 5` | Move window to workspace 5 |
| `SUPER + SHIFT + 6` | Move window to workspace 6 |
| `SUPER + SHIFT + 7` | Move window to workspace 7 |
| `SUPER + SHIFT + 8` | Move window to workspace 8 |
| `SUPER + SHIFT + 9` | Move window to workspace 9 |
| `SUPER + SHIFT + TAB` | Previous workspace |
| `SUPER + ALT + SHIFT + 0` | Move window silently to workspace 10 |
| `SUPER + ALT + SHIFT + 1` | Move window silently to workspace 1 |
| `SUPER + ALT + SHIFT + 2` | Move window silently to workspace 2 |
| `SUPER + ALT + SHIFT + 3` | Move window silently to workspace 3 |
| `SUPER + ALT + SHIFT + 4` | Move window silently to workspace 4 |
| `SUPER + ALT + SHIFT + 5` | Move window silently to workspace 5 |
| `SUPER + ALT + SHIFT + 6` | Move window silently to workspace 6 |
| `SUPER + ALT + SHIFT + 7` | Move window silently to workspace 7 |
| `SUPER + ALT + SHIFT + 8` | Move window silently to workspace 8 |
| `SUPER + ALT + SHIFT + 9` | Move window silently to workspace 9 |
| `SUPER + ALT + SHIFT + DOWN` | Move workspace to down monitor |
| `SUPER + ALT + SHIFT + LEFT` | Move workspace to left monitor |
| `SUPER + ALT + SHIFT + RIGHT` | Move workspace to right monitor |
| `SUPER + ALT + SHIFT + UP` | Move workspace to up monitor |

### Mouse & scroll

| Keys | What it does |
|------|--------------|
| `SUPER + LEFT DRAG` | Move window |
| `SUPER + RIGHT DRAG` | Resize window |
| `SUPER + SCROLL DOWN` | Scroll active workspace forward |
| `SUPER + SCROLL UP` | Scroll active workspace backward |
| `SUPER + ALT + SCROLL DOWN` | Next window in group |
| `SUPER + ALT + SCROLL UP` | Previous window in group |

### Clipboard

| Keys | What it does |
|------|--------------|
| `SUPER + C` | Universal copy |
| `SUPER + V` | Universal paste |
| `SUPER + X` | Universal cut |
| `SUPER + CTRL + V` | Clipboard manager |

### Screenshots

| Keys | What it does |
|------|--------------|
| `PRINT` | Screenshot (region) |
| `ALT + PRINT` | Screenshot (window) |
| `SHIFT + PRINT` | Screenshot (output) |
| `SUPER + PRINT` | Color picker |

### Notifications

| Keys | What it does |
|------|--------------|
| `SUPER + ,` | Dismiss last notification |
| `SUPER + ALT + ,` | Invoke last notification |
| `SUPER + CTRL + ,` | Toggle silencing notifications |
| `SUPER + SHIFT + ,` | Dismiss all notifications |
| `SUPER + ALT + SHIFT + ,` | Restore last notification |

### Media & hardware

| Keys | What it does |
|------|--------------|
| `XF86AudioLowerVolume` | Volume down |
| `XF86AudioMicMute` | Mute microphone |
| `XF86AudioMute` | Mute |
| `XF86AudioNext` | Next track |
| `XF86AudioPause` | Pause |
| `XF86AudioPlay` | Play |
| `XF86AudioPrev` | Previous track |
| `XF86AudioRaiseVolume` | Volume up |
| `XF86Calculator` | Calculator |
| `XF86KbdBrightnessDown` | Keyboard brightness down |
| `XF86KbdBrightnessUp` | Keyboard brightness up |
| `XF86KbdLightOnOff` | Keyboard backlight cycle |
| `XF86MonBrightnessDown` | Brightness down |
| `XF86MonBrightnessUp` | Brightness up |
| `XF86PowerOff` | Power menu |
| `XF86TouchpadOff` | Disable touchpad |
| `XF86TouchpadOn` | Enable touchpad |
| `XF86TouchpadToggle` | Toggle touchpad |
| `ALT + XF86AudioLowerVolume` | Volume down precise |
| `ALT + XF86AudioRaiseVolume` | Volume up precise |
| `ALT + XF86MonBrightnessDown` | Brightness down precise |
| `ALT + XF86MonBrightnessUp` | Brightness up precise |
| `SHIFT + XF86MonBrightnessDown` | Brightness minimum |
| `SHIFT + XF86MonBrightnessUp` | Brightness maximum |
| `SUPER + XF86AudioMute` | Switch audio output |

## Dialogs & menus

| Keys | What it does |
|------|--------------|
| `type` | Filter the list; every word has to match ("tcp listen 22", "rmt" finds Remote) |
| `ENTER` | Pick the highlighted row or tile / submit the form |
| `ESC` | Cancel and close |
| `CLICK OUTSIDE` | Close the dialog (same as Esc) |
| `UP / DOWN` | Move through a list |
| `PAGE UP / DOWN` | Move ten rows in a list |
| `ARROWS` | Move the cursor across tiles |
| `SPACE` | Toggle a row in a multi-select list (SHIFT / CTRL + arrows select ranges) |
| `TAB` | Move between the fields of a form |
| `CTRL + ENTER` | Submit from a multi-line text box (plain Enter is a newline) |
| `BACKSPACE` | Back, on tiles, a list or an empty search (only when the dialog has a Back button) |
| `ALT + LEFT` | Back, from anywhere in the dialog (only when it has a Back button) |

## Shell (fish)

| Keys | What it does |
|------|--------------|
| `TAB` | fzf over completions; on `cd` and on any `**` token it searches recursively |
| `SHIFT + TAB` | fzf's own completer (also expands `**`) |
| `CTRL + R` | Search history with atuin (directory, exit code and time per command) |
| `CTRL + T` | Pick files with fzf and insert the paths |
| `ALT + C` | Pick a directory with fzf and cd into it |
| `ALT + S` | Put sudo at the start of the command (again to remove it) |
| `ALT + SHIFT + S` | Pick an SSH host with fzf and connect (fssh) |
| `!!` | Expands to the last command, e.g. `sudo !!` |
| `!$` | Expands to the last argument of the last command |
| `RIGHT / CTRL + F` | Accept the grey autosuggestion |
| `ALT + RIGHT` | Accept one word of the autosuggestion |

## Terminal (kitty)

| Keys | What it does |
|------|--------------|
| `F11` | Toggle fullscreen |
| `CTRL + INSERT` | Copy |
| `SHIFT + INSERT` | Paste |
| `SHIFT + RETURN` | Send Escape + Return: a newline in apps that use it (Claude Code) |

## Keyboard

| Keys | What it does |
|------|--------------|
| `CAPS LOCK` | Compose key (type accented and special characters); layouts us / cz are switched from the waybar indicator |

## Launcher

| Keys | What it does |
|------|--------------|
| `= 2+2` | Calculator: Enter copies the result ("5 ft to cm" converts units) |
| `. report` | Find files and folders under ~ : Enter opens them |
| `@ gtk4` | Web search: one row per engine (spot-config/websearch.conf) |
| `> htop` | Run a command (it completes from your PATH) |
| `>> htop` | Run a command in a terminal |

## Waybar

| Keys | What it does |
|------|--------------|
| `CLICK` | CPU: Open btop in a floating terminal |
| `CLICK` | Network: Open impala in a floating terminal |
| `CLICK` | Battery: Open jolt in a floating terminal |
| `CLICK` | Bluetooth: Open bluetui in a floating terminal |
| `CLICK` | Volume: Open wiremix in a floating terminal |
| `RIGHT CLICK` | Volume: Mute / unmute |
| `CLICK` | Logo: Power menu |
| `CLICK` | Sockets: Sockets table (every socket) |
| `RIGHT CLICK` | Sockets: Sockets table (listening only) |
| `CLICK` | Firewall: Firewall rules (add / edit / delete / enable) |
| `RIGHT CLICK` | Firewall: Quick firewall toggle (enable / disable / reload) |
| `CLICK` | Temps: Open s-tui in a floating terminal |
| `RIGHT CLICK` | Temps: spot --page temps ~/.config/spot/arch-menu.toml |
| `CLICK` | Idle lock: Toggle locking on idle |
| `CLICK` | Notifications: Toggle silencing notifications |
| `CLICK` | Updates: Run the system update in a terminal |
| `RIGHT CLICK` | Updates: Check for updates now |
| `CLICK` | Keyboard layout: Pick the keyboard layout |
| `CLICK` | Workspace buttons: switch to that workspace |

## Terminal UIs

| Keys | What it does |
|------|--------------|
| `TAB` | fzf pickers (install / remove): mark several, ENTER confirms |
| `SPACE` | gum menus: toggle an entry in a multi-select, ENTER confirms |
