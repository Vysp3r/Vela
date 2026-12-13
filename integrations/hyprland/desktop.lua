-- Shared implementation. Private overrides receive this API after defaults load.
local source = debug.getinfo(1, "S").source:sub(2):match("^(.*)/integrations/hyprland/desktop.lua$") or "."
local V = { bindings = {}, apps = { terminal = "xdg-terminal-exec" } }
function V.quote(value) return "'" .. value:gsub("'", "'\\''") .. "'" end
function V.bind(key, action, options)
    if V.bindings[key] then V.bindings[key]:set_enabled(false) end
    V.bindings[key] = hl.bind(key, action, options)
end
function V.unbind(key)
    if V.bindings[key] then V.bindings[key]:set_enabled(false); V.bindings[key] = nil end
end
function V.launch(command)
    local monitor = hl.get_active_monitor()
    local workspace = monitor and (monitor.active_special_workspace or monitor.active_workspace)
    local origin = ""
    if workspace then
        local selector = workspace.id > 0 and tostring(workspace.id)
            or (workspace.special and workspace.name or "name:" .. workspace.name)
        local value = ("VELA_LAUNCH_WORKSPACE=" .. selector):gsub("\\", "\\\\"):gsub('"', '\\"')
        origin = " -p " .. V.quote('Environment="' .. value .. '" "VELA_LAUNCH_TIME=' .. os.time() .. '"')
    end
    hl.exec_cmd('uwsm app -t service -p "Environment=HL_INITIAL_WORKSPACE_TOKEN=$HL_INITIAL_WORKSPACE_TOKEN"'
        .. origin .. ' -- ' .. command)
end
function V.capture(mode)
    return "qs -c vela ipc call capture screenshot " .. V.quote(mode)
end
function V.numberedWorkspaces(count)
    for i = 1, count do
        local key = "code:" .. (i % 10 == 0 and 19 or 9 + i % 10)
        V.bind("SUPER + CONTROL + " .. key, hl.dsp.focus({workspace = "m~" .. i}))
        V.bind("SUPER + SHIFT + CONTROL + " .. key, hl.dsp.window.move({workspace = "m~" .. i}))
        V.bind("SUPER + SHIFT + ALT + " .. key, hl.dsp.window.move({workspace = "m~" .. i, follow = false}))
    end
end
function V.displayLayout(outputs, disabled)
    for _, output in ipairs(outputs) do
        hl.monitor({output = output.name, mode = output.mode, position = output.position,
            scale = output.scale, bitdepth = output.bitdepth, cm = output.cm, vrr = output.vrr})
    end
    for _, name in ipairs(disabled or {}) do hl.monitor({output = name, disabled = true}) end
