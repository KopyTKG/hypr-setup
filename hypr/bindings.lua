-- Application bindings
local exec = hl.dsp.exec_cmd

local terminal = "uwsm app -- ${TERMINAL:-xdg-terminal-exec}"
local browser = "zen-browser"

local function bind(keys, action, desc)
  hl.bind(keys, action, { description = desc })
end

-- ==== Menus & system ====
-- Keybinds: Hyprland's on a keyboard (keycap, TheKrewApp/keycap: `just install`; the
-- table instead while it is not installed), and the table of every keybind of the setup
-- (the keybinds spot mod)
bind(
  "SUPER + F1",
  exec "command -v keycap >/dev/null && exec keycap || exec spot ~/.config/spot/keybinds.toml",
  "Keybinds on a keyboard"
)
bind(
  "SUPER + SHIFT + F1",
  exec "spot ~/.config/spot/keybinds.toml",
  "Keybinds table"
)

bind(
  "SUPER + ALT + SPACE",
  exec "spot ~/.config/spot/arch-menu.toml",
  "Arch menu"
)
bind(
  "SUPER + SHIFT + P",
  exec "spot ~/.config/spot/display.toml",
  "Display settings"
)

-- ==== Windows ====
-- Cleanup: drop defaults that get rebound below
hl.unbind "SUPER + T"
hl.unbind "SUPER + B"
hl.unbind "SUPER + F"
hl.unbind "SUPER + CTRL + A"
hl.unbind "SUPER + F11"
hl.unbind "SUPER + W"

-- Rebind fullscreen toggle
bind(
  "SUPER + F11",
  hl.dsp.window.fullscreen { mode = "fullscreen" },
  "Fullscreen"
)

-- Smart close: dismiss a spot dialog if one is showing, otherwise close the focused window.
-- spot --dismiss exits 1 when the daemon had none (spot 0.14.1), 3 when it could not say.
-- The window is closed only on 1 with no spot layer on screen: a password popup runs as
-- a process of its own, unknown to the daemon (Escape closes it), and a chained menu is
-- held a moment between dialogs; closing then would close the window under the popup.
bind(
  "SUPER + W",
  exec "spot --dismiss; [ $? -eq 1 ] && ! hyprctl layers | grep -q 'namespace: spot' && hyprctl dispatch 'hl.dsp.window.close()'",
  "Close (or dismiss a spot dialog)"
)

-- While keycap is open it puts Hyprland in this submap (and out of it when it
-- closes or loses the focus): Hyprland's other binds rest, so every key goes to
-- keycap, which shows what it does instead. SUPER+W alone is bound: it closes
-- keycap, and leaves the submap even if keycap is gone or stuck.
-- It stays below the hl.unbind "SUPER + W" above: unbind ignores submaps and
-- would drop this SUPER+W too, leaving a submap Hyprland refuses to enter.
hl.define_submap("keycap", function()
  hl.bind("SUPER + W", function()
    hl.dispatch(hl.dsp.submap "reset")
    hl.dispatch(exec "pkill -TERM -x keycap")
  end, { description = "Close keycap" })
end)

-- ==== Apps ====
-- Default
bind(
  "SUPER + T",
  exec(terminal .. ' --dir="$(arch-cmd-terminal-cwd)"'),
  "Terminal"
)
bind("SUPER + B", exec(browser), "Browser")
bind("SUPER + SHIFT + B", exec(browser .. " --incognito"), "Browser (private)")
bind(
  "SUPER + F",
  exec 'uwsm app -- dolphin --new-window "$(arch-cmd-terminal-cwd)"',
  "File manager (Dolphin)"
)
bind(
  "SUPER + SHIFT + F",
  exec 'arch-floatterm yazi yazi "$(arch-cmd-terminal-cwd)"',
  "File manager in the terminal (yazi)"
)

-- Apps
bind("SUPER + M", exec "spot call desktop.open spotify", "Music")
bind("SUPER + N", exec "uwsm-app -- xdg-terminal-exec nvim", "Editor")
bind("SUPER + D", exec "spot call desktop.open discord", "Discord")

-- Password extensions as floating windows over any webapp; again to close
-- (the desktop mod's passwords, applications/arch-passwords.desktop and arch-otp.desktop)
bind(
  "SUPER + ALT + P",
  exec "spot call desktop.passwords",
  "Passwords (Nextcloud extension popup)"
)
bind(
  "SUPER + ALT + O",
  exec "spot call desktop.passwords otp",
  "One-time codes (Nextcloud OTP popup)"
)

bind("SUPER + E", exec "spot call desktop.open thunderbird", "Email")
