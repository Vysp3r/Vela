-- Evaluate the production shared config without a compositor or executing commands.
local bindings, rules, config, commands, events, timers = {}, {}, {}, {}, {}, {}
local monitors, workspaces, workspaceRules = {}, {}, {}
local function emit(event, ...)
    for _, callback in ipairs(events[event] or {}) do callback(...) end
end
local function dispatchTree()
    return setmetatable({}, {__index=function(t,k)
        local value=dispatchTree(); rawset(t,k,value); return value
    end, __call=function(_,value) return value or {} end})
end
hl = {
    dsp=dispatchTree(),
    bind=function(key, action)
        local binding={key=key, action=action, enabled=true}
        function binding:set_enabled(value) self.enabled=value end
        table.insert(bindings,binding); return binding
    end,
    config=function(value) table.insert(config,value) end,
    window_rule=function(value) table.insert(rules,value) end,
    monitor=function() end,
    workspace_rule=function(value)
        local rule = workspaceRules[value.workspace] or {}
        for key, field in pairs(value) do rule[key] = field end
        workspaceRules[value.workspace] = rule
    end,
    curve=function() end, animation=function() end,
    get_active_monitor=function() return {active_workspace={id=4,name="4"}} end,
    get_monitors=function() return {} end, get_windows=function() return {} end,
    get_monitor=function(selector) return monitors[selector] end,
    get_workspaces=function() return workspaces end,
    on=function(event,callback)
        events[event] = events[event] or {}
        table.insert(events[event], callback)
    end,
    exec_cmd=function(command) table.insert(commands,command) end,
    timer=function(callback,options)
        local t={callback=callback,options=options}
        function t:set_timeout(value) self.timeout=value end
        function t:set_enabled(value) self.enabled=value end
        table.insert(timers,t); return t
    end,
}
local V
local pointerMonitor, mouseActions = nil, 0
local workspaceFocus
hl.get_monitor_at_cursor = function() return pointerMonitor end
-- Native dispatchers are opaque userdata, not callable Lua functions.
local mouseDispatcher = {}
local mouseResult = {pass_event = false}
hl.dsp.window.drag = function() return mouseDispatcher end
hl.dsp.window.resize = hl.dsp.window.drag
hl.dispatch = function(action)
    if action.workspace then
        workspaceFocus = action.workspace
        workspaceFocus.monitor.active_workspace = workspaceFocus
        return
    end
    assert(action == mouseDispatcher, 'Dispatch the native mouse action')
    mouseActions = mouseActions + 1
    return mouseResult
end
if os.getenv('VELA_TEST_DESKTOP_LOADER') then
    dofile('integrations/desktop/hyprland.lua')
    V = VELA_DESKTOP
else
    V = dofile('integrations/hyprland/desktop.lua')
end
assert(config[1].misc.initial_workspace_tracking==1)
for _, key in ipairs({'SUPER + mouse:272', 'SUPER + mouse:273'}) do
    local action = V.bindings[key].action
    local before = mouseActions
    pointerMonitor = {active_workspace = {fullscreen_window = {fullscreen = 2}}}
    action(); assert(mouseActions == before, 'Do not drag or resize out of fullscreen')
    pointerMonitor.active_workspace.fullscreen_window = nil
    assert(action() == mouseResult, 'Forward the native dispatcher result')
    assert(mouseActions == before + 1, 'Normal windows remain draggable')
    pointerMonitor.active_workspace.fullscreen_window = {fullscreen = 2}
    assert(action() == mouseResult, 'Forward the native release result')
    assert(mouseActions == before + 2, 'Always release an accepted drag')
    pointerMonitor.active_special_workspace = {}
    action(); action()
    assert(mouseActions == before + 4, 'An open special workspace takes precedence')
end
for _,rule in ipairs(rules) do
    assert(rule.fullscreen_state~=2 and rule.suppress_event~='maximize')
    assert(not rule.workspace, 'Compatibility must preserve launch workspace')
