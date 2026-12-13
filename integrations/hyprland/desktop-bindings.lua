return function(V, source)
local mainMod = "SUPER"
V.bind(mainMod .. " + Escape",      hl.dsp.exec_cmd("hyprctl kill"))
V.bind(mainMod .. " + Q",           hl.dsp.window.close())
V.bind(mainMod .. " + ALT + Space", hl.dsp.window.float({ action = "toggle" }))
V.bind(mainMod .. " + D",           hl.dsp.window.fullscreen({ mode = 1 }))
V.bind(mainMod .. " + F",           hl.dsp.window.fullscreen())
V.bind(mainMod .. " + J",           hl.dsp.layout("togglesplit"))
V.bind(mainMod .. " + Left",  hl.dsp.focus({ direction = "left" }))
V.bind(mainMod .. " + Right", hl.dsp.focus({ direction = "right" }))
V.bind(mainMod .. " + Up",    hl.dsp.focus({ direction = "up" }))
V.bind(mainMod .. " + Down",  hl.dsp.focus({ direction = "down" }))
V.bind("ALT + Tab",           hl.dsp.window.cycle_next())
V.bind(mainMod .. " + Tab",   hl.dsp.window.cycle_next())
V.bind(mainMod .. " + SHIFT + Up",                   hl.dsp.window.move({ direction = "u" }))
V.bind(mainMod .. " + SHIFT + Right",                hl.dsp.window.move({ direction = "r" }))
V.bind(mainMod .. " + SHIFT + Left",                 hl.dsp.window.move({ direction = "l" }))
V.bind(mainMod .. " + SHIFT + Down",                 hl.dsp.window.move({ direction = "d" }))
V.bind(mainMod .. " + SHIFT + mouse_up",             hl.dsp.window.move({ monitor   = "-1" }))
V.bind(mainMod .. " + SHIFT + mouse_down",           hl.dsp.window.move({ monitor   = "+1" }))
V.bind(mainMod .. " + CONTROL + SHIFT + Right",      hl.dsp.window.move({ workspace = "m+1" }))
V.bind(mainMod .. " + CONTROL + SHIFT + Left",       hl.dsp.window.move({ workspace = "m-1" }))
V.bind(mainMod .. " + CONTROL + SHIFT + mouse_up",   hl.dsp.window.move({ workspace = "m-1" }))
V.bind(mainMod .. " + CONTROL + SHIFT + mouse_down", hl.dsp.window.move({ workspace = "m+1" }))
local function protectFullscreen(action)
    local started = false
    return function()
        -- The native dispatcher requests a release callback. Always deliver it,
        -- even if fullscreen/workspace state changed during an accepted drag.
        if started then started = false; return hl.dispatch(action) end
        local monitor = hl.get_monitor_at_cursor()
        local workspace = monitor and (monitor.active_special_workspace or monitor.active_workspace)
        local fullscreen = workspace and workspace.fullscreen_window
        -- Hyprland now unsets fullscreen when dragging starts. Keep fullscreen
        -- workspaces protected; Super+F explicitly exits fullscreen first.
        if fullscreen and fullscreen.fullscreen == 2 then return end
        started = true
        return hl.dispatch(action)
    end
end
V.bind(mainMod .. " + mouse:272", protectFullscreen(hl.dsp.window.drag()))
V.bind(mainMod .. " + mouse:273", protectFullscreen(hl.dsp.window.resize()))
local function zoomfunction(value)
    local zoomvalue = hl.get_config("cursor:zoom_factor")
    if (zoomvalue + value) > 3.0 then
        hl.config({ cursor = { zoom_factor = 3.0 } })
    elseif (zoomvalue + value) < 1.0 then
        hl.config({ cursor = { zoom_factor = 1.0 } })
    else
        hl.config({ cursor = { zoom_factor = zoomvalue + value } })
    end
end
V.bind(mainMod .. " + Minus", function() zoomfunction(-0.3) end, { repeating = true})
V.bind(mainMod .. " + Plus", function() zoomfunction(0.3) end, { repeating = true })
V.bind(mainMod .. " + code:82", function() zoomfunction(-0.3) end, { repeating = true })
V.bind(mainMod .. " + code:86", function() zoomfunction(0.3) end, { repeating = true })
V.bind(mainMod .. " + Space",      hl.dsp.exec_cmd("qs -c vela ipc call launcher toggle"))
V.bind(mainMod .. " + ALT + C",    hl.dsp.exec_cmd("qs -c vela ipc call launcher power"))
V.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+"),   { locked = true, repeating = true })
V.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { locked = true, repeating = true })
V.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
V.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),    { locked = true })
V.bind("XF86AudioPlay",  hl.dsp.exec_cmd("qs -c vela ipc call media toggle"),   { locked = true })
V.bind("XF86AudioPause", hl.dsp.exec_cmd("qs -c vela ipc call media toggle"),   { locked = true })
V.bind("XF86AudioNext",  hl.dsp.exec_cmd("qs -c vela ipc call media next"),     { locked = true })
V.bind("XF86AudioPrev",  hl.dsp.exec_cmd("qs -c vela ipc call media previous"), { locked = true })
V.bind("Print",               hl.dsp.exec_cmd("qs -c vela ipc call capture open"))
V.bind(mainMod .. " + Print", hl.dsp.exec_cmd(V.capture("desktop")))
V.bind(mainMod .. " + SHIFT + Print", hl.dsp.exec_cmd(V.capture("active-window")))
V.bind(mainMod .. " + CONTROL + Right",       hl.dsp.focus({ workspace = "m+1" }))
V.bind(mainMod .. " + CONTROL + Left",        hl.dsp.focus({ workspace = "m-1" }))
V.bind(mainMod .. " + CONTROL + Down",        hl.dsp.focus({ workspace = "emptym" }))
local scrollMonitorWorkspaces = dofile(source .. "/integrations/hyprland/workspace-cycle.lua")
V.bind(mainMod .. " + mouse_down", scrollMonitorWorkspaces(1))
V.bind(mainMod .. " + mouse_up", scrollMonitorWorkspaces(-1))
V.bind(mainMod .. " + CONTROL + mouse_up",   hl.dsp.focus({ workspace = "m-1" }))
V.bind(mainMod .. " + CONTROL + mouse_down", hl.dsp.focus({ workspace = "m+1" }))
V.bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special" }))
V.bind(mainMod .. " + S",         hl.dsp.workspace.toggle_special())
end
