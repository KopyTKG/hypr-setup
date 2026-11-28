-- One "Label | URL" per line; lines starting with # and blank ones are ignored.
local icon = "\239\130\174\32\32"

return function(input, options)
  local rows, other = {}, 0
  for line in input:gmatch("[^\n]+") do
    if not line:match("^%s*#") and line:match("%S") then
      local label, url = line:match("^%s*([^|]-)%s*|%s*([^|]-)%s*$")
      if label and label ~= "" and url ~= "" then
        rows[#rows + 1] = { label = icon .. label, key = url }
      else
        other = other + 1
      end
    end
  end
  if #rows == 0 and other > 0 then error("no line reads as: Label | URL") end
  return rows
end
