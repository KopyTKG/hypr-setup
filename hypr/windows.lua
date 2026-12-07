-- Custom window rules

-- All arch-* terminal windows (installers + TUI control panels) float centered
hl.window_rule({ match = { class = "arch-.*" }, float = true, center = true, size = { 1400, 900 } })

-- keycap (SUPER+F1), the keybinds on a keyboard: floating, centred, at its own size.
hl.window_rule({ match = { class = "^app\\.thekrew\\.keycap$" }, float = true, center = true })

-- The password extensions' popups as windows (the desktop mod's passwords): small, floating, centred.
hl.window_rule({ match = { class = "^chrome-(mhajlicjhgoofheldnmollgbgjheenbi|ljbdflkioncfbcncbnijleofalpakhlf)__.*popup\\.html-Default$" }, float = true, center = true, size = { 400, 640 } })

-- Steam games auto-fullscreen so they draw above the floating Steam client window
hl.window_rule({ match = { class = "steam_app_.*" }, fullscreen = true })

-- Keep the Steam client window on its own workspace so it never sits over a game
hl.window_rule({ match = { class = "steam", title = "Steam" }, workspace = "9 silent" })
