local hosts = spot.use("ssh-hosts")
local icon = "\239\129\187\32\32"

return function(input, options)
  local rows, seen = {}, {}
  for _, h in ipairs(hosts(input)) do
    if not seen[h.group] then
      seen[h.group] = true
      rows[#rows + 1] = { label = icon .. h.group, key = h.group }
    end
  end
  return rows
end
