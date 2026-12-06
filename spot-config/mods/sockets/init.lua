-- sockets.table      every socket, listening ones first, then by local port
-- sockets.listening  only what is listening or bound
-- sockets.count      for a bar: the total, with a breakdown
--
-- Root mode, for the root page of spot-config/sockets.toml (a password popup
-- each time):
--   spot call sockets.root   runs `ss -H -tunap` as root; returns its id
--   sockets.root_ss          rows: the first is "<id> <state>" (running, done or
--                            failed), then, once done, one row per line ss printed.
--                            Rows, not one text: `spot get` prints a text on one
--                            line, and a text is at most 4 KB. What ss printed is
--                            dropped a minute after it came, as spot drops it.
local parse = spot.use("ss")

local function listening(s) return s.state_name == "LISTEN" or s.state_name == "UNCONN" end
local function port(s) return tonumber(s.key:match(":(%d+)$")) or 0 end
local function rank(s) return listening(s) and 0 or (s.state_name == "ESTAB" and 1 or 2) end

local function sockets()
  local r = spot.run({ "ss", "-H", "-tuna" })
  if r.status ~= 0 then error("ss: " .. r.stderr) end
  local all = parse(r.stdout)
  table.sort(all, function(a, b)
    if rank(a) ~= rank(b) then return rank(a) < rank(b) end
    if port(a) ~= port(b) then return port(a) < port(b) end
    return a.label < b.label
  end)
  return all
end

local function rows(only)
  local out = {}
  for _, s in ipairs(sockets()) do
    if not only or only(s) then out[#out + 1] = { label = s.label, key = s.key } end
  end
  return out
end

spot.value("table", { ttl = 2000 }, function() return rows() end)
spot.value("listening", { ttl = 2000 }, function() return rows(listening) end)

spot.value("count", { every = 5000 }, function()
  local n = { total = 0, listening = 0, established = 0, other = 0, udp = 0 }
  for _, s in ipairs(sockets()) do
    n.total = n.total + 1
    if listening(s) then n.listening = n.listening + 1 end
    if s.state_name == "ESTAB" then n.established = n.established + 1 end
    if s.proto == "tcp" and not listening(s) and s.state_name ~= "ESTAB" then n.other = n.other + 1 end
    if s.proto == "udp" then n.udp = n.udp + 1 end
  end
  return {
    text = "\239\135\166 " .. n.total, -- the plug icon
    tooltip = ("%d sockets\n  %d listening\n  %d established\n  %d other TCP\n  %d UDP\n\nclick: all  \194\183  right-click: listening")
      :format(n.total, n.listening, n.established, n.other, n.udp),
    class = "sockets",
  }
end)

-- --- root mode ---------------------------------------------------------------

local last = { id = 0, state = "none", lines = {} }

-- After a minute what root's ss printed is not kept: every process's name.
local function forget(id)
  spot.after(60000, function()
    if last.id == id and last.state == "done" then
      last = { id = id, state = "expired", lines = {} }
      spot.refresh("root_ss")
    end
  end)
end

spot.on("root", function()
  if last.state == "running" then return last.id end   -- one at a time: that one
  local id = spot.act("root.run", { name = "ss" })
  last = { id = id, state = "running", lines = {} }
  spot.refresh("root_ss")
  return id
end)

spot.on("root_ended", function(a)   -- id, entry name, status, "true"/"false", how
  local id = tonumber(a[1])
  if a[2] ~= "ss" or id ~= last.id then return end
  if a[4] ~= "true" then
    last = { id = id, state = "failed", lines = {} }
  else
    local ok, out = pcall(function() return spot.act("root.output", { name = "ss", id = id }) end)
    if ok then
      local lines = {}
      for l in out.text:gmatch("[^\n]+") do lines[#lines + 1] = l end
      last = { id = id, state = "done", lines = lines }
      forget(id)
    else
      last = { id = id, state = "failed", lines = {} }
    end
  end
  spot.refresh("root_ss")
end)

spot.value("root_ss", { ttl = 200 }, function()
  local rows = { { label = last.id .. " " .. last.state, key = "state" } }
  for i, l in ipairs(last.lines) do rows[#rows + 1] = { label = l, key = tostring(i) } end
  return rows
end)
