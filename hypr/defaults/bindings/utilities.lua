local exec = hl.dsp.exec_cmd

local laptop = require("machine").laptop -- battery and panel keys: not on a desktop

local function bind(keys, action, desc, opts)
  opts = opts or {}
  opts.description = desc
  hl.bind(keys, action, opts)
end

-- ==== Menus & system ====
-- Menus
bind("SUPER + SPACE", exec "spot launcher", "Launch apps")
bind("ALT + F2", exec "spot run", "Run a command")
bind("SUPER + CTRL + E", exec "spot ~/.config/spot/emoji.toml", "Emoji picker")
bind("SUPER + ESCAPE", exec "spot ~/.config/spot/power.toml", "Power menu")
bind(
  "XF86PowerOff",
  exec "spot ~/.config/spot/power.toml",
  "Power menu",
  { locked = true }
)
bind("XF86Calculator", exec "arch-floatterm arch-qalc qalc", "Calculator")

-- ==== Toggles ====
-- Aesthetics
bind("SUPER + SHIFT + SPACE", exec "spot call desktop.waybar", "Toggle top bar")
bind(
  "SUPER + BACKSPACE",
  exec "spot call desktop.opaque",
  "Toggle window transparency"
)
bind(
  "SUPER + SHIFT + BACKSPACE",
  exec "spot call desktop.gaps",
  "Toggle window gaps"
)

-- ==== Notifications ====
-- Notifications
bind("SUPER + COMMA", exec "makoctl dismiss", "Dismiss last notification")
bind(
  "SUPER + SHIFT + COMMA",
  exec "makoctl dismiss --all",
  "Dismiss all notifications"
)
bind(
  "SUPER + CTRL + COMMA",
  exec "spot call desktop.silence",
  "Toggle silencing notifications"
)
bind("SUPER + ALT + COMMA", exec "makoctl invoke", "Invoke last notification")
bind(
  "SUPER + SHIFT + ALT + COMMA",
  exec "makoctl restore",
  "Restore last notification"
)

-- ==== Toggles ====
-- Toggles
bind(
  "SUPER + CTRL + I",
  exec "spot call desktop.idle",
  "Toggle locking on idle"
)
bind(
  "SUPER + CTRL + N",
  exec "spot call desktop.nightlight",
  "Toggle nightlight"
)
if laptop then
  bind(
    "SUPER + CTRL + Delete",
    exec "spot call desktop.internal",
    "Toggle laptop display"
  )
end

-- ==== Screenshots ====
-- Captures
bind("PRINT", exec "hyprshot -m region", "Screenshot (region)")
bind("ALT + PRINT", exec "hyprshot -m window", "Screenshot (window)")
bind("SHIFT + PRINT", exec "hyprshot -m output", "Screenshot (output)")
bind("SUPER + PRINT", exec "pkill hyprpicker || hyprpicker -a", "Color picker")

-- ==== Menus & system ====
-- Waybar-less information
bind(
  "SUPER + CTRL + ALT + T",
  exec [[notify-send -u low "$(date +"%A %H:%M  ·  %d %B %Y  ·  Week %V")"]],
  "Show time"
)
if laptop then
  bind(
    "SUPER + CTRL + ALT + B",
    exec "spot call battery.status",
    "Show battery remaining"
  )
end

-- Control panels (TUI, in floating terminal)
bind(
  "SUPER + CTRL + A",
  exec "arch-floatterm arch-wiremix wiremix",
  "Audio controls"
)
bind(
  "SUPER + CTRL + B",
  exec "arch-floatterm arch-bluetui sh -c 'rfkill unblock bluetooth; exec bluetui'",
  "Bluetooth controls"
)
bind(
  "SUPER + CTRL + W",
  exec "arch-floatterm arch-impala sh -c 'rfkill unblock wifi; exec impala'",
  "Wifi controls"
)
if laptop then
  bind(
    "SUPER + CTRL + P",
    exec "arch-floatterm arch-jolt jolt",
    "Battery / power"
  )
end
bind("SUPER + CTRL + T", exec "arch-floatterm arch-btop btop", "Activity")

-- ==== Display ====
-- Zoom
bind("SUPER + CTRL + Z", function()
  hl.config { cursor = { zoom_factor = hl.get_config "cursor.zoom_factor" + 1 } }
end, "Zoom in")
bind("SUPER + CTRL + X", function()
  hl.config {
    cursor = {
      zoom_factor = math.max(1, hl.get_config "cursor.zoom_factor" - 1),
    },
  }
end, "Zoom out")
bind("SUPER + CTRL + ALT + Z", function()
  hl.config { cursor = { zoom_factor = 1 } }
end, "Reset zoom")

-- ==== Menus & system ====
-- Lock system
bind("SUPER + CTRL + L", exec "hyprlock", "Lock system")
