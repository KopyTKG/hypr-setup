-- firewall.status    for the bar: shield on or off
--
-- For spot-config/firewall.toml, a menu (System > Firewall, the bar's click):
-- (requests, for the menu's `ask`; the state and rules are read each time)
--   firewall.table     the state as a heading, then a row per rule; a rule's
--                      key is its six words (below), or "no: <why>" for one
--                      changed only with the ufw command line
--   firewall.rule      <key>: the rule's page, its line and the ufw delete it runs
--   firewall.services  the service templates of arch-menu/firewall-services.conf
--   firewall.template  <name>: the rules a template adds, from anywhere or the LAN
--   spot call firewall.check   <key>    fails, and says why, for a "no:" key
--   spot call firewall.remove  <key>    delete the rule of that key
--   spot call firewall.save    <action> <dir> <proto> <port> <from> <to> [<old key>]
--                                       the form: add a rule, or with the old
--                                       key change that one (add, then delete)
--   spot call firewall.service <name> any|lan   add a template's rules, from
--                                       anywhere or from the private ranges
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
-- Every rule it adds carries a ufw comment, which the menu shows as the NOTE: a template's
-- name ("Dev:-Vite-Next"), "custom" for the form, an edited rule keeps its own.
-- Each call returns at once; how it went is a notification. What is refused
-- (a rule without a port, a port range with proto any) fails the call and says why.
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

-- --- changes ----------------------------------------------------------------

local function tell(title, body)
  pcall(function() spot.act("notify.send", { title = title, body = body }) end)
end

-- A rule as six words (action dir proto from to port), to the entry of mod.toml that
-- runs it and that entry's values. "Anywhere" is read as any.
local function rule(verb, w, comment)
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
  if verb == "add" then values.comment = comment or "custom" end
  if from ~= "any" then values.from = from end
  if to ~= "any" then values.to = to end
  local text = ("ufw %s%s %s proto %s from %s to %s port %s"):format(
    verb == "delete" and "delete " or "", action, dir, proto, from, to, port)
  if verb == "add" then text = text .. " comment " .. values.comment end
  return { values = values, text = text }
end

-- A comment is a "name" hole of the mod (letters, digits and _ . - @ :): a
-- template's name with every other run of characters made one "-".
local function slug(name)
  local s = name:gsub("[^%w_.@:-]+", "-"):gsub("^[-@]+", ""):gsub("%-+$", "")
  return s ~= "" and s:sub(1, 128) or "custom"
end

local comment_of   -- defined with the menu below, which knows how a rule's words are read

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
  return ask({ rule("add", six(a, 1), comment_of(six(a, 7))), rule("delete", six(a, 7)) })
end)

-- --- the menu (spot-config/firewall.toml) -------------------------------------

-- A rule's six words (action dir proto from to port), or why the menu cannot
-- change it.
local function words(r)
  if r.action:sub(1, 3) == "rt:" then return nil, "it is a route rule" end
  if r.dir ~= "in" and r.dir ~= "out" then
    return nil, "it is bound to a network interface (" .. (r.dir:match("_(.+)$") or r.dir) .. ")"
  end
  if r.port:find("(sport", 1, true) then return nil, "it has a source port" end
  if r.port == "any" then return nil, "it has no port" end
  local from = r.from == "Anywhere" and "any" or r.from
  local to = r.to == "Anywhere" and "any" or r.to
  return table.concat({ r.action, r.dir, r.proto, from, to, r.port }, " ")
end

-- The comment of the rule that has these six words, so that editing a rule keeps it.
comment_of = function(w)
  local key = table.concat(w, " ")
  for _, r in ipairs(rules()) do
    if words(r) == key and r.note ~= "" then
      return slug(r.note)
    end
  end
  return "custom"
end

local guess   -- defined below, after the templates are read

spot.on("table", function()
  local defaults = "\n" .. must("defaults", spot.read("/etc/default/ufw"))
  local names = { DROP = "deny", ACCEPT = "allow", REJECT = "reject" }
  local function policy(chain)
    return names[defaults:match("\nDEFAULT_" .. chain .. '_POLICY="?(%u+)')] or "?"
  end
  local list = rules()
  local out = { { heading = true, label = ("%s · in: %s · out: %s · %d rule(s)"):format(
    enabled() and "ACTIVE" or "INACTIVE", policy("INPUT"), policy("OUTPUT"), #list) } }
  if #list == 0 then out[#out + 1] = { heading = true, label = "(no rules yet)" } end
  for _, r in ipairs(list) do
    local key, why = words(r)
    local label = r.label
    if r.note == "" then label = label .. guess(r) end
    out[#out + 1] = { label = label, key = key or ("no: " .. why) }
  end
  return out
end)

-- The six words of a key, checked again: a key is only ever one the table gave,
-- but a script can call too.
local function key_words(key)
  if type(key) ~= "string" or key == "" then error("no rule picked") end
  local why = key:match("^no: (.+)$")
  if why then error("this rule is changed with the ufw command line: " .. why) end
  local w = {}
  for word in key:gmatch("%S+") do w[#w + 1] = word end
  if #w ~= 6 then error("not a rule of the table: " .. key) end
  return w
end

-- A refusal without the Lua location: the menu's commands show it as a
-- critical notification, the form under its fields.
local function said(f)
  return function(a)
    local ok, r = pcall(f, a)
    if not ok then error((tostring(r):gsub("^%S-:%d+: ", "")), 0) end
    return r
  end
end

spot.on("check", said(function(a) key_words(a[1]); return "ok" end))

-- The page of a picked rule: what it is, and the command Delete runs (or why
-- the menu cannot change it).
spot.on("rule", said(function(a)
  local key = a[1] or ""
  local rows = {}
  for _, r in ipairs(rules()) do
    local k, why = words(r)
    if (k or ("no: " .. why)) == key then
      rows[#rows + 1] = { heading = true, label = r.label }
      if k then
        rows[#rows + 1] = { heading = true, label = "Delete runs: " .. rule("delete", key_words(k)).text }
      else
        rows[#rows + 1] = { heading = true, label = "Changed only with the ufw command line: " .. why }
      end
      return rows
    end
  end
  return { { heading = true, label = "This rule is gone (changed since the table was read)" } }
end))

spot.on("remove", said(function(a)
  return ask({ rule("delete", key_words(a[1])) })
end))

spot.on("save", said(function(a)
  local action, dir, proto, port, from, to, old = a[1], a[2], a[3], a[4], a[5], a[6], a[7]
  if not port or port == "" then error("a rule needs a port") end
  if proto == "any" and port:find("[:,]") then
    error("port ranges and lists need a protocol (tcp or udp)")
  end
  local new = { action, dir, proto, (from == nil or from == "") and "any" or from,
    (to == nil or to == "") and "any" or to, port }
  if not old or old == "" then return ask({ rule("add", new) }) end
  local was = key_words(old)
  if table.concat(new, " ") == table.concat(was, " ") then
    tell("Firewall", "no changes")
    return 0
  end
  return ask({ rule("add", new, comment_of(was)), rule("delete", was) })
end))

-- arch-menu/firewall-services.conf: "Name | ACTION DIR PROTO PORT; ... | note".
local function services()
  local text, why = spot.read("~/.config/arch-menu/firewall-services.conf")
  if not text then error("firewall-services.conf: " .. tostring(why)) end
  local out = {}
  for line in ((text or "") .. "\n"):gmatch("([^\n]*)\n") do
    if not line:match("^%s*#") then
      local name, list, note = line:match("^%s*([^|]-)%s*|%s*([^|]-)%s*|%s*(.-)%s*$")
      if name and name ~= "" and list ~= "" then
        local rs = {}
        for one in list:gmatch("[^;]+") do
          local action, dir, proto, port = one:match("^%s*(%S+)%s+(%S+)%s+(%S+)%s+(%S+)%s*$")
          if action then rs[#rs + 1] = { action, dir, proto, port } end
        end
        out[#out + 1] = { name = name, note = note, rules = rs }
      end
    end
  end
  return out
end

-- For a rule with no comment (added before the comments, or by hand): the templates
-- that have this direction, protocol and port, as a guess in brackets.
guess = function(r)
  local ok, list = pcall(services)
  if not ok then return "" end
  local names = {}
  for _, s in ipairs(list) do
    for _, t in ipairs(s.rules) do
      if t[2] == r.dir and t[4] == r.port and (t[3] == r.proto or t[3] == "any" or r.proto == "any") then
        names[#names + 1] = s.name
        break
      end
    end
  end
  return #names > 0 and ("(" .. table.concat(names, " / ") .. ")") or ""
end

spot.on("services", function()
  local rows = {}
  for _, s in ipairs(services()) do
    rows[#rows + 1] = { label = ("%-17s %s"):format(s.name, s.note), key = s.name }
  end
  return rows
end)

-- The private ranges: "from the local network only".
local LAN = { "192.168.0.0/16", "10.0.0.0/8", "172.16.0.0/12" }

-- A template's rules, as Add runs them: from anywhere, or from each range.
local function template_steps(name, where)
  for _, s in ipairs(services()) do
    if s.name == name then
      if #s.rules == 0 then error("the template " .. name .. " has no rules") end
      local steps = {}
      for _, r in ipairs(s.rules) do
        for _, from in ipairs(where == "lan" and LAN or { "any" }) do
          steps[#steps + 1] = rule("add", { r[1], r[2], r[3], from, "any", r[4] }, slug(name))
        end
      end
      return steps
    end
  end
  error("no template " .. tostring(name))
end

-- The page of a picked template: the rules each choice adds.
spot.on("template", said(function(a)
  local rows = {}
  for _, where in ipairs({ "any", "lan" }) do
    local steps = template_steps(a[1], where)
    rows[#rows + 1] = { heading = true, label = (where == "any" and "Anywhere" or "The local network only")
      .. ": " .. #steps .. " rule(s), a password each" }
    for _, s in ipairs(steps) do rows[#rows + 1] = { heading = true, label = "  " .. s.text } end
  end
  return rows
end))

spot.on("service", said(function(a)
  local name, where = a[1], a[2]
  if where ~= "any" and where ~= "lan" then error("service: from any or lan, not " .. tostring(where)) end
  return ask(template_steps(name, where))
end))
