-- vpn: a marker in the bar while a tunnel is up.
--
--   spot watch --waybar vpn.bar   waybar custom/vpn; empty (hidden) with no tunnel
--   spot call vpn.configs         one "KIND NAME STATE" line per known config
--   spot call vpn.scan            read the config names again (password)
--   spot call vpn.up   KIND NAME  connect (password); KIND is wg or ovpn
--   spot call vpn.down KIND NAME  disconnect (password)
--
-- Tunnels are virtual interfaces, so only /sys/devices/virtual/net is read:
--   WireGuard     uevent says DEVTYPE=wireguard
--   OpenVPN DCO   uevent says DEVTYPE=ovpn...
--   TUN device    has tun_flags with the TUN bit (OpenVPN without DCO, openvpn3,
--                 and others that use TUN)
--   TAP device    only named tapN or *ovpn* (OpenVPN's "dev tap"); virtual
--                 machines' taps are usually named otherwise (vnetN)
-- It says the interface is up, not that the other end answers.
local NET = "/sys/devices/virtual/net"
local CACHE = "~/.cache/spot-vpn/configs"

local function hex(path)
  local s = spot.read(path)
  return s and tonumber(s:match("0x(%x+)") or "", 16) or 0
end

local function kind(name)
  local dir = NET .. "/" .. name
  local uevent = spot.read(dir .. "/uevent") or ""
  local devtype = uevent:match("DEVTYPE=([^\n]+)") or ""
  if devtype == "wireguard" then return "WireGuard" end
  if devtype:match("^ovpn") then return "OpenVPN" end
  local flags = hex(dir .. "/tun_flags")
  if math.floor(flags / 2) % 2 == 1 then      -- IFF_TAP
    if name:match("^tap%d+$") or name:match("ovpn") then return "OpenVPN" end
  elseif flags % 2 == 1 then                  -- IFF_TUN
    if name:match("^tun%d") or name:match("ovpn") then return "OpenVPN" end
    return "Tunnel"
  end
  return nil
end

spot.value("bar", { every = 3000 }, function()
  local names = spot.list(NET) or {}
  table.sort(names)
  local up = {}
  for _, name in ipairs(names) do
    local k = kind(name)
    if k and hex(NET .. "/" .. name .. "/flags") % 2 == 1 then   -- IFF_UP
      up[#up + 1] = k .. ": " .. name
    end
  end
  if #up == 0 then return "" end
  local text = "\243\176\150\130"
  if #up > 1 then text = text .. " " .. #up end
  return { text = text, tooltip = table.concat(up, "\n"), class = "up" }
end)

-- --- configs ------------------------------------------------------------------

-- wg-quick takes an interface name of at most 15; spot's "name" holds no "/".
local function good(kind, name)
  if not name or not name:match("^[%w_][%w_.-]*$") then return false end
  if kind == "wg" then return #name <= 15 end
  return kind == "ovpn" and #name <= 64
end

-- The remembered names: { {kind, name}, ... }, nil before the first scan.
local function known()
  local text = spot.read(CACHE)
  if not text then return nil end
  local out = {}
  for kind, name in text:gmatch("(%S+) (%S+)") do
    if good(kind, name) then out[#out + 1] = { kind, name } end
  end
  return out
end

spot.on("configs", function()
  local list = known()
  if not list then return "unscanned" end
  local out = {}
  for _, c in ipairs(list) do
    local state = "-"   -- an OpenVPN service's state is systemd's: the menu asks
    if c[1] == "wg" then
      state = hex(NET .. "/" .. c[2] .. "/flags") % 2 == 1 and "on" or "off"
    end
    out[#out + 1] = c[1] .. " " .. c[2] .. " " .. state
  end
  return table.concat(out, "\n")
end)

local function tell(title, body)
  pcall(function() spot.act("notify.send", { title = title, body = body }) end)
end

local asked = {}   -- root.run's id -> what was asked

local function root(values, text)
  asked[spot.act("root.run", values)] = text
  return "asked"
end

spot.on("scan", function() return root({ name = "list" }, "read the config names") end)

local function change(way)
  return function(a)
    local kind, name = a[1], a[2]
    if not good(kind, name) then error("not a config name this menu handles", 0) end
    return root({ name = kind .. "-" .. way, config = name },
      (way == "up" and "connect " or "disconnect ") .. name)
  end
end
spot.on("up", change("up"))
spot.on("down", change("down"))

local function remember(text)
  local out = {}
  for dir, name in text:gmatch("(/etc/[%w/]+)/([^/\n]+)%.conf") do
    local kind = dir == "/etc/wireguard" and "wg" or "ovpn"
    if good(kind, name) then out[#out + 1] = kind .. " " .. name end
  end
  table.sort(out)
  local ok, why = spot.write(CACHE, table.concat(out, "\n") .. "\n")
  if not ok then return tell("VPN: not remembered", tostring(why)) end
  tell("VPN", #out .. " config(s) found")
end

spot.on("root_ended", function(a)   -- id, entry name, status, "true"/"false", how
  local id, entry, ok = tonumber(a[1]), a[2], a[4] == "true"
  local text = asked[id]
  if not text then return end
  asked[id] = nil
  if entry == "list" then
    -- find fails when one folder is missing, and still lists the other.
    local out = spot.act("root.output", { name = "list", id = id })
    if ok or out.text ~= "" then return remember(out.text) end
  end
  if ok then tell("VPN", text .. ": done")
  else tell("VPN: failed", text .. " (exit " .. tostring(a[3]) .. ")") end
  spot.refresh("bar")
end)
