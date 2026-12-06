-- display: the monitors, through spot's Hyprland actions (spot >= 0.14.3).
--
-- Requests (spot-config/display.toml, keybinds):
--   spot call display.layout <how>       extend-right, extend-left, extend-top,
--                                        extend-bottom (extend is extend-right),
--                                        mirror, internal (the laptop only),
--                                        external (the external ones only)
--   spot call display.set "<monitor> <what> <value>"
--                                        what: mode, scale, transform, vrr
--   spot call display.reset              forget the layout, reload Hyprland's config
-- For the display menu's pages (ask, with the monitor picked as args[1]):
--   display.monitors                     the monitors that are on
--   display.modes / scales / rotations / syncs   a monitor's choices; each key
--                                        is "<monitor> <what> <value>", for set
--
-- The layout is kept in ~/.local/state/hypr-display/layout, one monitor a line:
--   <name> <mode> <x> <y> <scale> <transform> <vrr 0-2 or -> <mirror or ->
--   <name> off
-- hypr/monitors.lua reads it at start and on every reload. It is data: Hyprland
-- runs nothing of it.

local unpack = table.unpack or unpack -- Lua 5.1 (gopher-lua) has only unpack

local function act(what, args) return spot.act(what, args or {}) end

local function tell(title, body)
  pcall(function() spot.act("notify.send", { title = title, body = body }) end)
end

-- A request that fails says why, as a notification too: a keybind or a menu
-- entry shows no error.
local function said(f)
  return function(a)
    local ok, r = pcall(f, a)
    if not ok then
      local why = (tostring(r):gsub("^%S-:%d+: ", ""))
      tell("Display", why:sub(1, 900))
      error(why, 0)
    end
    return r
  end
end

local function monitors() return act("hyprland.read.monitors") end

local function internal_of(ms)
  for _, m in ipairs(ms) do
    if m.name:match("^eDP") or m.name:match("^LVDS") or m.name:match("^DSI") then return m end
  end
  return ms[1]
end

local function by_name(ms, name)
  for _, m in ipairs(ms) do
    if m.name == name then return m end
  end
  error("no monitor " .. tostring(name))
end

-- Pixels of its mode, as the panel has them (not rotated).
local function pixels(m)
  local w, h = m.mode:match("^(%d+)x(%d+)@")
  return tonumber(w) or 0, tonumber(h) or 0
end

-- Its size in layout pixels: rotated, and divided by the scale.
local function logical(m)
  local w, h = pixels(m)
  if m.transform % 2 == 1 then w, h = h, w end
  local s = m.scale > 0 and m.scale or 1
  return math.floor(w / s + 0.5), math.floor(h / s + 0.5)
end

local function live(m) return m.enabled and m.mirror == "" end

-- --- what is kept ----------------------------------------------------------

-- The adaptive sync spot last set for each monitor: Hyprland says whether it
-- is on, not which of 0-2.
local function kept_vrr()
  local v = {}
  local text = spot.read("~/.local/state/hypr-display/layout")
  for line in (text or ""):gmatch("[^\n]+") do
    local name, vrr = line:match("^(%S+) %S+ %S+ %S+ %S+ %S+ ([012]) %S+$")
    if not name then name, vrr = line:match("^(%S+) off ([012])$") end
    if name then v[name] = vrr end
  end
  return v
end

