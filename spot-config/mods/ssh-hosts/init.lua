-- A host's group is the nearest "# group: NAME" line above it in its file, else
-- the folder the file lies in under .ssh, else "Ungrouped". Wildcard hosts and
-- git forges (nothing to log in to) are left out. Hosts are sorted in a group,
-- groups keep the order in which they are first seen.
local icon = "\239\136\179\32\32"
local forges = { ["github.com"] = true, ["gitlab.com"] = true, ["bitbucket.org"] = true, ["aur.archlinux.org"] = true }

return function(input, options)
  local order, groups, files = {}, {}, 0
  local group = "Ungrouped"
  for line in input:gmatch("[^\n]+") do
    local file = line:match("^### file (.+)$")
    local marked = line:match("^%s*#%s*[Gg]roup%s*:%s*(.-)%s*$")
    if file then
      files = files + 1
      group = file:match("/%.ssh/([^/]+)/[^/]+$") or "Ungrouped"
    elseif marked and marked ~= "" then
      group = marked
    else
      local first, rest = line:match("^%s*(%S+)%s+(.*)$")
      if first and first:lower() == "host" then
        for host in rest:gmatch("%S+") do
          if not host:find("[*?!]") and not forges[host] then
            if not groups[group] then groups[group], order[#order + 1] = {}, group end
            groups[group][host] = true
          end
        end
      end
    end
  end
  if files == 0 and input:match("%S") then error("this is not SSH config text marked with its files") end
  local rows = {}
  for _, name in ipairs(order) do
    local hosts = {}
    for host in pairs(groups[name]) do hosts[#hosts + 1] = host end
    table.sort(hosts)
    for _, host in ipairs(hosts) do
      rows[#rows + 1] = { label = icon .. host, key = host, group = name }
    end
  end
  return rows
end
