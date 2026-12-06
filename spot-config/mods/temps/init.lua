-- temps: the machine's temperatures, read from /sys/class/hwmon.
--
--   spot get temps.bar        the bar: the hottest sensor that counts (one warm or critical first), every one
--                             in the tooltip; class "warning" or "critical"
--   spot get temps.rows       every sensor, with its limits (System > Temperatures)
--   spot call temps.check     warn once when a sensor that counts has been at its
--                             critical temperature for two checks in a row; again
--                             only after all cooled below their warning.
--                             arch-temps-monitor.timer runs it every 30 s.
--
-- Sensors that count (the bar, the warning): the CPU, the GPU and the NVMe
-- drives. The others (ACPI, Wi-Fi) are only listed.
-- Critical is the driver's own limit (temp*_crit, else temp*_max) where it gives a
-- sensible one, else a default (100 for a Ryzen, else CRIT). Warning is the
-- driver's high (temp*_max under its crit), else WARN_BELOW under critical.
local HWMON = "/sys/class/hwmon"
local CRIT, WARN_BELOW = 95, 10   -- a sensor's limit when its driver gives none
local HOT_CHECKS = 2

local function num(path)
  local s = spot.read(path)
  return s and tonumber(s:match("^%s*(%-?%d+)")) or nil
end

local function word(path)
  local s = spot.read(path)
  return s and s:match("^%s*(.-)%s*$") or nil
end