end
local workspaceGroups = {}
local function reconcileWorkspaceGroups(removed)
    local owners, missing = {}, false
    for _, group in ipairs(workspaceGroups) do
        local monitor = hl.get_monitor(group.monitor)
        group.output = monitor and monitor ~= removed and not monitor.is_mirror and monitor or nil
        missing = missing or not group.output
        for id = group.first, group.first + group.count - 1 do
            owners[id] = group.output or false
        end
    end

    local workspaces, occupied = {}, {}
    if missing then
        for _, workspace in ipairs(hl.get_workspaces()) do
            local monitor = workspace.monitor
            if monitor and not workspace.special then
                local entries = workspaces[monitor.name] or {}
                workspaces[monitor.name] = entries
                table.insert(entries, workspace)
                if workspace.windows > 0 then
                    local windows = occupied[monitor.name] or {}
                    occupied[monitor.name] = windows
                    table.insert(windows, workspace)
                end
            end
        end
    end

    for _, group in ipairs(workspaceGroups) do
        local monitor, keep = group.output, {}
        if monitor then
            local active = monitor.active_workspace
            local hasWindows, incoming = {}, 0
            for _, workspace in ipairs(occupied[monitor.name] or {}) do
                local owner = owners[workspace.id]
                if owner == monitor then hasWindows[workspace.id] = true
                elseif not owner then incoming = incoming + 1 end
            end
            -- Spend overflow on empty slots, leaving the current one until last.
            local empty = {}
            for id = group.first + group.count - 1, group.first, -1 do
                keep[id] = true
                if not hasWindows[id] and (not active or id ~= active.id) then
                    table.insert(empty, id)
                end
            end
            if active and keep[active.id] and not hasWindows[active.id] then
                table.insert(empty, active.id)
            end
            for i = 1, math.min(incoming, #empty) do keep[empty[i]] = false end

            -- An empty workspace stays alive while active. Switch only if it
            -- would otherwise survive cleanup and there is a local replacement.
            if active and (keep[active.id] == false or owners[active.id] == false)
                and active.windows == 0 then
                for _, workspace in ipairs(workspaces[monitor.name] or {}) do
                    if workspace ~= active and (keep[workspace.id]
                        or (not owners[workspace.id] and workspace.windows > 0)) then
                        hl.dispatch(hl.dsp.focus({workspace = workspace}))
                        break
                    end
                end
            end
        end
        for id = group.first, group.first + group.count - 1 do
            local persistent = keep[id] == true
            if persistent ~= group.persistent[id] then
                -- Hyprland merges this field into the existing rule. The
                -- monitor assignment and default still apply at reconnect.
                hl.workspace_rule({workspace = tostring(id), persistent = persistent})
                group.persistent[id] = persistent
            end
        end
    end
end
function V.workspaceGroups(groups)
    if #workspaceGroups == 0 and #groups > 0 then
        hl.on("hyprland.start", function() reconcileWorkspaceGroups() end)
        hl.on("config.reloaded", function() reconcileWorkspaceGroups() end)
        hl.on("monitor.added", function() reconcileWorkspaceGroups() end)
        hl.on("monitor.removed", reconcileWorkspaceGroups)
    end
    for _, group in ipairs(groups) do
        local persistent = {}
        for i = 0, group.count - 1 do
            hl.workspace_rule({workspace = tostring(group.first + i), monitor = group.monitor,
                default = i == 0, persistent = true})
            persistent[group.first + i] = true
        end
        table.insert(workspaceGroups, {first = group.first, count = group.count,
            monitor = group.monitor, persistent = persistent})
    end
end
function V.xwaylandScaling()
    hl.config({xwayland = {force_zero_scaling = true}})
    -- Hyprland 0.56.2 verify-config destroys timers without an event-loop manager.
    if os.getenv("VELA_VERIFY_CONFIG") == "1" then return end
    local pending
    local function refresh()
        if pending then pending:set_timeout(350); pending:set_enabled(true)
        else pending = hl.timer(function()
            hl.exec_cmd(V.quote(source .. "/integrations/hyprland/xwayland-scale.sh"))
        end, {timeout = 350, type = "oneshot"}) end
    end
    for _, event in ipairs({"hyprland.start", "config.reloaded", "monitor.layout_changed", "monitor.added", "monitor.removed"}) do hl.on(event, refresh) end
end
hl.monitor({output = "", mode = "preferred", position = "auto", scale = "auto"})
hl.config({
    general = {gaps_in = 3, gaps_out = 8, border_size = 2, resize_on_border = true,
        col = {active_border = "rgba(8ab4f8ff)", inactive_border = "rgba(3b3b3bff)"}},
    decoration = {rounding = 10, active_opacity = 1, inactive_opacity = 1, blur = {enabled = false}},
    dwindle = {preserve_split = true},
    render = {direct_scanout = 2},
    misc = {initial_workspace_tracking = 1, disable_hyprland_logo = true,
        mouse_move_enables_dpms = true, key_press_enables_dpms = true,
        disable_splash_rendering = true, background_color = "rgba(000000ff)"},
})
hl.curve("velaEase", {type = "bezier", points = {{0.15, 0}, {0.1, 1}}})
hl.animation({leaf = "global", enabled = true, speed = 3, bezier = "velaEase"})
dofile(source .. "/integrations/hyprland/compatibility.lua")
dofile(source .. "/integrations/hyprland/window-placement.lua")
dofile(source .. "/integrations/hyprland/desktop-bindings.lua")(V, source)
V.bind("SUPER + Return", function()
    if V.apps.terminal == "xdg-terminal-exec" then
        V.launch(V.quote(source .. "/.local/bin/vela-backend") .. " terminal")
    else
        V.launch(V.apps.terminal)
    end
end)
V.bind("SUPER + L", hl.dsp.exec_cmd("loginctl lock-session"))
for i = 1, 3 do
    V.bind("SUPER + code:" .. (9 + i), hl.dsp.focus({workspace = "m~" .. i}))
end
-- UWSM owns startup; no duplicate shell, idle daemon or authentication agent.
return V