end
local previous=V.bindings['SUPER + L']; V.bind('SUPER + L',{})
assert(not previous.enabled and V.bindings['SUPER + L'].enabled)
assert(V.apps.terminal == 'xdg-terminal-exec')
V.bindings['SUPER + Return'].action()
assert(commands[1]:find('uwsm app -t service', 1, true))
assert(commands[1]:find('/.local/bin/vela-backend', 1, true))
assert(commands[1]:sub(-8)=='terminal')
commands[1] = nil
V.apps.terminal='custom-terminal'
V.bindings['SUPER + Return'].action()
assert(commands[1]:find('HL_INITIAL_WORKSPACE_TOKEN=$HL_INITIAL_WORKSPACE_TOKEN',1,true))
assert(commands[1]:sub(-15)=='custom-terminal')
assert(commands[1]:find('VELA_LAUNCH_WORKSPACE=4',1,true))
assert(commands[1]:find('VELA_LAUNCH_TIME=' .. os.time(),1,true))
V.unbind('SUPER + L'); assert(not V.bindings['SUPER + L'])
assert(V.bindings['Print'].action == 'qs -c vela ipc call capture open')
assert(V.bindings['SUPER + Space'].action == 'qs -c vela ipc call launcher toggle')
assert(not V.bindings['SUPER + X'])
assert(not V.bindings['SUPER + Z'])
assert(V.capture('desktop') == "qs -c vela ipc call capture screenshot 'desktop'")
assert(V.capture('active-window') == "qs -c vela ipc call capture screenshot 'active-window'")
for i = 1, 3 do
    local binding = V.bindings['SUPER + code:' .. (9 + i)]
    assert(binding and binding.action.workspace == 'm~' .. i,
        'The first three physical number keys must select workspaces on the focused monitor')
end
for i = 1, 9 do
    assert(not V.bindings['SUPER + ' .. i], 'Global workspace-number bindings should be absent')
    if i > 3 then assert(not V.bindings['SUPER + code:' .. (9 + i)]) end
end
local first, second = {name="HEADLESS-1"}, {name="HEADLESS-2"}
monitors[first.name], monitors[second.name] = first, second
for id = 1, 6 do
    workspaces[id] = {id=id, monitor=id <= 3 and first or second, windows=0}
end
first.active_workspace, second.active_workspace = workspaces[1], workspaces[4]
V.workspaceGroups({{monitor=first.name, first=1, count=3}, {monitor=second.name, first=4, count=3}})
emit("hyprland.start")
for id = 1, 6 do assert(workspaceRules[tostring(id)].persistent) end

-- The compositor has rehomed the workspaces by the time monitor.removed runs.
for id = 4, 6 do workspaces[id].monitor = first end
first.active_workspace = workspaces[4]
workspaces[1].windows, workspaces[5].windows = 1, 1
emit("monitor.removed", second)
assert(workspaceFocus == workspaces[1], "Leave the inherited empty active workspace")
assert(workspaceRules["1"].persistent and workspaceRules["2"].persistent and not workspaceRules["3"].persistent,
    "One incoming occupied workspace replaces one empty slot")
for id = 4, 6 do
    assert(not workspaceRules[tostring(id)].persistent, "Let the compositor drop empty disconnected slots")
    assert(workspaceRules[tostring(id)].monitor == second.name, "Preserve the monitor assignment")
end
assert(workspaceRules["4"].default, "Preserve the returning monitor's default")
monitors[second.name] = nil
workspaces[2].windows, workspaces[4].windows = 1, 1
first.active_workspace = workspaces[3]
emit("monitor.removed", second)
assert(not workspaceRules["3"].persistent and first.active_workspace == workspaces[1],
    "Remove the active empty slot when four occupied workspaces already exceed the target")
assert(workspaceRules["1"].persistent and workspaceRules["2"].persistent, "Protect occupied local slots")

monitors[second.name] = second
for id = 4, 6 do workspaces[id].monitor = second end
emit("monitor.added", second)
for id = 1, 6 do assert(workspaceRules[tostring(id)].persistent, "Restore slots on reconnect") end

V.xwaylandScaling(); assert(#timers==0)
emit('monitor.layout_changed'); assert(#timers==1)
emit('monitor.layout_changed'); assert(#timers==1 and timers[1].timeout==350)
timers[1].callback(); assert(commands[2]:find('xwayland-scale.sh',1,true))
print('DESKTOP_CONFIG_PASS: shared rules, workspace hotplug, override replacement, launch token, capture, event debounce')