-- A limit a driver gives: millidegrees, nil when absent or not believable
-- (an NVMe's extra sensors say 65261 °C).
local function limit(path)
  local v = num(path)
  if v and v > 20000 and v < 150000 then return v / 1000 end
  return nil
end

-- What a driver's sensor is, and whether it counts: kind, which input.
-- nil input: every input of the device is shown, none counts.
-- crit: the limit when the driver gives none. A Ryzen's is 95 to 105 °C, and a
-- laptop's runs at 90 or more under load: 100, so a build does not alarm.
local DRIVERS = {
  k10temp  = { kind = "CPU",  crit = 100, counts = { Tdie = true, Tctl = true } },
  zenpower = { kind = "CPU",  crit = 100, counts = { Tdie = true, Tctl = true } },
  coretemp = { kind = "CPU",  counts = { ["Package id 0"] = true } },
  amdgpu   = { kind = "GPU",  counts = { edge = true } },
  nouveau  = { kind = "GPU",  counts = { [""] = true } },
  nvme     = { kind = "NVMe", counts = { Composite = true } },
  acpitz   = { kind = "ACPI" },
}

local function driver(name)
  if DRIVERS[name] then return DRIVERS[name] end
  if name:match("_phy%d*$") or name:match("^iwlwifi") then return { kind = "Wi-Fi" } end
  return { kind = name }
end

-- The number a name ends in (hwmon10, temp2_input), nil for none.
local function ending(s)
  local d = s:match("(%d+)[^%d]*$")
  return d and tonumber(d) or nil
end

local function sorted_list(dir)
  local l = spot.list(dir) or {}
  table.sort(l, function(a, b)
    local na, nb = ending(a), ending(b)
    if na and nb and na ~= nb then return na < nb end
    return a < b
  end)
  return l
end

-- Where the sensors are, and their limits: found once and kept, since they
-- do not change. Each later look reads only the temp*_input files (an NVMe's
-- limits are drive commands: asked every few seconds they keep it awake).
-- Looked for again every REDISCOVER seconds, or when an input can no longer be read.
local REDISCOVER = 10 * 60
local found, found_at = nil, nil

local function discover()
  local out, seen = {}, {}
  for _, h in ipairs(sorted_list(HWMON)) do
    local d = HWMON .. "/" .. h
    local name = word(d .. "/name")
    if name then
      local drv = driver(name)
      local here = {}
      for _, f in ipairs(sorted_list(d)) do
        local n = f:match("^temp(%d+)_input$")
        if n then
          local base = d .. "/temp" .. n
          if num(base .. "_input") then
            local label = word(base .. "_label") or ""
            local crit = limit(base .. "_crit")
            local high = limit(base .. "_max")
            local default = false
            if not crit then crit, high = high, nil end   -- a max alone is the limit
            if not crit then crit, default = drv.crit or CRIT, true end
            if not high or high >= crit or high < crit - 20 then high = nil end
            here[#here + 1] = {
              input = base .. "_input", device = drv.kind, label = label,
              crit = crit, warn = high or crit - WARN_BELOW, high = high ~= nil, default = default,
              counts = drv.counts ~= nil and drv.counts[label] == true,
            }
          end
        end
      end
      if #here > 0 then   -- numbered only among devices with a reading
        seen[drv.kind] = (seen[drv.kind] or 0) + 1
        for _, s in ipairs(here) do s.n = seen[drv.kind]; out[#out + 1] = s end
      end
    end
  end
  -- A CPU that says Tdie (the real temperature) counts that, not Tctl, which
  -- some Ryzens report with an offset.
  local tdie = false
  for _, s in ipairs(out) do if s.device == "CPU" and s.label == "Tdie" then tdie = true end end
  if tdie then for _, s in ipairs(out) do if s.device == "CPU" and s.label == "Tctl" then s.counts = false end end end
  -- Those that count first (CPU, GPU, NVMe), then the rest, each in /sys's order.
  local ORDER = { CPU = 1, GPU = 2, NVMe = 3 }
  for i, s in ipairs(out) do s.at = i end
  table.sort(out, function(a, b)
    local ka = (a.counts and 0 or 10) + (ORDER[a.device] or 5)
    local kb = (b.counts and 0 or 10) + (ORDER[b.device] or 5)
    if ka ~= kb then return ka < kb end
    return a.at < b.at
  end)
  -- "NVMe 2" only where there are two.
  for _, s in ipairs(out) do
    s.name = s.device .. ((seen[s.device] or 0) > 1 and (" " .. s.n) or "")
    if s.label ~= "" and s.label ~= s.device then s.name = s.name .. " " .. s.label end
  end
  return out
end

-- Every sensor with its reading now: { name, now, crit, warn, high, default, counts }.
local function sensors()
  local now = spot.time()
  if not found or now - found_at > REDISCOVER then found, found_at = discover(), now end
  local out = {}
  for _, s in ipairs(found) do
    local v = num(s.input)
    if not v then   -- gone (a drive, a driver): look again next time
      found = nil
    else
      s.now = v / 1000
      out[#out + 1] = s
    end
  end
  return out
end

local function level(s)
  if s.now >= s.crit then return "critical" end
  if s.now >= s.warn then return "warning" end
  return "normal"
end

local function deg(v) return ("%d°"):format(math.floor(v + 0.5)) end

-- What the bar shows, of those that count: the hottest, unless one is warm or
-- critical, which then comes first (the worst, nearest its limit). nil: none counts.
local RANK = { normal = 0, warning = 1, critical = 2 }
local function hottest(all)
  local top
  for _, s in ipairs(all) do
    if s.counts then
      if not top then top = s
      else
        local rs, rt = RANK[level(s)], RANK[level(top)]
        if rs > rt or rs == rt and (rs > 0 and s.now - s.crit > top.now - top.crit or rs == 0 and s.now > top.now) then
          top = s
        end
      end
    end
  end
  return top
end

local function pad(s, n)
  -- Width in characters, not bytes: "°" is two bytes.
  local len = #s:gsub("[\128-\191]", "")
  return s .. string.rep(" ", math.max(1, n - len))
end

spot.value("bar", { every = 10000 }, function()
  local all = sensors()
  local top = hottest(all)
  if not top then return "" end   -- "" hides the module: no sensor here
  -- Which one the bar shows is named first in the tooltip.
  local tip = { ("Shown: %s, %s of %s"):format(top.name, deg(top.now), deg(top.crit)), "" }
  for _, s in ipairs(all) do
    local mark = level(s) == "critical" and "  !!" or level(s) == "warning" and "  !" or ""
    tip[#tip + 1] = pad(s.name, 18) .. deg(s.now) .. mark
  end
  tip[#tip + 1] = ""
  tip[#tip + 1] = "click: graphs (s-tui)  \194\183  right-click: every sensor"
  return {
    text = "\239\139\137 " .. deg(top.now),   -- the thermometer icon
    tooltip = table.concat(tip, "\n"),
    class = level(top),
  }
end)

-- A row fits the menu (about 30 characters): the name, the reading, and the
-- limit only where the driver gives one; a warning sign when warm or hot.
spot.value("rows", { ttl = 2000 }, function()
  local rows = {}
  for i, s in ipairs(sensors()) do
    local label = pad(s.name, 16) .. pad(deg(s.now), 5)
    if not s.default then label = label .. "of " .. deg(s.crit) end
    if level(s) ~= "normal" then label = label .. "  \239\129\177" end   -- the warning sign
    rows[#rows + 1] = { label = label, key = tostring(i) }
  end
  return rows
end)

-- How many checks in a row a sensor that counts was critical, and whether
-- that was told since all were last below their warning. Kept while the mod
-- runs; a restart may warn once more.
local hot = { checks = 0, told = false }

spot.on("check", function()
  local all = sensors()
  local worst, cool = nil, true
  for _, s in ipairs(all) do
    if s.counts then
      if level(s) == "critical" and (not worst or s.now - s.crit > worst.now - worst.crit) then worst = s end
      if level(s) ~= "normal" then cool = false end
    end
  end
  if cool then
    hot.checks, hot.told = 0, false
    return "fine"
  end
  if not worst then
    hot.checks = 0
    return "warm"
  end
  hot.checks = hot.checks + 1
  if hot.told or hot.checks < HOT_CHECKS then return "hot" end
  local ok = pcall(function()
    spot.act("notify.send", {
      title = ("%s is at %s"):format(worst.name, deg(worst.now)),
      body = ("Its critical temperature is %s. Close what works it hard, or let it cool."):format(deg(worst.crit)),
    })
  end)
  -- One that did not go out (mako not up yet) is tried again next check.
  if not ok then error("the warning could not be sent") end
  hot.told = true
  return "hot"
end)
