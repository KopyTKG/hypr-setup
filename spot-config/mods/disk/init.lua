-- disk: the filesystems, for spot-config/disk.toml (System > Disk). Was the
-- overview of bin/arch-disk (duf / df).
--
--   ask disk.filesystems   a heading per filesystem (a btrfs's subvolumes are
--                          one), then a row per mount, keyed by its path
--
-- What holds nothing worth showing is left out: the small tmpfs of /run,
-- /dev and the firmware's variables.

local SKIP = { devtmpfs = true, efivarfs = true, ramfs = true, squashfs = true, overlay = true }

-- 1536 -> "1.5 KiB", as df -h counts.
local function human(n)
  local units = { "B", "KiB", "MiB", "GiB", "TiB", "PiB" }
  local i = 1
  while n >= 1024 and i < #units do n = n / 1024; i = i + 1 end
  if i == 1 then return ("%d B"):format(n) end
  return ("%.1f %s"):format(n, units[i])
end

local function shown(f)
  if SKIP[f.type] then return false end
  if f.type == "tmpfs" then
    -- /tmp and /dev/shm hold what you put there; /run's credentials do not.
    return f.mount == "/tmp" or f.mount == "/dev/shm"
  end
  return true
end

spot.on("filesystems", function()
  local list = spot.act("disk.read")
  local groups, order = {}, {}
  for _, f in ipairs(list) do
    if shown(f) then
      if not groups[f.id] then
        groups[f.id] = { first = f, mounts = {} }
        order[#order + 1] = f.id
      end
      local g = groups[f.id].mounts
      g[#g + 1] = f.mount
    end
  end
  local rows = {}
  for _, id in ipairs(order) do
    local f = groups[id].first
    -- As df: what is used of what you may use, rounded up.
    local room = f.used + f.free
    local pct = room > 0 and math.ceil(f.used * 100 / room) or 0
    -- A device that is no path (tmpfs, a server's share) says no more than its type.
    local what = f.device:sub(1, 1) == "/" and (f.device .. "  " .. f.type) or f.type
    rows[#rows + 1] = { heading = true, label = ("%s · %s used of %s (%d%%) · %s free"):format(
      what, human(f.used), human(f.size), pct, human(f.free)) }
    for _, m in ipairs(groups[id].mounts) do
      rows[#rows + 1] = { label = "  " .. m, key = m }
    end
  end
  return rows
end)
