-- Shared placement fixes, independent of game/workspace policy.
local source = debug.getinfo(1, "S").source:sub(2):match("^(.*)/integrations/hyprland/window%-placement.lua$") or "."
local restoreLaunchWorkspace = dofile(source .. "/integrations/hyprland/launch-workspace.lua")
local floatingStarts = {}
local function offOutput(w)
    local m, at, size = w.monitor, w.at, w.size
    local width, height = m.width / m.scale, m.height / m.scale
    if m.transform % 2 == 1 then width, height = height, width end
    local pos = m.position
    return at.x + size.x <= pos.x or at.x >= pos.x + width
        or at.y + size.y <= pos.y or at.y >= pos.y + height
end

local function settleFloating(w, start, remaining)
    -- Wine may overwrite the initial placement with a late configure request.
    -- Only repair off-output coordinates during the first two seconds; never
    -- keep centering a visible window or undo a later workspace move.
    hl.timer(function()
        if floatingStarts[w.address] ~= start then return end
        if not w.mapped or w.hidden or not w.floating or w.fullscreen ~= 0
            or not w.monitor or not w.workspace or w.workspace.id ~= start.workspace then
            floatingStarts[w.address] = nil
            return
        end
        if offOutput(w) then
            hl.dispatch(hl.dsp.window.center({ window = w }))
        end
        if remaining > 1 then settleFloating(w, start, remaining - 1)
        else floatingStarts[w.address] = nil end
    end, { timeout = 100, type = "oneshot" })
end
local function placeFloating(w)
    if not w.mapped or w.hidden or not w.floating or w.fullscreen ~= 0 then return end
    -- Hyprland has already applied launch tracking and parent/window rules.
    -- Never replace that workspace with the monitor under the pointer at map time.
    hl.dispatch(hl.dsp.window.center({ window = w }))
    if w.xwayland and w.workspace then
        local start = { workspace = w.workspace.id }
        floatingStarts[w.address] = start
        settleFloating(w, start, 20)
    end
end

hl.on("window.open", function(w)
    -- X11 override-redirect menus appear as untitled floating windows here.
    -- Respect an existing on-output anchor before applying launch policy.
    if w.xwayland and w.floating and w.title == ""
        and (w.class == "Godot" or (w.monitor and not offOutput(w))) then return end
    -- Packet Tracer's X11 menus can be untitled or share the main window's title.
    -- The shared title only exempts floating windows, so the tiled main window
    -- still gets launch-workspace recovery.
    if w.xwayland and w.class == "PacketTracer"
        and (w.title == "" or (w.floating and w.title == "Cisco Packet Tracer")) then return end
    restoreLaunchWorkspace(w)
    placeFloating(w)
end)
hl.on("window.close", function(w) floatingStarts[w.address] = nil end)
