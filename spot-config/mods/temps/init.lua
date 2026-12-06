-- temps: the machine's temperatures, read from /sys/class/hwmon.
--
--   spot get temps.bar        the bar: the hottest sensor that counts, every one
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
-- sensible one, else CRIT; warning is WARN_BELOW under it.
local HWMON = "/sys/class/hwmon"
local CRIT, WARN_BELOW = 95, 10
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
local DRIVERS = {
  k10temp  = { kind = "CPU",  counts = { Tctl = true } },
  zenpower = { kind = "CPU",  counts = { Tdie = true, Tctl = true } },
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

-- Every sensor: { name, kind, label, now, crit, warn, counts }, in /sys's order.
-- Two devices of a kind (two drives) are "NVMe 1", "NVMe 2".
local function sensors()
  local out, seen = {}, {}
  for _, h in ipairs(sorted_list(HWMON)) do
    local d = HWMON .. "/" .. h
    local name = word(d .. "/name")
    if name then
      local drv = driver(name)
      seen[drv.kind] = (seen[drv.kind] or 0) + 1
      local found = {}
      for _, f in ipairs(sorted_list(d)) do
        local n = f:match("^temp(%d+)_input$")
        if n then
          local base = d .. "/temp" .. n
          local now = num(base .. "_input")
          if now then
            local label = word(base .. "_label") or ""
            local crit = limit(base .. "_crit") or limit(base .. "_max") or CRIT
            found[#found + 1] = {
              device = drv.kind, n = seen[drv.kind], label = label,
              now = now / 1000, crit = crit, warn = crit - WARN_BELOW,
              counts = drv.counts ~= nil and drv.counts[label] == true,
            }
          end
        end
      end
      for _, s in ipairs(found) do out[#out + 1] = s end
    end
  end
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

local function level(s)
  if s.now >= s.crit then return "critical" end
  if s.now >= s.warn then return "warning" end
  return "normal"
end

local function deg(v) return ("%d°"):format(math.floor(v + 0.5)) end

-- The hottest that counts, by how near it is to its critical; nil when none does.
local function hottest(all)
  local top
  for _, s in ipairs(all) do
    if s.counts and (not top or s.now - s.crit > top.now - top.crit) then top = s end
  end
  return top
end

local function pad(s, n)
  -- Width in characters, not bytes: "°" is two bytes.
  local len = #s:gsub("[\128-\191]", "")
  return s .. string.rep(" ", math.max(0, n - len))
end

spot.value("bar", { every = 5000 }, function()
  local all = sensors()
  local top = hottest(all)
  if not top then return "" end   -- "" hides the module: no sensor here
  local tip = {}
  for _, s in ipairs(all) do
    local mark = level(s) == "critical" and "  !!" or level(s) == "warning" and "  !" or ""
    tip[#tip + 1] = pad(s.name, 18) .. deg(s.now) .. mark
  end
  tip[#tip + 1] = ""
  tip[#tip + 1] = "click: every sensor"
  return {
    text = "\239\139\137 " .. deg(top.now),   -- the thermometer icon
    tooltip = table.concat(tip, "\n"),
    class = level(top),
  }
end)

spot.value("rows", { ttl = 2000 }, function()
  local rows = {}
  for i, s in ipairs(sensors()) do
    local mark = level(s) == "critical" and "  hot" or level(s) == "warning" and "  warm" or ""
    rows[#rows + 1] = {
      label = pad(s.name, 18) .. pad(deg(s.now), 6) .. "warn " .. deg(s.warn) .. " · crit " .. deg(s.crit) .. mark,
      key = tostring(i),
    }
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
