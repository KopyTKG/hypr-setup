-- updates: the bar's update count (what bin/arch-indicator-updates did).
--
--   spot watch --waybar updates.bar   waybar custom/updates; empty when up to date
--   spot call updates.refresh         read the count again now (arch-update-check
--                                     calls it when it has written a new one)
--
-- The count itself is arch-update-check's (checkupdates, yay, flatpak, shelly:
-- network and package databases, run by arch-update-check.timer): this mod
-- only reads the five lines it caches in ~/.cache/arch-update-check/count:
-- total, pacman, AUR, flatpak, AppImage.
local SOURCES = { "pacman", "AUR", "flatpak", "AppImage" }

spot.value("bar", { every = 60000 }, function()
  local text = spot.read("~/.cache/arch-update-check/count")
  if not text then return "" end   -- not checked yet; "" hides the module
  local n = {}
  for l in text:gmatch("[^\n]+") do n[#n + 1] = tonumber(l) or 0 end
  local total = n[1] or 0
  if total <= 0 then return "" end
  local tip = { total .. " update(s) available" }
  for i, name in ipairs(SOURCES) do
    if (n[i + 1] or 0) > 0 then tip[#tip + 1] = "  " .. n[i + 1] .. " " .. name end
  end
  return { text = "\243\176\154\176 " .. total, tooltip = table.concat(tip, "\n"), class = "updates" }
end)

spot.on("refresh", function()
  spot.refresh("bar")
  return "ok"
end)
