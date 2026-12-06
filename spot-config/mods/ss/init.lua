-- The lines of `ss -H -tuna`, or `ss -H -tunap`: netid, state, two queue sizes,
-- local, peer, and with -p the process ("sshd(1234)"; "-" when ss names none,
-- as for another user's socket without root). Listening and bound ones first,
-- then established, then the rest; each by local port.
local function listening(state) return state == "LISTEN" or state == "UNCONN" end
local function rank(r) return listening(r.state_name) and 0 or (r.state_name == "ESTAB" and 1 or 2) end
local function port(r) return tonumber(r.key:match(":(%d+)$")) or 0 end

return function(input, options)
  local rows = {}
  for line in input:gmatch("[^\n]+") do
    local proto, state, addr, peer, rest = line:match("^(%a[%w_]*)%s+([%u%-%d]+)%s+%d+%s+%d+%s+(%S+)%s+(%S+)(.*)$")
    if proto then
      local name, pid = rest:match('users:%(%("([^"]*)",pid=(%d+)')
      local process = name and (name .. "(" .. pid .. ")") or nil
      rows[#rows + 1] = {
        -- padded, so that the columns line up in monospace
        label = ("%-5s %-10s %-27s %-27s %s"):format(proto, state, addr, peer, process or "-"),
        key = addr,
        proto = proto,
        state_name = state,
        peer = peer,
        process = process or "",
      }
    end
  end
  -- Text that is not ss output must not look like "no sockets".
  if #rows == 0 and input:match("%S") then error("this is not output of ss -H -tuna") end
  table.sort(rows, function(a, b)
    if rank(a) ~= rank(b) then return rank(a) < rank(b) end
    if port(a) ~= port(b) then return port(a) < port(b) end
    return a.label < b.label
  end)
  return rows
end
