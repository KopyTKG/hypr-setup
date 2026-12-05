-- desktop: the toggles of this setup, as spot's built-in actions (spot >= 0.12).
--
-- Requests (keybinds, the quick menu, waybar clicks):
--   spot call desktop.gaps                       window gaps on/off
--   spot call desktop.layout                     the workspace's layout: dwindle / scrolling
--   spot call desktop.touchpad [on|off]          toggle without an argument
--   spot call desktop.nightlight [on|off|<K>]    on is 4000 K, off 6000 K
--   spot call desktop.scale [next|prev]          the focused monitor's scaling
--   spot call desktop.internal [on|off]          the laptop display (eDP), toggled without
--   spot call desktop.pop                        float, size, centre and pin; again to put back
--   spot call desktop.idle [on|off]              locking on idle (hypridle.service)
--   spot call desktop.waybar [on|off]            the top bar (waybar.service)
--   spot call desktop.set <name> on|off          the same, for the quick menu's switches
--
-- Values (the quick menu's states, waybar):
--   desktop.gaps / touchpad / nightlight / idle / waybar   "on" or "off"
--   desktop.idle_bar                                       waybar JSON for custom/idle
local GAPS_ON, GAPS_OFF = { 5, 10 }, { 0, 0 }
local NIGHT_ON, NIGHT_OFF = 4000, 6000
local SCALES = { 1, 1.25, 1.6, 2, 3, 4 }
local POP_W, POP_H = 1300, 900

local function act(what, args) return spot.act(what, args or {}) end

local function tell(title)
  pcall(function() spot.act("notify.send", { title = title }) end)
end

local function onoff(b) return b and "on" or "off" end

-- The word a request was given: on, off, or nil to toggle.
local function wanted(a)
  local w = a and a[1]
  if w == nil or w == "" or w == "toggle" then return nil end
  if w ~= "on" and w ~= "off" then error("on, off or nothing to toggle, not " .. tostring(w)) end
  return w == "on"
end

local function refresh(name)
  pcall(function() spot.refresh(name) end)
end

-- --- gaps --------------------------------------------------------------------

local function gaps_on()
  local g = act("hyprland.read.look").gaps
  return not (g[1] == 0 and g[2] == 0)
end

local function gaps(want)
  if want == nil then want = not gaps_on() end
  act("hyprland.look.gaps", { set = want and GAPS_ON or GAPS_OFF })
  tell("Window gaps: " .. onoff(want))
  refresh("gaps")
  return onoff(want)
end

-- --- touchpad ----------------------------------------------------------------

local function touchpad_on()
  local pads = act("hyprland.read.devices").touchpads or {}
  if #pads == 0 then return nil end
  return pads[1].enabled ~= false
end

local function touchpad(want)
  local now = touchpad_on()
  if now == nil then tell("No touchpad detected") return "none" end
  if want == nil then want = not now end
  act("hyprland.input.touchpad", { state = onoff(want) })
  tell("Touchpad: " .. (want and "enabled" or "disabled"))
  refresh("touchpad")
  return onoff(want)
end

-- --- services: idle lock, bar, night light's daemon --------------------------

local function running(unit)
  return act("service.state", { unit = unit }) == "active"
end

local function service(unit, want, label)
  if want == nil then want = not running(unit) end
  act(want and "service.start" or "service.stop", { unit = unit })
  if label then tell(label .. ": " .. onoff(want)) end
  return onoff(want)
end

-- --- night light -------------------------------------------------------------
-- A toggle asks hyprsunset what it is at. The quick menu's state is the last
-- temperature set through this mod (the night light dialog sets it here too);
-- a daemon that was not running is at its own default, off.
local night = NIGHT_OFF

local function nightlight(arg)
  local k
  if arg == "on" then k = NIGHT_ON
  elseif arg == "off" then k = NIGHT_OFF
  elseif arg == nil or arg == "" or arg == "toggle" then
    k = NIGHT_ON   -- when hyprsunset is not running yet; a running one is asked below
  else
    k = tonumber(arg)
    if not k then error("nightlight: on, off, nothing to toggle, or a temperature") end
  end
  local function apply()
    act("hyprland.look.nightlight", { set = k })
    night = k
    tell("Nightlight: " .. (k == NIGHT_OFF and "off" or (k == NIGHT_ON and "on" or (k .. "K"))))
    refresh("nightlight")
  end
  if running("hyprsunset.service") then
    if arg == nil or arg == "" or arg == "toggle" then
      k = tonumber(act("hyprland.look.nightlight", { toggle = { NIGHT_OFF, NIGHT_ON } })) or NIGHT_OFF
      night = k
      tell("Nightlight: " .. (k == NIGHT_OFF and "off" or "on"))
      refresh("nightlight")
      return tostring(k)
    end
    apply()
    return tostring(k)
  end
  -- Started now: the unit is ready before hyprsunset listens. Try again a few
  -- times, a little later each.
  act("service.start", { unit = "hyprsunset.service" })
  night = NIGHT_OFF
  local tries = 0
  local function again()
    tries = tries + 1
    local ok, err = pcall(apply)
    if ok then return end
    if tries < 8 then spot.after(250, again) else tell("Nightlight: " .. tostring(err)) end
  end
  spot.after(250, again)
  return "starting"
end

-- --- monitors ----------------------------------------------------------------

local function focused()
  for _, m in ipairs(act("hyprland.read.monitors")) do
    if m.focused then return m end
  end
  error("no focused monitor")
end

local function scale(dir)
  local m = focused()
  local best, bd = 1, math.huge
  for i, s in ipairs(SCALES) do
    local d = math.abs(s - m.scale)
    if d < bd then best, bd = i, d end
  end
  local step = dir == "prev" and -1 or 1
  local s = SCALES[(best - 1 + step) % #SCALES + 1]
  local ok, err = pcall(function() return act("hyprland.monitor.scale", { monitor = m.name, set = s }) end)
  if not ok then tell("Display scaling: " .. tostring(err)) return tostring(m.scale) end
  tell("Display scaling: " .. s .. "x")
  return tostring(s)
end

local function internal(want)
  for _, m in ipairs(act("hyprland.read.monitors")) do
    if m.name:sub(1, 3) == "eDP" then
      if want == nil then want = not m.dpms end
      act("hyprland.monitor.dpms", { monitor = m.name, state = onoff(want) })
      tell("Laptop display: " .. onoff(want))
      return onoff(want)
    end
  end
  tell("No internal display detected")
  return "none"
end

-- --- pop-out window ----------------------------------------------------------

local function pop()
  local w = act("hyprland.read.window")
  if not w or not w.address then return "none" end
  if w.pinned then
    act("hyprland.window.pin", { window = w.address, state = "off" })
    act("hyprland.window.float", { window = w.address, state = "off" })
    return "back"
  end
  local m = focused()
  local mw, mh = m.mode:match("^(%d+)x(%d+)")
  mw, mh = math.floor(tonumber(mw) / m.scale), math.floor(tonumber(mh) / m.scale)
  local pw, ph = math.min(POP_W, mw), math.min(POP_H, mh)
  act("hyprland.window.float", { window = w.address, state = "on" })
  act("hyprland.window.size", { window = w.address, width = pw, height = ph })
  act("hyprland.window.move", { window = w.address, x = math.floor((mw - pw) / 2), y = math.floor((mh - ph) / 2) })
  act("hyprland.window.pin", { window = w.address, state = "on" })
  return "popped"
end

-- --- requests ----------------------------------------------------------------

local toggles = {
  gaps       = function(want) return gaps(want) end,
  touchpad   = function(want) return touchpad(want) end,
  idle       = function(want)
    local r = service("hypridle.service", want, "Idle lock")
    refresh("idle") refresh("idle_bar")
    return r
  end,
  waybar     = function(want) local r = service("waybar.service", want) refresh("waybar") return r end,
  nightlight = function(want) return nightlight(want == nil and nil or onoff(want)) end,
}

spot.on("gaps", function(a) return gaps(wanted(a)) end)
spot.on("touchpad", function(a) return touchpad(wanted(a)) end)
spot.on("idle", function(a) return toggles.idle(wanted(a)) end)
spot.on("waybar", function(a) return toggles.waybar(wanted(a)) end)
spot.on("nightlight", function(a) return nightlight(a[1]) end)
spot.on("internal", function(a) return internal(wanted(a)) end)
spot.on("scale", function(a) return scale(a[1]) end)
spot.on("pop", function() return pop() end)
spot.on("layout", function()
  local l = act("hyprland.look.layout", { toggle = { "dwindle", "scrolling" } })
  tell("Workspace layout: " .. tostring(l))
  return l
end)

spot.on("set", function(a)
  local f = toggles[a[1]]
  if not f then error("set: no switch " .. tostring(a[1])) end
  local want = wanted({ a[2] })
  if want == nil then error("set " .. a[1] .. ": on or off") end
  return f(want)
end)

-- --- values ------------------------------------------------------------------

spot.value("gaps", { ttl = 1000 }, function() return onoff(gaps_on()) end)
spot.value("touchpad", { ttl = 1000 }, function()
  local on = touchpad_on()
  return on == nil and "off" or onoff(on)
end)
spot.value("idle", { ttl = 1000 }, function() return onoff(running("hypridle.service")) end)
spot.value("waybar", { ttl = 1000 }, function() return onoff(running("waybar.service")) end)
spot.value("nightlight", { ttl = 1000 }, function()
  return onoff(running("hyprsunset.service") and night ~= NIGHT_OFF)
end)
spot.value("idle_bar", { every = 5000 }, function()
  if running("hypridle.service") then return { text = "" } end
  return { text = "\243\177\171\150", tooltip = "Idle lock disabled", class = "active" }
end)
