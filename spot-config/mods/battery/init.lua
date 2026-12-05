-- battery: what bin/arch-battery-monitor and arch-battery-status did, read from /sys.
--
--   spot call battery.check    warn once at LOW %, once more at CRITICAL %, while
--                              discharging; again only after charging or rising
--                              above LOW. arch-battery-monitor.timer runs it once a minute.
--   spot call battery.status   a notification: charge, time left (or to full), watts
--   spot get battery.text      the same line
local LOW, CRITICAL = 15, 7
local SUPPLY = "/sys/class/power_supply"

local function num(dir, name)
  local s = spot.read(dir .. "/" .. name)
  return s and tonumber(s:match("^%s*(%-?%d+)")) or nil
end

local function word(dir, name)
  local s = spot.read(dir .. "/" .. name)
  return s and s:match("^%s*(%S+)") or nil
end

-- Every battery: its charge (%), status, energy now and full (Wh) and power (W).
local function batteries()
  local out = {}
  for _, n in ipairs(spot.list(SUPPLY) or {}) do
    if n:match("^BAT") then
      local d = SUPPLY .. "/" .. n
      local level = num(d, "capacity")
      if level then
        local b = { level = level, status = word(d, "status") or "Unknown" }
        local uv = num(d, "voltage_now")
        local en, ef, pw = num(d, "energy_now"), num(d, "energy_full"), num(d, "power_now")
        if not en and uv then   -- charge (µAh, µA) instead of energy (µWh, µW)
          local cn, cf, cu = num(d, "charge_now"), num(d, "charge_full"), num(d, "current_now")
          if cn then en = cn * uv / 1e6 end
          if cf then ef = cf * uv / 1e6 end
          if cu then pw = math.abs(cu) * uv / 1e6 end
        end
        b.now, b.full = en and en / 1e6, ef and ef / 1e6
        b.watts = pw and math.abs(pw) / 1e6
        out[#out + 1] = b
      end
    end
  end
  return out
end

local function hm(hours)
  local m = math.floor(hours * 60 + 0.5)
  return ("%d:%02d"):format(math.floor(m / 60), m % 60)
end

local function text()
  local bs = batteries()
  if #bs == 0 then return "No battery detected" end
  local level, now, full, watts, charging, discharging = 0, 0, 0, 0, false, false
  for _, b in ipairs(bs) do
    level = level + b.level
    now, full, watts = now + (b.now or 0), full + (b.full or 0), watts + (b.watts or 0)
    if b.status == "Charging" then charging = true end
    if b.status == "Discharging" then discharging = true end
  end
  level = math.floor(level / #bs)
  local parts = { ("Battery %d%%"):format(level) }
  -- Below half a watt the time is noise (hundreds of hours): not said.
  if watts >= 0.5 and now > 0 and (discharging or charging) then
    if discharging then
      parts[#parts + 1] = hm(now / watts) .. " left"
    elseif full > now then
      parts[#parts + 1] = hm((full - now) / watts) .. " to full"
    end
    parts[#parts + 1] = ("%.1fW"):format(watts)
  elseif charging then
    parts[#parts + 1] = "charging"
  elseif not discharging then
    parts[#parts + 1] = "on AC"
  end
  return table.concat(parts, " · ")
end

-- Whether the notification went out.
local function tell(title, body)
  return (pcall(function() spot.act("notify.send", { title = title, body = body }) end))
end

-- What was warned of since the battery was last fine: nil, "low" or "critical".
-- Kept while the mod runs; a restart may warn once more.
local warned = nil

spot.on("check", function()
  local bs = batteries()
  if #bs == 0 then return "none" end
  local total, discharging = 0, false
  for _, b in ipairs(bs) do
    total = total + b.level
    if b.status == "Discharging" then discharging = true end
  end
  local level = math.floor(total / #bs)
  if not discharging or level > LOW then
    warned = nil
    return "fine"
  end
  local want = level <= CRITICAL and "critical" or "low"
  if warned == want or warned == "critical" then return want end
  local sent
  if want == "critical" then
    sent = tell(("Battery almost empty: %d%%"):format(level), "Plug in now.")
  else
    sent = tell(("Battery low: %d%%"):format(level), "Plug in soon.")
  end
  -- One that did not go out (mako not up yet) is tried again next minute.
  if not sent then error("the warning could not be sent") end
  warned = want
  return want
end)

spot.on("status", function()
  local t = text()
  tell(t)
  return t
end)

spot.value("text", { ttl = 5000 }, text)
