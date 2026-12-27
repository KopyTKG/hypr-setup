-- See https://wiki.hypr.land/Configuring/Core/Monitors/
-- List current monitors and resolutions possible: hyprctl monitors
-- You must relaunch Hyprland after changing any envs (use Super+Esc, then Relaunch)

-- Optimized for retina-class 2x displays, like 13" 2.8K, 27" 5K, 32" 6K.
if require("machine").laptop then
  hl.env("GDK_SCALE", "2")
  hl.monitor({ output = "", mode = "2560x1600@60", position = "auto", scale = 1.3333334 })
  hl.monitor({ output = "DP-1", mode = "preferred", position = "auto", scale = 1.3333334 })
else
  -- A desktop: the monitors chosen with bin/arch-monitors are in the kept layout, read
  -- below; this is for one that is not in it.
  hl.env("GDK_SCALE", "1")
  hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })
end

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
-- or "<name> off [vrr]". Nothing in it is run, and a line that is not exactly
-- that is skipped. So that a layout can never leave every screen dark (a monitor
-- unplugged since, a name that is not there, a mod's mistake):
--   - the laptop's own panel (eDP, LVDS, DSI) is never turned off here, so
--     "External only" comes back at start as both screens on;
--   - another monitor is turned off only when the layout has the laptop's
--     panel on and mirroring none;
--   - a mirror is kept only of a monitor the layout has on and mirroring none.
-- Once the file exists (an empty one is a Reset), the layout the old
-- arch-display saved (~/.config/hypr/display.lua) no longer counts.
local function internal(name)
  return name:match("^eDP") or name:match("^LVDS") or name:match("^DSI")
end

local function kept_layout()
  local home = os.getenv("HOME")
  local ok, f = pcall(function() return home and io.open(home .. "/.local/state/hypr-display/layout") end)
  if not ok or not f then return false end
  local on, off, lit, panel = {}, {}, {}, false
  for line in f:lines() do
    local name, rest = line:match("^([%w_.%-]+) (.+)$")
    if name and (rest == "off" or rest:match("^off [012]$")) then
      if not internal(name) then off[#off + 1] = name end
    elseif name then
      local mode, x, y, scale, transform, vrr, mirror =
        rest:match("^(%d+x%d+@[%d.]+) (%-?%d+) (%-?%d+) ([%d.]+) ([0-7]) ([012%-]) ([%w_.%-]+)$")
      scale = tonumber(scale)
      if mode and scale and scale >= 0.5 and scale <= 4 then
        local r = { output = name, mode = mode, position = x .. "x" .. y, scale = scale,
          transform = tonumber(transform), mirror = "", disabled = false }  -- else one that is off stays off
        if vrr ~= "-" then r.vrr = tonumber(vrr) end
        if mirror ~= "-" then r.mirror = mirror else lit[name] = true end
        if mirror == "-" and internal(name) then panel = true end
        on[#on + 1] = r
      end
    end
  end
  f:close()
  for _, r in ipairs(on) do
    if r.mirror == "" or (lit[r.mirror] and r.mirror ~= r.output) then hl.monitor(r) end
  end
  if panel then
    for _, name in ipairs(off) do hl.monitor({ output = name, disabled = true }) end
  end
  return true
end

if not kept_layout() then
  pcall(require, "display")
end
