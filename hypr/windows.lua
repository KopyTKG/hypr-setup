-- Custom window rules

-- All arch-* terminal windows (installers + TUI control panels) float centered
hl.window_rule({ match = { class = "arch-.*" }, float = true, center = true, size = { 1400, 900 } })

-- keycap (SUPER+F1), the keybinds on a keyboard: floating, centred, at its own size.
hl.window_rule({ match = { class = "^app\\.thekrew\\.keycap$" }, float = true, center = true })

-- spot manage (SUPER+SHIFT+S): approve and switch widgets and mods; floating, centred
hl.window_rule({ match = { class = "^dev\\.kopy\\.spot\\.manage$" }, float = true, center = true, size = { 1200, 800 } })

-- The password extensions' popups as windows (the desktop mod's passwords): small, floating, centred.
hl.window_rule({ match = { class = "^chrome-(mhajlicjhgoofheldnmollgbgjheenbi|ljbdflkioncfbcncbnijleofalpakhlf)__.*popup\\.html-Default$" }, float = true, center = true, size = { 400, 640 } })

-- Steam games auto-fullscreen so they draw above the Steam client window
hl.window_rule({ match = { class = "steam_app_.*" }, fullscreen = true })

-- The games workspace (SUPER+`, not on the bar): a game opens there and takes you
-- with it. Steam has no rule, so it opens where you are, apart from the game.
hl.window_rule({ match = { class = "steam_app_.*|gamescope" }, workspace = "name:games" })

-- Games outside Steam (EA's, through Lutris) are named after their .exe: the same
-- for them, but not for the launchers and Wine's own windows, tagged first
hl.window_rule({ match = { class = "(?i)(eadesktop|ealauncher|ealaunchhelper|eaappinstaller|link2ea|explorer|winecfg)\\.exe" }, tag = "+launcher" })
hl.window_rule({ match = { class = "(?i).*\\.exe", tag = "negative:launcher" }, workspace = "name:games" })

-- Workspace 6 is for calls and chat
hl.window_rule({ match = { class = "dev.vencord.Vesktop|vesktop|discord|teams-for-linux|.*[Tt]eam[Ss]peak.*" }, workspace = "6" })
