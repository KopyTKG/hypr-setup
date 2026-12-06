-- cache: what the package caches cost, and cleaning them, for
-- spot-config/cache.toml (Packages > Clean cache). Was bin/arch-cache-clean.
--
--   ask cache.overview       the two caches and the free space, as headings
--   spot call cache.yay      remove yay's per-package build folders
--                            (~/.cache/yay/<pkg>): yay clones and builds again
--                            the next time a package updates; nothing installed
--                            is touched; completion.cache and vcs.json are kept
--   spot call cache.pacman   as root, a password each: paccache -rk2 (the newest
--                            two versions of each installed package stay),
--                            paccache -ruk0 (uninstalled packages), then the
--                            download-* folders interrupted downloads leave,
--                            unless pacman runs when it comes to them
--
-- Each call returns at once; how it went, and the space freed, is a
-- notification.

local YAY = "~/.cache/yay"

local function human(n)
  local units = { "B", "KiB", "MiB", "GiB", "TiB" }
  local i = 1
  while n >= 1024 and i < #units do n = n / 1024; i = i + 1 end
  if i == 1 then return ("%d B"):format(n) end
  return ("%.1f %s"):format(n, units[i])
end

local function tell(title, body)
  pcall(function() return spot.act("notify.send", { title = title, body = body }) end)
end

-- Each cache's size and entries, or nil and why. Written out, so that what
-- is counted is plain to read (and to spot mods check).
local function yay_size() return spot.size("~/.cache/yay") end
local function pkg_size() return spot.size("/var/cache/pacman/pkg") end

local function yay_folders(u)
  local out = {}
  for _, e in ipairs(u.entries) do
    if e.dir then out[#out + 1] = e.name end
  end
  return out
end

-- The leftover download folders, by name: listed (spot.size gives only the
-- 10000 biggest entries, and these are small).
local function downloads()
  local out = {}
  for _, name in ipairs(spot.list("/var/cache/pacman/pkg") or {}) do
    local rest = name:match("^download%-(.+)$")
    if rest then out[#out + 1] = rest end
  end
  return out
end

-- No yay cache yet (yay never built anything) is no error.
local function missing(why)
  return tostring(why):find("no such file", 1, true) ~= nil
end

spot.on("overview", function()
  local rows = {}
  local y, why = yay_size()
  if not y and missing(why) then
    rows[#rows + 1] = { heading = true, label = "yay build cache     none yet   ~/.cache/yay" }
  elseif y then
    rows[#rows + 1] = { heading = true, label = ("yay build cache     %s in %d package folder(s)   ~/.cache/yay"):format(
      human(y.bytes), #yay_folders(y)) }
  else
    rows[#rows + 1] = { heading = true, label = "yay build cache     cannot be read: " .. tostring(why) }
  end
  local p, pwhy = pkg_size()
  if p then
    local files = 0
    for _, e in ipairs(p.entries) do if not e.dir then files = files + 1 end end
    files = files + p.left
    local d = #downloads()
    rows[#rows + 1] = { heading = true, label = ("pacman cache        %s in %d file(s)%s   /var/cache/pacman/pkg"):format(
      human(p.bytes), files, d > 0 and (", " .. d .. " leftover download folder(s)") or "") }
  else
    rows[#rows + 1] = { heading = true, label = "pacman cache        cannot be read: " .. tostring(pwhy) }
  end
  local ok, list = pcall(function() return spot.act("disk.read") end)
  if ok then
    for _, f in ipairs(list) do
      if f.mount == "/" then
        rows[#rows + 1] = { heading = true, label = ("free on /           %s of %s   (more: System > Disk)"):format(
          human(f.free), human(f.size)) }
      end
    end
  end
  return rows
end)

-- yay's folders are removed a few at a time, each tick a call of its own:
-- one call has 5 seconds, and a -git package's build tree can be big. A folder
-- that cannot be removed is skipped and named at the end.
local yay_job = nil

local function yay_tick()
  local job = yay_job
  local started = spot.time()
  while #job.todo > 0 do
    local name = table.remove(job.todo, 1)
    local ok, gone, err = pcall(function() return spot.remove("~/.cache/yay/" .. name) end)
    if ok and gone ~= nil then
      if gone then job.gone, job.freed = job.gone + 1, job.freed + (job.sizes[name] or 0) end
    else
      job.failed[#job.failed + 1] = name .. " (" .. tostring(ok and err or gone):gsub("^%S-:%d+: ", "") .. ")"
    end
    if spot.time() - started >= 2 then return spot.after(100, yay_tick) end
  end
  yay_job = nil
  local msg = ("yay: %d build folder(s) removed, %s freed"):format(job.gone, human(job.freed))
  if #job.failed > 0 then
    tell("Cache: yay not all cleaned", msg .. "; kept " .. table.concat(job.failed, ", "))
  else
    tell("Cache", msg)
  end
end

spot.on("yay", function()
  if yay_job then error("the yay cache is being cleaned already", 0) end
  local u, why = yay_size()
  if not u and missing(why) then
    tell("Cache", "yay: no build cache yet")
    return 0
  end
  if not u then error("the yay cache cannot be read: " .. tostring(why), 0) end
  local job = { todo = yay_folders(u), sizes = {}, gone = 0, freed = 0, failed = {} }
  for _, e in ipairs(u.entries) do job.sizes[e.name] = e.bytes end
  yay_job = job
  spot.after(10, yay_tick)
  return #job.todo
end)

-- pacman's steps, one root command at a time: a step that fails ends the rest.
local queue, running, before = {}, nil, nil

local function finish(failed)
  local after = pkg_size()
  local freed = (before and after) and human(math.max(0, before - after.bytes)) or "?"
  if failed then
    tell("Cache: pacman not all cleaned", failed .. " (" .. freed .. " freed before)")
  else
    tell("Cache", "pacman: " .. freed .. " freed")
  end
  queue, running, before = {}, nil, nil
end

local function next_step()
  if running then return end
  if #queue == 0 then return finish() end
  local step = table.remove(queue, 1)
  if step.values.name == "download" then
    -- Checked again now: the passwords before may have taken minutes.
    local live = false
    pcall(function() live = spot.act("process.running", { name = "pacman" }) end)
    if live then return finish("pacman started: its download folders were left alone") end
  end
  local ok, id = pcall(function() return spot.act("root.run", step.values) end)
  if not ok then return finish(step.text .. ": " .. tostring(id)) end
  running = { id = id, step = step }
end

spot.on("root_ended", function(a)   -- id, entry name, status, "true"/"false", how
  local id, ok, status, how = tonumber(a[1]), a[4] == "true", a[3], a[5]
  if not running or running.id ~= id then return end
  local step = running.step
  running = nil
  if not ok then
    return finish(step.text .. ": " .. (how == "timeout" and "took too long" or ("exit " .. tostring(status))))
  end
  next_step()
end)

spot.on("pacman", function()
  if running or #queue > 0 then error("the pacman cache is being cleaned already", 0) end
  local u, why = pkg_size()
  if not u then error("the pacman cache cannot be read: " .. tostring(why), 0) end
  before = u.bytes
  queue = {
    { values = { name = "keep-two" }, text = "paccache -rk2" },
    { values = { name = "uninstalled" }, text = "paccache -ruk0" },
  }
  for _, rest in ipairs(downloads()) do
    queue[#queue + 1] = { values = { name = "download", dir = rest }, text = "removing the leftover download " .. rest }
  end
  next_step()
  return #queue + 1
end)
