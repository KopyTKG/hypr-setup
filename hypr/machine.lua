-- Which kind of machine this is, for monitors.lua and workspaces.lua.
-- A laptop has a panel connector in /sys whether or not the panel is on.
local M = { laptop = false }

local function status(port)
  for card = 0, 3 do
    local f = io.open("/sys/class/drm/card" .. card .. "-" .. port .. "/status")
    if f then
      local s = f:read("l")
      f:close()
      return s
    end
  end
end

for _, panel in ipairs({ "eDP-1", "eDP-2", "LVDS-1", "DSI-1" }) do
  if status(panel) then M.laptop = true end
end

-- A desktop's main screen, chosen with bin/arch-monitors. nil when nothing was chosen
-- or it is not plugged in: the first monitor then takes its place.
local f = not M.laptop and io.open((os.getenv("HOME") or "") .. "/.local/state/hypr-display/main")
if f then
  local name = (f:read("l") or ""):match("^[%w-]+$")
  f:close()
  if name and status(name) == "connected" then M.main = name end
end

return M
