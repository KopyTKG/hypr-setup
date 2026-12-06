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
--   spot call desktop.idle [on|off]              locking on idle (idle-inhibit.service; hypridle keeps running)
--   spot call desktop.waybar [on|off]            the top bar (waybar.service)
--   spot call desktop.opaque                     the active window transparent or not
--   spot call desktop.closeall                   close every window, and go to workspace 1
--   spot call desktop.open <app>                 focus the app if it is open, else start it
--                                                (spotify, discord, thunderbird: APPS below)
--   spot call desktop.passwords [otp]            the Nextcloud passwords (or OTP) extension's
--                                                popup as a window: closed if it is open, else
--                                                started (applications/arch-*.desktop)
--   spot call desktop.silence [on|off]           silence notifications (mako's do-not-disturb)
--   spot call desktop.audio [next|prev]          the next audio output
--   spot call desktop.kbd up|down|cycle|off      the keyboard light
--   spot call desktop.set <name> on|off          the same, for the quick menu's switches
--                                                (and notifications: on is not silenced)
--
-- Values (the quick menu's states, waybar):
--   desktop.gaps / touchpad / nightlight / idle / waybar   "on" or "off"
--   desktop.notifications                                  "on", or "off" when silenced
--   desktop.idle_bar, desktop.silence_bar                  waybar JSON (custom/idle, notifications)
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
  if now == nil then tell("No touchpad detected") error("no touchpad") end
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

-- Locking on idle: hypridle runs and no inhibitor of ours holds it off. An
-- inhibitor unit systemd does not know (install.sh not run since) is not held.
local function idle_on()
  if not running("hypridle.service") then return false end
  local ok, held = pcall(running, "idle-inhibit.service")
  return not (ok and held)
end

local function service(unit, want, label)
  if want == nil then want = not running(unit) end
  act(want and "service.start" or "service.stop", { unit = unit })
  if label then tell(label .. ": " .. onoff(want)) end
  return onoff(want)
end

-- --- night light -------------------------------------------------------------
-- What hyprsunset is at is read from it (0 is identity: off, as 6000 K is), so
-- one started by hand or put at identity by its 07:00 profile counts as it is.

-- hyprsunset's temperature, 0 at identity, nil when it is not running.
local function sunset_now()
  return act("hyprland.read.look").nightlight
end

local function lit(k) return k ~= nil and k ~= 0 and k ~= NIGHT_OFF end

local function nightlight(arg)
  local now = sunset_now()
  local k
  if arg == "on" then k = NIGHT_ON
  elseif arg == "off" then k = NIGHT_OFF
  elseif arg == nil or arg == "" or arg == "toggle" then k = lit(now) and NIGHT_OFF or NIGHT_ON
  else
    k = tonumber(arg)
    if not k then error("nightlight: on, off, nothing to toggle, or a temperature") end
  end
  local function apply()
    act("hyprland.look.nightlight", { set = k })
    tell("Nightlight: " .. (k == NIGHT_OFF and "off" or (k == NIGHT_ON and "on" or (k .. "K"))))
    refresh("nightlight")
  end
  if now ~= nil then
    apply()
    return tostring(k)
  end
  -- Not running: off already, unless something else is asked. Started now,
  -- the unit is ready before hyprsunset listens: try again a few times.
  if k == NIGHT_OFF then return tostring(k) end
  act("service.start", { unit = "hyprsunset.service" })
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
  if (m.transform or 0) % 2 == 1 then mw, mh = mh, mw end   -- turned 90 or 270 degrees
  local pw, ph = math.min(POP_W, mw), math.min(POP_H, mh)
  act("hyprland.window.float", { window = w.address, state = "on" })
  act("hyprland.window.size", { window = w.address, width = pw, height = ph })
  act("hyprland.window.move", { window = w.address, x = math.floor((mw - pw) / 2), y = math.floor((mh - ph) / 2) })
  act("hyprland.window.pin", { window = w.address, state = "on" })
  return "popped"
end

-- --- windows, notifications, audio, keyboard light -----------------------------

local function opaque()
  local w = act("hyprland.read.window")
  if not w or not w.address then return "none" end   -- no window: nothing to do
  local on = act("hyprland.window.opaque", { window = w.address, state = "toggle" })
  tell("Window transparency: " .. (on == "on" and "off" or "on"))
  return on
end

local function closeall()
  local n = 0
  for _, w in ipairs(act("hyprland.read.clients")) do
    if pcall(act, "hyprland.window.close", { window = w.address }) then n = n + 1 end
  end
  pcall(act, "hyprland.workspace.focus", { id = 1 })
  return n
end

-- The apps desktop.open knows: the window classes it looks for (each a whole
-- word of the class, any case: "thunderbird" is org.mozilla.thunderbird's too;
-- Vesktop is a Discord as well) and the desktop entry it starts, which
-- mod.toml's [permissions.app] lists.
local APPS = {
  spotify     = { classes = { "spotify" },            entry = "com.spotify.Client.desktop" },
  discord     = { classes = { "discord", "vesktop" }, entry = "com.discordapp.Discord.desktop" },
  thunderbird = { classes = { "thunderbird" },        entry = "org.mozilla.thunderbird.desktop" },
}

-- Whether word is a whole word of s: no letter or digit just before or after.
local function hasword(s, word)
  local from = 1
  while true do
    local i, j = string.find(s, word, from, true)
    if not i then return false end
    local before, after = s:sub(i - 1, i - 1), s:sub(j + 1, j + 1)
    if not before:match("%w") and not after:match("%w") then return true end
    from = i + 1
  end
end

-- The password extensions' popups (bin/ had arch-passwords): Chromium names
-- an app window after its page, so the class says which popup it is.
local POPUPS = {
  passwords = { class = "chrome-mhajlicjhgoofheldnmollgbgjheenbi__html_popup.html-Default", entry = "arch-passwords.desktop" },
  otp       = { class = "chrome-ljbdflkioncfbcncbnijleofalpakhlf__popup.html-Default",      entry = "arch-otp.desktop" },
}

-- Press the key again to close it: webapps have no toolbar to click it away.
local function passwords(which)
  local p = POPUPS[which == nil and "passwords" or which]
  if not p then error("passwords: passwords or otp, not " .. tostring(which)) end
  local closed = false
  for _, w in ipairs(act("hyprland.read.clients")) do
    if w.class == p.class then
      act("hyprland.window.close", { window = w.address })
      closed = true
    end
  end
  if closed then return "closed" end
  act("app.launch", { app = p.entry })
  return "started"
end

local function open(name)
  local app = APPS[name]
  if not app then error("open: no app " .. tostring(name)) end
  for _, w in ipairs(act("hyprland.read.clients")) do
    local class = string.lower(w.class or "")
    for _, c in ipairs(app.classes) do
      if hasword(class, c) then
        act("hyprland.window.focus", { window = w.address })
        return "focused"
      end
    end
  end
  act("app.launch", { app = app.entry })
  return "started"
end

local DND = "do-not-disturb"

local function silenced()
  for _, m in ipairs(act("notify.mode")) do
    if m == DND then return true end
  end
  return false
end

-- want: true to silence, false to turn them back on, nil to toggle.
local function silence(want)
  if want == nil then want = not silenced() end
  act("notify.mode", want and { add = DND } or { remove = DND })
  tell("Notifications: " .. (want and "silenced" or "on"))
  refresh("notifications") refresh("silence_bar")
  return want and "silenced" or "on"
end

local function audio(dir)
  if dir ~= nil and dir ~= "" and dir ~= "next" and dir ~= "prev" then error("audio: next or prev") end
  local ok, out = pcall(act, "audio.output.default", { step = dir == "prev" and "prev" or "next" })
  -- No output, or no PipeWire: said, not a failing mod.
  if not ok then tell("Audio output: " .. tostring(out)) return "none" end
  local name = out.description ~= "" and out.description or out.name
  tell("Audio output: " .. tostring(name))
  return name
end

local function kbd(how)
  local args = { device = "kbd_backlight" }
  if how == "off" then args.set = 0
  elseif how == "up" or how == "down" or how == "cycle" then args.step = how
  else error("kbd: up, down, cycle or off") end
  local ok, r = pcall(act, "brightness.set", args)
  if not ok then tell("Keyboard light: " .. tostring(r)) return "none" end   -- none here
  tell(("Keyboard brightness %d%%"):format(r.percent))
  return r.percent
end

-- --- requests ----------------------------------------------------------------

local toggles = {
  gaps       = function(want) return gaps(want) end,
  touchpad   = function(want) return touchpad(want) end,
  -- Idle locking off is an idle inhibitor held (idle-inhibit.service), never
  -- hypridle stopped: hypridle also locks before suspend (the power menu, the
  -- lid), which must not go with it. Either way hypridle is started if it is
  -- not running (an older toggle stopped it).
  idle       = function(want)
    if want == nil then want = not idle_on() end
    if not running("hypridle.service") then act("service.start", { unit = "hypridle.service" }) end
    act(want and "service.stop" or "service.start", { unit = "idle-inhibit.service" })
    tell("Idle lock: " .. onoff(want))
    refresh("idle") refresh("idle_bar")
    return onoff(want)
  end,
  waybar     = function(want) local r = service("waybar.service", want) refresh("waybar") return r end,
  notifications = function(want)   -- on: not silenced
    if want == nil then return silence(nil) end
    return silence(not want)
  end,
  nightlight = function(want)
    if want == nil then return nightlight(nil) end
    return nightlight(onoff(want))
  end,
}

spot.on("gaps", function(a) return gaps(wanted(a)) end)
spot.on("touchpad", function(a) return touchpad(wanted(a)) end)
spot.on("idle", function(a) return toggles.idle(wanted(a)) end)
spot.on("waybar", function(a) return toggles.waybar(wanted(a)) end)
spot.on("nightlight", function(a) return nightlight(a[1]) end)
spot.on("internal", function(a) return internal(wanted(a)) end)
spot.on("scale", function(a) return scale(a[1]) end)
spot.on("pop", function() return pop() end)
spot.on("opaque", function() return opaque() end)
spot.on("closeall", function() return closeall() end)
spot.on("open", function(a) return open(a[1]) end)
spot.on("passwords", function(a) return passwords(a[1] ~= "" and a[1] or nil) end)
spot.on("silence", function(a) return silence(wanted(a)) end)
spot.on("audio", function(a) return audio(a[1]) end)
spot.on("kbd", function(a) return kbd(a[1]) end)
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
spot.value("idle", { ttl = 1000 }, function() return onoff(idle_on()) end)
spot.value("waybar", { ttl = 1000 }, function() return onoff(running("waybar.service")) end)
spot.value("nightlight", { ttl = 1000 }, function() return onoff(lit(sunset_now())) end)
spot.value("notifications", { ttl = 1000 }, function() return onoff(not silenced()) end)
-- Every 30 s: the mod refreshes them itself when it toggles; this only
-- catches a change made elsewhere (makoctl, systemctl).
spot.value("silence_bar", { every = 30000 }, function()
  if not silenced() then return "" end   -- "" hides the module
  return { text = "\243\176\130\155", tooltip = "Notifications silenced", class = "active" }
end)
spot.value("idle_bar", { every = 30000 }, function()
  if idle_on() then return "" end   -- "" hides the module
  return { text = "\243\177\171\150", tooltip = "Idle lock disabled", class = "active" }
end)
