-- See https://wiki.hypr.land/Configuring/Core/Monitors/
-- List current monitors and resolutions possible: hyprctl monitors
-- You must relaunch Hyprland after changing any envs (use Super+Esc, then Relaunch)

-- Optimized for retina-class 2x displays, like 13" 2.8K, 27" 5K, 32" 6K.
hl.env("GDK_SCALE", "2")
hl.monitor({ output = "", mode = "2560x1600@60", position = "auto", scale = 1.3333334 })
hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1.3333334 })

-- Good compromise for 27" or 32" 4K monitors (but fractional!)
-- hl.env("GDK_SCALE", "1.75")
-- hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1.666667 })

-- Straight 1x setup for low-resolution displays like 1080p or 1440p
-- hl.env("GDK_SCALE", "1")
-- hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

-- Example for Framework 13 w/ 6K XDR Apple display
-- hl.monitor({ output = "DP-5", mode = "6016x3384@60", position = "auto", scale = 2 })
-- hl.monitor({ output = "eDP-1", mode = "2880x1920@120", position = "auto", scale = 2 })

-- The layout the display spot mod keeps (Menu > Display > Monitors, SUPER+SHIFT+P);
-- it overrides the rules above. It is data, read here line by line: a monitor
-- per line, "<name> <mode> <x> <y> <scale> <transform> <vrr 0-2 or -> <mirror or ->"
-- or "<name> off". Nothing in it is run, and a line that is not exactly that is
-- skipped. A layout with every monitor off is not applied. Without it, the layout
-- the old arch-display saved (~/.config/hypr/display.lua) still counts.
local function kept_layout()
  local home = os.getenv("HOME")
  local f = home and io.open(home .. "/.local/state/hypr-display/layout")
  if not f then return false end
  local rules, on = {}, 0
  for line in f:lines() do
    local name, rest = line:match("^([%w_.%-]+) (.+)$")
    if name and rest == "off" then
      rules[#rules + 1] = { output = name, disabled = true }
    elseif name then
      local mode, x, y, scale, transform, vrr, mirror =
        rest:match("^(%d+x%d+@[%d.]+) (%-?%d+) (%-?%d+) ([%d.]+) ([0-7]) ([012%-]) ([%w_.%-]+)$")
      scale = tonumber(scale)
      if mode and scale and scale >= 0.5 and scale <= 4 then
        local r = { output = name, mode = mode, position = x .. "x" .. y, scale = scale,
          transform = tonumber(transform), mirror = "", disabled = false }  -- else one that is off stays off
        if vrr ~= "-" then r.vrr = tonumber(vrr) end
        if mirror ~= "-" then r.mirror = mirror end
        rules[#rules + 1] = r
        on = on + 1
      end
    end
  end
  f:close()
  if on == 0 then return false end
  for _, r in ipairs(rules) do
    hl.monitor(r)
  end
  return true
end

if not kept_layout() then
  pcall(require, "display")
end
