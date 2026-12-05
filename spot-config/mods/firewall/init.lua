-- firewall.status  for the bar: shield on or off
-- firewall.rules   the rows of arch-firewall's table
-- firewall.title   state, default policies and the number of rules
-- firewall.state   "enable" or "disable": the ufw.toml tile it is in
--
-- Changes, as root through spot's escalator (a password popup each time):
--   spot call firewall.enable | disable | reload | reset
--   spot call firewall.add    <action> <dir> <proto> <from> <to> <port> [<action> ...]
--   spot call firewall.delete <action> <dir> <proto> <from> <to> <port>
--   spot call firewall.edit   <new: 6 words> <old: 6 words>
-- <from>/<to> are an address, a network or "any"; <proto> is tcp, udp or any.
-- add takes several rules (a service template); they run one after the other,
-- and the first that fails stops the rest. edit adds the new rule, and deletes
-- the old one only if that worked: ufw cannot change a rule in place.
-- Each call returns at once; how it went is a notification.
local parse = spot.use("ufw")

-- A file that cannot be read is an error, never "off" or "no rules".
local function must(what, text, err)
  if not text then error(what .. ": " .. tostring(err)) end
  return text
end

local function enabled()
  return ("\n" .. must("ufw.conf", spot.read("/etc/ufw/ufw.conf"))):find("\nENABLED=yes", 1, true) ~= nil
end

local function rules()
  local v4 = must("user.rules", spot.read("/etc/ufw/user.rules"))
  local v6 = must("user6.rules", spot.read("/etc/ufw/user6.rules"))
  return parse(v4 .. "\n" .. v6)
end

spot.value("status", { every = 5000 }, function()
  if enabled() then
    return { text = "\243\176\149\165", tooltip = "Firewall active", class = "active" }
  end
  return { text = "\243\176\166\158", tooltip = "Firewall inactive" }
end)

spot.value("state", { ttl = 1000 }, function()
  return enabled() and "enable" or "disable"
end)

spot.value("rules", { ttl = 1000 }, function()
  local out = {}
  for _, r in ipairs(rules()) do out[#out + 1] = { label = r.label, key = r.key } end
  return out
end)

spot.value("title", { ttl = 1000 }, function()
  local defaults = "\n" .. must("defaults", spot.read("/etc/default/ufw"))
  local names = { DROP = "deny", ACCEPT = "allow", REJECT = "reject" }
  local function policy(chain)
    return names[defaults:match("\nDEFAULT_" .. chain .. '_POLICY="?(%u+)')] or "?"
  end
  return ("Firewall · %s · in: %s · out: %s · %d rule(s)"):format(
    enabled() and "ACTIVE" or "INACTIVE", policy("INPUT"), policy("OUTPUT"), #rules())
end)

-- --- changes ----------------------------------------------------------------

local function tell(title, body)
  pcall(function() spot.act("notify.send", { title = title, body = body }) end)
end

-- A rule as the six words arch-firewall gives, to the entry of mod.toml that
-- runs it and that entry's values. "Anywhere" is read as any.
local function rule(verb, w)
  local action, dir, proto, from, to, port = w[1], w[2], w[3], w[4], w[5], w[6]
  if not port or port == "" or port == "any" then
    error("a rule without a port is changed with the ufw command line")
  end
  if from == nil or from == "" or from == "Anywhere" then from = "any" end
  if to == nil or to == "" or to == "Anywhere" then to = "any" end
  local name = verb
  if from ~= "any" and to ~= "any" then name = verb .. "-from-to"
  elseif from ~= "any" then name = verb .. "-from"
  elseif to ~= "any" then name = verb .. "-to" end
  local values = { name = name, action = action, dir = dir, proto = proto, port = port }
  if from ~= "any" then values.from = from end
  if to ~= "any" then values.to = to end
  local text = ("ufw %s%s %s proto %s from %s to %s port %s"):format(
    verb == "delete" and "delete " or "", action, dir, proto, from, to, port)
  return { values = values, text = text }
end

-- One root command at a time: what is asked waits its turn. A step that fails
-- drops the rest of its group (the rules of one template, an edit's delete).
local queue, running = {}, nil

local function next_step()
  if running or #queue == 0 then return end
  local step = table.remove(queue, 1)
  local ok, id = pcall(function() return spot.act("root.run", step.values) end)
  if not ok then
    tell("Firewall: not done", step.text .. ": " .. tostring(id))
    for i = #queue, 1, -1 do
      if queue[i].group == step.group then table.remove(queue, i) end
    end
    return next_step()
  end
  running = { id = id, step = step }
end

local group = 0
local function ask(steps)
  group = group + 1
  for _, s in ipairs(steps) do
    s.group = group
    queue[#queue + 1] = s
  end
  next_step()
  return #steps
end

spot.on("root_ended", function(a)   -- id, entry name, status, "true"/"false", how
  local id, ok, status, how = tonumber(a[1]), a[4] == "true", a[3], a[5]
  if not running or running.id ~= id then return end
  local step = running.step
  running = nil
  if ok then
    tell("Firewall", step.done or step.text)
  else
    local why = how == "timeout" and "took too long" or ("exit " .. tostring(status))
    tell("Firewall: failed (" .. why .. ")", step.text)
    for i = #queue, 1, -1 do
      if queue[i].group == step.group then table.remove(queue, i) end
    end
  end
  spot.refresh("status")
  spot.refresh("state")
  spot.refresh("rules")
  spot.refresh("title")
  next_step()
end)

local function plain(name, text, done)
  spot.on(name, function()
    return ask({ { values = { name = name }, text = text, done = done } })
  end)
end
plain("enable", "ufw --force enable", "on")
plain("disable", "ufw disable", "off")
plain("reload", "ufw reload", "rules loaded again")
plain("reset", "ufw --force reset", "every rule deleted, firewall off")

local function six(a, from)
  return { a[from], a[from + 1], a[from + 2], a[from + 3], a[from + 4], a[from + 5] }
end

spot.on("add", function(a)
  if #a == 0 or #a % 6 ~= 0 then error("add: six words per rule") end
  local steps = {}
  for i = 1, #a, 6 do steps[#steps + 1] = rule("add", six(a, i)) end
  return ask(steps)
end)

spot.on("delete", function(a)
  if #a ~= 6 then error("delete: six words") end
  return ask({ rule("delete", six(a, 1)) })
end)

spot.on("edit", function(a)
  if #a ~= 12 then error("edit: six words for the new rule, six for the old") end
  return ask({ rule("add", six(a, 1)), rule("delete", six(a, 7)) })
end)
