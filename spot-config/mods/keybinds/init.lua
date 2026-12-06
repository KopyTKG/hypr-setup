-- keybinds: every keybind of the setup in one table, for spot-config/keybinds.toml
-- (SUPER+SHIFT+F1, System > Keybinds) and KEYBINDS.md (keybinds.markdown).
--
--   keybinds.rows   rows for the collapsible list: label "KEYS  WHAT IT DOES",
--                   key the group ("Hyprland · Windows", "Yazi", ...)
--   keybinds.all    the same as a table: scope, group, keys, desc, extra
--   keybinds.markdown  the whole table as KEYBINDS.md
--
-- Sources:
--   Hyprland     hyprland.read.binds, put in categories; two binds on one key
--                combination are both marked ⚠
--   Waybar       the clicks in ~/.config/waybar/modules.jsonc
--   keybinds.conf  "Scope | Keys | What it does" lines: the setup's own keys that
--                Hyprland does not have (dialogs, the launcher, fish and kitty as
--                configured here). Apps show their own (F1 in yazi, ? in most TUIs).

local KW = 32 -- the keys column; spot-config/keybinds.toml's label matches it

-- --- helpers ------------------------------------------------------------------

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Characters, not bytes (keys and descriptions are UTF-8).
local function len(s) return #(s:gsub("[\128-\191]", "")) end

