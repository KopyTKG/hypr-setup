-- Workspace split for any second screen: 1-5 are pinned to the laptop panel,
-- 6-10 follow whichever external monitor is plugged in (name doesn't matter).
-- Both halves are pinned, otherwise a workspace opened from the other screen
-- (say Super+5 while focused on the external) just stays there. With no
-- external connected, rules for a missing monitor simply fall back to the
-- panel, so nothing is stranded. On a machine without a panel, its main screen
-- (machine.lua), or else the first monitor, takes the panel's place.

local machine = require("machine")
local INTERNAL = machine.laptop and { "eDP", "LVDS", "DSI" } or { machine.main }   -- {} when none is chosen

local function is_internal(name)
    for _, p in ipairs(INTERNAL) do
        if name:sub(1, #p) == p then return true end
    end
    return false
end

local function pin(mon)
    if not mon then return end
    if #INTERNAL == 0 then INTERNAL[1] = mon.name end
    local first, last = 6, 10
    if is_internal(mon.name) then first, last = 1, 5 end
    for i = first, last do
        local rule = { workspace = tostring(i), monitor = mon.name, default = (i == first) }
        -- a free column at the right of 6, for desktop widgets (spot-config/clock.toml:
        -- 320 wide, 16 from the edge)
        if i == 6 then rule.gaps_out = { top = 10, right = 346, bottom = 10, left = 10 } end
        hl.workspace_rule(rule)
    end
end

hl.on("monitor.added", pin)

-- Monitors that are already up when the config loads (startup, reload).
for _, mon in ipairs(hl.get_monitors()) do pin(mon) end
