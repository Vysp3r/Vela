-- Per-launch fallback for Hyprland tokens invalidated by a closing splash window.
-- This runs synchronously before floating/game placement. A bounded procfs read
-- avoids an asynchronous worker moving a window after game routing or user input.
local function origin(pid)
    if type(pid) ~= "number" or pid <= 0 or pid % 1 ~= 0 then return nil end
    local file = io.open("/proc/" .. tostring(pid) .. "/environ", "rb")
    if not file then return nil end
    local data = file:read(65537)
    file:close()
    if not data or #data > 65536 then return nil end
    local selector, launched
    for field in data:gmatch("([^%z]+)%z") do
        local value = field:match("^VELA_LAUNCH_WORKSPACE=(.+)$")
        if value and #value <= 256 and not value:find("[%c]") then selector = value end
        launched = tonumber(field:match("^VELA_LAUNCH_TIME=(%d+)$")) or launched
    end
    -- Inherited metadata belongs to startup, not every future browser window
    -- or game spawned by a long-running launcher. Ignore old unbounded markers.
    local age = launched and os.time() - launched
    if age and age >= 0 and age <= 120 then return selector end
end
return function(window)
    if not window.mapped or window.hidden then return end
    for _, tag in ipairs(window.tags or {}) do
        if tag == "vela-no-launch-tracking" then return end
    end
    local selector = origin(window.pid)
    if not selector then return end
    for _, other in ipairs(hl.get_windows()) do
        if other.address ~= window.address and other.pid == window.pid
            and other.mapped and not other.hidden and not other.floating then
            return
        end
    end
    local workspace = hl.get_workspace(tonumber(selector) or selector)
    -- Never recreate a removed workspace or recover onto a disconnected output.
    if not workspace or not workspace.monitor or workspace == window.workspace then return end
    hl.dispatch(hl.dsp.window.move({window = window, workspace = selector, follow = false}))
end