local function cut(s, w)
  if len(s) <= w then return s .. string.rep(" ", w - len(s)) end
  local out, n = {}, 0
  for ch in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    if n == w - 1 then break end
    out[#out + 1] = ch
    n = n + 1
  end
  return table.concat(out) .. "~"
end

-- Any of the words in s, case ignored; a word written "=copy" must stand alone.
-- (No %f frontier: gopher-lua reads it as a plain f.)
local function any(s, words)
  s = s:lower()
  local padded = " " .. s .. " "
  for _, w in ipairs(words) do
    if w:sub(1, 1) == "=" then
      if padded:find("%W" .. w:sub(2) .. "%W") then return true end
    elseif s:find(w, 1, true) then
      return true
    end
  end
  return false
end

-- --- Hyprland ------------------------------------------------------------------

local KEYCODE = { ["code:10"] = "1", ["code:11"] = "2", ["code:12"] = "3", ["code:13"] = "4", ["code:14"] = "5",
  ["code:15"] = "6", ["code:16"] = "7", ["code:17"] = "8", ["code:18"] = "9", ["code:19"] = "0" }
local KEYNAME = { minus = "-", equal = "=", slash = "/", COMMA = ",", ESCAPE = "ESC", Delete = "DELETE",
  mouse_down = "SCROLL DOWN", mouse_up = "SCROLL UP", ["mouse:272"] = "LEFT DRAG", ["mouse:273"] = "RIGHT DRAG" }

-- First match wins.
local CATEGORIES = {
  { "Media & hardware", function(k) return k:sub(1, 4) == "XF86" end },
  { "Mouse & scroll", function(k, d, m) return m or k:sub(1, 5) == "mouse" end },
  { "Workspaces", function(k, d) return any(d, { "workspace", "scratchpad" }) end },
  { "Clipboard", function(k, d) return any(d, { "=copy", "=paste", "=cut", "clipboard" }) end },
  { "Notifications", function(k, d) return any(d, { "notification" }) end },
  { "Screenshots", function(k, d) return any(d, { "screenshot", "color picker" }) end },
  { "Windows", function(k, d)
    return any(d, { "window", "focus", "split", "pseudo", "fullscreen", "full screen", "group", "scaling",
      "expand", "shrink", "swap", "close", "monitor", "full width" })
  end },
  { "Menus & system", function(k, d)
    return any(d, { "menu", "keybinds", "lock", "nightlight", "idle", "top bar", "display", "laptop", "power",
      "battery", "bluetooth", "wifi", "activity", "time", "emoji", "calculator", "launch", "settings", "zoom" })
  end },
}
local HYPR_ORDER = { "Apps", "Menus & system", "Windows", "Workspaces", "Mouse & scroll", "Clipboard",
  "Screenshots", "Notifications", "Media & hardware" }

local function category(key, desc, mouse)
  for _, c in ipairs(CATEGORIES) do
    if c[2](key, desc, mouse) then return c[1] end
  end
  return "Apps"
end

local function hyprland(add)
  local ok, binds = pcall(function() return spot.act("hyprland.read.binds", {}) end)
  if not ok then
    spot.log("Hyprland's binds could not be read: " .. tostring(binds))
    return {}
  end
  local seen, mine = {}, {}
  for _, b in ipairs(binds) do
    local desc = trim(b.description or "")
    if desc ~= "" then
      -- CAPS and the lock modifiers (MOD2 is Num Lock) are not part of how a key is pressed.
      local LOCKS = { CAPS = true, MOD2 = true, MOD3 = true, MOD5 = true }
      local parts = {}
      for p in (b.keys or ""):gmatch("[^+]+") do
        if not LOCKS[trim(p)] then parts[#parts + 1] = trim(p) end
      end
      if #parts == 0 then parts[1] = "" end
      local raw = parts[#parts] or ""
      if raw == "" and (b.keys or ""):match("%+ *%+$") then raw = "+" end
      parts[#parts] = KEYNAME[raw] or KEYCODE[raw] or raw
      local plain = table.concat(parts, " + ")
      if not seen[plain .. "\0" .. desc] then
        seen[plain .. "\0" .. desc] = true
        local _, plus = plain:gsub("%+", "")
        mine[#mine + 1] = add("Hyprland", plain, desc, category(raw, desc, b.mouse),
          ("%02d%s"):format(plus, plain:lower()))
      end
    end
  end
  -- One key combination, two binds: both are registered, so one press can do both.
  local by = {}
  for _, r in ipairs(mine) do
    if not r.keys:find("DRAG", 1, true) and not r.keys:find("SCROLL", 1, true) then
      by[r.keys] = by[r.keys] or {}
      table.insert(by[r.keys], r)
    end
  end
  local conflicts = {}
  for combo, rs in pairs(by) do
    if #rs > 1 then
      conflicts[#conflicts + 1] = combo
      for _, r in ipairs(rs) do
        local others = {}
        for _, o in ipairs(rs) do
          if o ~= r then others[#others + 1] = o.desc end
        end
        r.extra = "⚠ also: " .. table.concat(others, ", ")
      end
    end
  end
  return conflicts
end

-- --- waybar -----------------------------------------------------------------------

local PRETTY = { cpu = "CPU", network = "Network", bluetooth = "Bluetooth", battery = "Battery",
  pulseaudio = "Volume", ["custom/launcher"] = "Logo", ["custom/sockets"] = "Sockets",
  ["custom/firewall"] = "Firewall", ["custom/idle-indicator"] = "Idle lock",
  ["custom/notification-silencing-indicator"] = "Notifications", ["custom/updates"] = "Updates",
  ["hyprland/language"] = "Keyboard layout" }
local KNOWN = {
  ["spot ~/.config/spot/power.toml"] = "Power menu",
  ["spot ~/.config/spot/sockets.toml"] = "Sockets table (every socket)",
  ["spot --page listening ~/.config/spot/sockets.toml"] = "Sockets table (listening only)",
  ["spot ~/.config/spot/firewall.toml"] = "Firewall rules (add / edit / delete / enable)",
  ["spot ~/.config/spot/ufw.toml"] = "Quick firewall toggle (enable / disable / reload)",
  ["spot call desktop.idle"] = "Toggle locking on idle",
  ["spot call desktop.silence"] = "Toggle silencing notifications",
  ["systemctl --user start --no-block arch-update-check.service"] = "Check for updates now",
  ["spot ~/.config/spot/keyboard.toml"] = "Pick the keyboard layout",
  ["wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"] = "Mute / unmute",
}
local CLICKS = { { "on-click", "CLICK" }, { "on-click-right", "RIGHT CLICK" }, { "on-click-middle", "MIDDLE CLICK" },
  { "on-scroll-up", "SCROLL UP" }, { "on-scroll-down", "SCROLL DOWN" } }

local function describe(cmd)
  local c = trim(cmd)
  if KNOWN[c] then return KNOWN[c] end
  local rest = c:match("^arch%-floatterm%s+%S+%s+(.*)$")
  if rest then
    local prog = rest:match("exec%s+(%S+)") or rest:match("^(%S+)") or rest
    return "Open " .. prog:gsub("^['\"]+", ""):gsub("['\"]+$", "") .. " in a floating terminal"
  end
  if c:find("xdg-terminal-exec", 1, true) and c:find("update", 1, true) then
    return "Run the system update in a terminal"
  end
  return len(c) <= 60 and c or cut(c, 58):gsub("~$", "…")
end

local function pretty(name)
  if PRETTY[name] then return PRETTY[name] end
  local last = name:match("([^/]+)$") or name
  return (last:gsub("-", " "):gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end))
end

local function waybar(add)
  local text = spot.read("~/.config/waybar/modules.jsonc")
  if not text then return end
  local lines = {}
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    if not line:match("^%s*//") then lines[#lines + 1] = line end
  end
  local ok, modules = pcall(function() return spot.json.decode(table.concat(lines, "\n")) end)
  if not ok or type(modules) ~= "table" then
    spot.log("waybar/modules.jsonc could not be read as JSON")
    return
  end
  -- In the order the file has them (a decoded object has none).
  local names, seen = {}, {}
  for name in ("\n" .. text):gmatch('\n%s*"([^"]+)"%s*:%s*{') do
    if type(modules[name]) == "table" and not seen[name] then
      seen[name] = true
      names[#names + 1] = name
    end
  end
  -- Any the line scan missed (a minified file), after them, by name.
  local rest = {}
  for name, cfg in pairs(modules) do
    if type(cfg) == "table" and not seen[name] then rest[#rest + 1] = name end
  end
  table.sort(rest)
  for _, name in ipairs(rest) do names[#names + 1] = name end
  for _, name in ipairs(names) do
    for _, c in ipairs(CLICKS) do
      local cmd = modules[name][c[1]]
      if type(cmd) == "string" then add("Waybar", c[2], pretty(name) .. ": " .. describe(cmd)) end
    end
  end
end

-- --- keybinds.conf -----------------------------------------------------------------

local function conf(add)
  local text = spot.read("~/.config/arch-menu/keybinds.conf")
  if not text then
    spot.log("no keybinds.conf; only Hyprland and waybar are listed")
    return
  end
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    if not line:match("^%s*#") and line:find("%S") then
      local scope, keys, desc = line:match("^([^|]+)|([^|]+)|(.+)$")
      if scope then
        scope, keys, desc = trim(scope), trim(keys), trim(desc)
        if scope ~= "" and keys ~= "" and desc ~= "" then
          add(scope, keys, desc)
        end
      end
    end
  end
end

-- --- the table ------------------------------------------------------------------------

local function build()
  local rows, scopes = {}, {}
  local function add(scope, keys, desc, group, sortkey)
    if not scopes[scope] then
      scopes[#scopes + 1] = scope
      scopes[scope] = #scopes
    end
    local r = { scope = scope, group = group, keys = keys, desc = desc, extra = "", n = #rows + 1,
      sortkey = sortkey or "" }
    rows[#rows + 1] = r
    return r
  end
  add("Hyprland", "", "", "Apps").drop = true -- Hyprland first, whatever comes
  local conflicts = hyprland(add)
  -- Waybar is placed where keybinds.conf first names it, else last.
  local waybar_rows = {}
  waybar(function(scope, keys, desc) waybar_rows[#waybar_rows + 1] = { keys, desc } end)
  conf(function(scope, keys, desc)
    if scope == "Waybar" and waybar_rows then
      for _, w in ipairs(waybar_rows) do add("Waybar", w[1], w[2]) end
      waybar_rows = nil
    end
    add(scope, keys, desc)
  end)
  if waybar_rows then
    for _, w in ipairs(waybar_rows) do add("Waybar", w[1], w[2]) end
  end
  local out = {}
  for _, r in ipairs(rows) do
    if not r.drop then out[#out + 1] = r end
  end
  local gi = {}
  for i, g in ipairs(HYPR_ORDER) do gi[g] = i end
  table.sort(out, function(a, b)
    if a.scope ~= b.scope then return scopes[a.scope] < scopes[b.scope] end
    if a.scope == "Hyprland" then
      if a.group ~= b.group then return (gi[a.group] or 0) < (gi[b.group] or 0) end
      if a.sortkey ~= b.sortkey then return a.sortkey < b.sortkey end
    end
    return a.n < b.n
  end)
  table.sort(conflicts)
  return out, conflicts
end

local function label(r)
  return r.scope == "Hyprland" and ("Hyprland · " .. r.group) or r.scope
end

-- SUPER+C, not SUPER + C: then "super+c", "super c" and "super + c" all find it.
spot.value("rows", { ttl = 2000 }, function()
  local rows = {}
  for _, r in ipairs((build())) do
    local keys = r.keys:gsub(" %+ ", "+")
    rows[#rows + 1] = { label = cut(keys, KW) .. " " .. r.desc .. (r.extra ~= "" and ("  " .. r.extra) or ""),
      key = label(r) }
  end
  return rows
end)

spot.value("all", { ttl = 2000 }, function()
  local rows, conflicts = build()
  local out = {}
  for _, r in ipairs(rows) do
    out[#out + 1] = { scope = r.scope, group = label(r), keys = r.keys, desc = r.desc, extra = r.extra }
  end
  return { rows = out, conflicts = conflicts }
end)

-- The whole table as Markdown, for KEYBINDS.md. As JSON: plain spot get prints a value
-- on one line (a newline as \n), so it is decoded:
--   spot get keybinds.markdown --json --fresh | python3 -I -c 'import json,sys; sys.stdout.write(json.load(sys.stdin))' > ~/Projects/hypr-setup/KEYBINDS.md
spot.value("markdown", { ttl = 2000 }, function()
  local rows, conflicts = build()
  local function esc(t) return (t:gsub("|", "\\|")) end
  local out = { "# Keybinds", "",
    "Every keybind of this setup, generated from the keybinds spot mod (the same table SUPER+SHIFT+F1 shows, " ..
    "where you can type to filter): Hyprland's from the live session, the waybar clicks from " ..
    "`waybar/modules.jsonc`, and the setup's own keys (dialogs, the launcher, fish and kitty as configured " ..
    "here) from [`arch-menu/keybinds.conf`](arch-menu/keybinds.conf). Apps show their own keys (F1 in yazi, " ..
    "`?` in most TUIs). Regenerate with:", "",
    "```sh", "spot get keybinds.markdown --json --fresh | python3 -I -c 'import json,sys; sys.stdout.write(json.load(sys.stdin))' > ~/Projects/hypr-setup/KEYBINDS.md", "```", "" }
  if #conflicts > 0 then
    local shared = {}
    for _, c in ipairs(conflicts) do
      local ds = {}
      for _, r in ipairs(rows) do
        if r.scope == "Hyprland" and r.keys == c then ds[#ds + 1] = r.desc end
      end
      shared[#shared + 1] = "`" .. c .. "` (" .. table.concat(ds, " / ") .. ")"
    end
    out[#out + 1] = "> **⚠ Shared key combinations.** Two binds are registered for each of these, so one key " ..
      "press can trigger both: " .. table.concat(shared, "; ") .. "."
    out[#out + 1] = ""
  end
  local scope, group
  for _, r in ipairs(rows) do
    if r.scope ~= scope then
      if scope then out[#out + 1] = "" end
      scope, group = r.scope, nil
      out[#out + 1] = "## " .. scope
      out[#out + 1] = ""
    end
    local g = label(r)
    if g ~= group then
      if group then out[#out + 1] = "" end
      group = g
      if r.scope == "Hyprland" then
        out[#out + 1] = "### " .. r.group
        out[#out + 1] = ""
      end
      out[#out + 1] = "| Keys | What it does |"
      out[#out + 1] = "|------|--------------|"
    end
    out[#out + 1] = "| `" .. esc(r.keys) .. "` | " .. esc(r.desc) .. (r.extra ~= "" and (" **" .. esc(r.extra) .. "**") or "") .. " |"
  end
  return table.concat(out, "\n") .. "\n"
end)