local function keep(vrr_now)
  local vrr = kept_vrr()
  for k, v in pairs(vrr_now or {}) do vrr[k] = v end
  local lines = {}
  for _, m in ipairs(monitors()) do
    if not m.enabled then
      lines[#lines + 1] = m.name .. " off" .. (vrr[m.name] and (" " .. vrr[m.name]) or "")
    else
      lines[#lines + 1] = ("%s %s %d %d %.6f %d %s %s"):format(m.name, m.mode, m.position[1], m.position[2],
        m.scale, m.transform, vrr[m.name] or "-", m.mirror ~= "" and m.mirror or "-")
    end
  end
  local ok, err = spot.write("~/.local/state/hypr-display/layout", table.concat(lines, "\n") .. "\n")
  if not ok then error("the layout is set, but could not be kept: " .. tostring(err)) end
end

-- Every rule spot sends is the monitor's whole rule, and one without vrr
-- puts back Hyprland's default: the adaptive sync kept for it goes with each.
local function mset(args)
  if not args.disabled and args.vrr == nil then
    local v = kept_vrr()[args.monitor]
    if v then args.vrr = tonumber(v) end
  end
  return act("hyprland.monitor.set", args)
end

-- --- layouts ----------------------------------------------------------------

-- Every monitor on and mirroring none, each out of the way of the others, so
-- that its size can be read; then placed in a row along the axis, in order.
local function row(order, horizontal)
  for i, m in ipairs(order) do
    if not live(m) then mset({ monitor = m.name, mirror = "none", position = { 8000 + 2000 * i, 0 } }) end
  end
  local ms = monitors()
  local at = 0
  for _, o in ipairs(order) do
    local m = by_name(ms, o.name)
    local w, h = logical(m)
    mset({ monitor = m.name, position = horizontal and { at, 0 } or { 0, at } })
    at = at + (horizontal and w or h)
  end
end

local function externals(ms, inside)
  local out = {}
  for _, m in ipairs(ms) do
    if m.name ~= inside.name then out[#out + 1] = m end
  end
  if #out == 0 then error("no external monitor connected") end
  return out
end

-- After a change of one monitor's size, the monitors that are on and not
-- mirroring are packed again along the axis they lie on, in their order, so
-- that there is no gap and no overlap.
local function regrid()
  local ms = {}
  for _, m in ipairs(monitors()) do
    if live(m) then ms[#ms + 1] = m end
  end
  if #ms < 2 then return end
  local minx, maxx, miny, maxy = math.huge, -math.huge, math.huge, -math.huge
  for _, m in ipairs(ms) do
    minx, maxx = math.min(minx, m.position[1]), math.max(maxx, m.position[1])
    miny, maxy = math.min(miny, m.position[2]), math.max(maxy, m.position[2])
  end
  local axis = (maxx - minx >= maxy - miny) and 1 or 2
  table.sort(ms, function(a, b) return a.position[axis] < b.position[axis] end)
  local at = ms[1].position[axis]
  for _, m in ipairs(ms) do
    local w, h = logical(m)
    if m.position[axis] ~= at then
      local p = { m.position[1], m.position[2] }
      p[axis] = at
      mset({ monitor = m.name, position = p })
    end
    at = at + (axis == 1 and w or h)
  end
end

local LAYOUTS = {
  ["extend-right"] = function(ms, inside, ext) row({ inside, unpack(ext) }, true) end,
  ["extend-left"] = function(ms, inside, ext) local o = { unpack(ext) }; o[#o + 1] = inside; row(o, true) end,
  ["extend-bottom"] = function(ms, inside, ext) row({ inside, unpack(ext) }, false) end,
  ["extend-top"] = function(ms, inside, ext) local o = { unpack(ext) }; o[#o + 1] = inside; row(o, false) end,
  mirror = function(ms, inside, ext)
    row({ inside }, true)
    for _, m in ipairs(ext) do mset({ monitor = m.name, mirror = inside.name }) end
  end,
  internal = function(ms, inside, ext)
    row({ inside }, true)
    for _, m in ipairs(ext) do
      if m.enabled then mset({ monitor = m.name, disabled = true }) end
    end
  end,
  external = function(ms, inside, ext)
    row(ext, true)
    if inside.enabled then mset({ monitor = inside.name, disabled = true }) end
  end,
}
LAYOUTS.extend = LAYOUTS["extend-right"]

local NAMES = { ["extend-right"] = "Extended to the right", ["extend-left"] = "Extended to the left",
  ["extend-top"] = "Extended above", ["extend-bottom"] = "Extended below", extend = "Extended",
  mirror = "Mirrored", internal = "Laptop only", external = "External only" }

local function layout(a)
  local how = a[1]
  local f = LAYOUTS[how or ""]
  if not f then error("layout: extend, extend-right, -left, -top, -bottom, mirror, internal or external, not " .. tostring(how)) end
  local ms = monitors()
  local inside = internal_of(ms)
  local ok, err = pcall(f, ms, inside, externals(ms, inside))
  if not ok then
    -- Half done: a monitor turned on out of the way is packed back beside
    -- the others, and what is now is kept.
    pcall(regrid)
    pcall(keep)
    error(err, 0)
  end
  keep()
  tell("Display", NAMES[how])
  return how
end

local WHAT = { mode = "Resolution", scale = "Scale", transform = "Rotation", vrr = "Adaptive sync" }

local function set(a)
  local name, what, value = (a[1] or ""):match("^(%S+) (%S+) (%S+)$")
  if not name or not WHAT[what] then error("set: \"<monitor> mode|scale|transform|vrr <value>\", not " .. tostring(a[1])) end
  local args = { monitor = name }
  if what == "mode" then args.mode = value else args[what] = tonumber(value) end
  if what ~= "mode" and not args[what] then error("set " .. what .. ": not a number: " .. value) end
  if not by_name(monitors(), name).enabled then
    error(name .. " is off: turn it on with a layout first")
  end
  -- Even when Hyprland applies something else (a scale it nudges to fit),
  -- the monitors are packed again and what is now is kept.
  local ok, err = pcall(mset, args)
  if what ~= "vrr" then pcall(regrid) end
  keep(ok and what == "vrr" and { [name] = value } or nil)
  if not ok then error(err, 0) end
  tell("Display", ("%s of %s: %s"):format(WHAT[what], name, value))
  return value
end

local function reset()
  local ok, err = spot.write("~/.local/state/hypr-display/layout", "")
  if not ok then error("the layout could not be forgotten: " .. tostring(err)) end
  act("hyprland.reload")
  tell("Display", "Back to monitors.lua's rules")
  return "reset"
end

-- --- the menu's choices -------------------------------------------------------

local function on_monitors()
  local rows = {}
  for _, m in ipairs(monitors()) do
    if m.enabled then
      rows[#rows + 1] = { label = ("%s  %s  ×%s%s"):format(m.name, m.mode, (("%.2f"):format(m.scale):gsub("%.?0+$", "")),
        m.mirror ~= "" and ("  mirrors " .. m.mirror) or ""), key = m.name }
    end
  end
  return rows
end

local function gcd(a, b)
  while b ~= 0 do a, b = b, a % b end
  return a
end

-- Scales Hyprland takes for a monitor at its mode: both logical sizes whole
-- pixels (else it nudges them), between 1 and 3, round-looking (a whole number
-- of quarters, twelfths or twentieths), each once.
local function scales_of(m)
  local w, h = pixels(m)
  local out, seen = {}, {}
  if w == 0 or h == 0 then return out end
  local step = math.floor(w / gcd(w, h))
  for lw = step, w, step do
    local s = w / lw
    local nice = false
    for _, k in ipairs({ 4, 12, 20 }) do
      if math.abs(s * k - math.floor(s * k + 0.5)) < 0.002 then nice = true end
    end
    local key = ("%.3f"):format(s)
    if s >= 1 and s <= 3 and (lw * h) % w == 0 and nice and not seen[key] then
      seen[key] = true
      out[#out + 1] = { s = s, w = lw, h = math.floor(lw * h / w) }
    end
  end
  table.sort(out, function(a, b) return a.s < b.s end)
  return out
end

local function choices(what)
  return function(a)
    local m = by_name(monitors(), a[1])
    local rows = {}
    local function add(label, value, now)
      rows[#rows + 1] = { label = label .. (now and "   (now)" or ""), key = ("%s %s %s"):format(m.name, what, value) }
    end
    if what == "mode" then
      local seen = {}
      for _, mode in ipairs(m.modes) do
        if not seen[mode] then seen[mode] = true; add(mode, mode, mode == m.mode) end
      end
    elseif what == "scale" then
      for _, s in ipairs(scales_of(m)) do
        add(("%s   %dx%d"):format((("%.4f"):format(s.s):gsub("%.?0+$", "")), s.w, s.h), ("%.6f"):format(s.s), math.abs(s.s - m.scale) < 0.001)
      end
    elseif what == "transform" then
      for i, l in ipairs({ "Normal", "90°", "180°", "270°" }) do add(l, i - 1, m.transform == i - 1) end
    else
      local vrr = kept_vrr()[m.name]
      for i, l in ipairs({ "Off", "Always on", "Fullscreen only" }) do add(l, i - 1, vrr == tostring(i - 1)) end
    end
    return rows
  end
end

spot.on("layout", said(layout))
spot.on("set", said(set))
spot.on("reset", said(reset))
spot.on("monitors", said(on_monitors))
spot.on("modes", said(choices("mode")))
spot.on("scales", said(choices("scale")))
spot.on("rotations", said(choices("transform")))
spot.on("syncs", said(choices("vrr")))
