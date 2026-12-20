-- Policy tests without a compositor or real display changes.
local events, spaces, windows, rules = {}, {}, {}, {}
local chosen, current, moves, centers, timers
local left, right = {name="DP-1", width=3840, height=2160, scale=1.5, transform=0, position={x=0,y=0}}, {name="DP-2", width=3840, height=2160, scale=1.5, transform=0, position={x=2560,y=0}}
local function workspace(id, name, monitor)
    local ws = {id=id, name=name or tostring(id), monitor=monitor}
    spaces[id], spaces["name:" .. ws.name] = ws, ws
    return ws
end
local one, four = workspace(1,nil,left), workspace(4,nil,right)
function left:set_workspace(spec)
    assert(type(spec)=='table' and type(spec.workspace)=='string',
        "HLMonitor.set_workspace requires a table with a workspace selector")
    self.active_workspace=assert(spaces['name:' .. spec.workspace])
end
right.set_workspace=left.set_workspace
local launchEnvironments = {}
local launchTime = 'VELA_LAUNCH_TIME=' .. os.time() .. '\0'
local nativeOpen=io.open
io.open=function(path, mode)
    local pid = path:match("^/proc/(%d+)/environ$")
    if pid and launchEnvironments[tonumber(pid)] then
        return {read=function() return launchEnvironments[tonumber(pid)] end, close=function() end}
    end
    if path:match('/vela/gaming%-monitor$') then
        if chosen == nil then return nil end
        return {read=function() return chosen end, close=function() end}
    end
    return nativeOpen(path,mode)
end
local function reset()
    events,windows,rules,moves,centers,timers={},{},{},{},{},{}
    spaces={[1]=one,[4]=four,["name:1"]=one,["name:4"]=four}
    windows.desktopLeft={address='desktopLeft',mapped=true,workspace=one}
    windows.desktopRight={address='desktopRight',mapped=true,workspace=four}
    left.active_workspace,right.active_workspace,current=one,four,left
    hl={
        on=function(event,fn) events[event]=fn end,
        get_monitors=function() return {left,right} end,
        get_active_monitor=function() return current end,
        get_monitor=function(name) return name==left.name and left or name==right.name and right or nil end,
        get_workspace=function(key) return type(key)=='table' and key or spaces[key] end,
        get_workspaces=function()
            local result={}; for key,ws in pairs(spaces) do
                if type(key)=='number' then table.insert(result,ws) end
            end; return result
        end,
        get_workspace_windows=function(ws)
            local result={}; for _,w in pairs(windows) do if w.workspace==ws then table.insert(result,w) end end; return result
        end,
        get_windows=function() local r={}; for _,w in pairs(windows) do table.insert(r,w) end; return r end,
        workspace_rule=function(spec) rules[spec.workspace]=spec; return {set_enabled=function() end} end,
        timer=function(fn,opts) assert(opts.type=='oneshot' and opts.timeout==100); table.insert(timers,fn) end,
        dsp={window={center=function(s) s.kind='center'; return s end,tag=function(s) s.kind='tag'; return s end,move=function(s) s.kind='move'; return s end}},
        dispatch=function(s)
            if s.kind=='center' then
                table.insert(centers,s.window); local m=s.window.workspace.monitor
                s.window.at={x=m.position.x+(m.width/m.scale-s.window.size.x)/2,y=(m.height/m.scale-s.window.size.y)/2}; return
            end
            if s.kind=='tag' then table.insert(s.window.tags,s.tag:sub(2)); return end
            local ws=spaces[s.workspace] or spaces[tonumber(s.workspace)]
            if not ws then
                local m=hl.get_monitor(rules[s.workspace].monitor)
                ws=workspace(-100-#moves,s.workspace:sub(6),m)
            end
            s.window.workspace=ws; s.window.monitor=ws.monitor
            if s.follow then ws.monitor.active_workspace=ws end
            table.insert(moves,s)

        end,
    }
    dofile((os.getenv('PWD') or '.') .. '/integrations/hyprland/window-placement.lua')
end
local function open(title,floating)
    local w={address=tostring(#moves+1),title=title,class='steam_app_test',mapped=true,hidden=false,
        floating=floating or false,fullscreen=floating and 0 or 2,monitor=current,tags={},workspace=current.active_workspace,at={x=-1622,y=506},size={x=684,y=428}}
    windows[w.address]=w
    events['window.open'](w)
    return w
end
-- Native launch tracking has already placed the window away from the pointer.
reset()
local f={address='generic',title='Utility',class='arbitrary-app',mapped=true,hidden=false,
    floating=true,fullscreen=0,monitor=left,tags={},workspace=one,xwayland=true,
    at={x=-1622,y=506},size={x=684,y=428}}
windows[f.address]=f
current=right
events['window.open'](f)
assert(f.workspace==one and f.monitor==left and #centers==1)
assert(#moves==0 and right.active_workspace==four, "Floating helper must preserve compositor launch placement")
assert(#f.tags==0, 'Floating utilities must not acquire game routing')
f.at={x=-1622,y=506}; table.remove(timers,1)()
assert(#centers==2 and f.at.x==938 and f.at.y==506, 'Late X11 position must recover')
f.at={x=100,y=100}; table.remove(timers,1)()
assert(#centers==2 and f.at.x==100, 'Visible manual positioning must survive')
f.workspace=four; f.monitor=right; table.remove(timers,1)()
assert(#timers==0 and f.workspace==four, 'Manual workspace moves cancel recovery')
reset(); f=open('Generic utility',true); f.xwayland=true
events['window.open'](f)
local initial=#centers
for _=1,20 do table.remove(timers,1)() end
assert(#timers==0 and #centers==initial, 'Startup recovery must expire')
events['window.open'](f); events['window.close'](f)
table.remove(timers,1)(); assert(#timers==0, 'Closed windows cancel recovery')
print('PASS: generic floating placement, late X11 coordinates, manual moves, expiry and close')

reset()
local menu={address='godot-menu',title='',class='Godot',mapped=true,hidden=false,
    floating=true,fullscreen=0,monitor=left,tags={},workspace=one,xwayland=true,
    at={x=32,y=54},size={x=248,y=308}}
windows[menu.address]=menu
events['window.open'](menu)
assert(menu.at.x==32 and menu.at.y==54 and #centers==0 and #timers==0 and #moves==0,
    'Godot menus must preserve their anchor without scheduling position recovery')
menu.title='Editor Settings'
events['window.open'](menu)
assert(#centers==1 and #timers==1, 'Named Godot dialogs retain normal floating placement')
print('PASS: Godot menu anchors and normal dialog placement')

reset()
launchEnvironments[1234] = "VELA_LAUNCH_WORKSPACE=4\0" .. launchTime
menu = {address='tray',pid=1234,title='',class='arbitrary-app',mapped=true,hidden=false,
    floating=true,fullscreen=0,monitor=left,tags={},workspace=one,xwayland=true,
    at={x=458,y=636},size={x=164,y=152}}
windows[menu.address]=menu
events['window.open'](menu)
assert(menu.at.x==458 and menu.at.y==636 and menu.workspace==one
    and #centers==0 and #timers==0 and #moves==0, 'X11 menu lost its anchor or workspace')
launchEnvironments[1234] = nil
menu.at={x=-164,y=636}
events['window.open'](menu)
assert(#centers==1 and #timers==1, 'Fully offscreen utility still needs recovery')
menu.xwayland=false
events['window.open'](menu)
assert(#centers==2, 'Native floating placement must be unchanged')
print('PASS: untitled X11 popup anchors, offscreen recovery and native placement')

reset()
launchEnvironments[1234] = "VELA_LAUNCH_WORKSPACE=4\0" .. launchTime
menu = {address='packet-tracer-menu',pid=1234,title='',class='PacketTracer',mapped=true,hidden=false,
    floating=true,fullscreen=0,monitor=left,tags={},workspace=one,xwayland=true,
    at={x=32,y=54},size={x=248,y=308}}
windows[menu.address]=menu
for _, title in ipairs({'', 'Cisco Packet Tracer'}) do
    menu.title=title
    events['window.open'](menu)
    assert(menu.at.x==32 and menu.at.y==54 and menu.workspace==one
        and #centers==0 and #timers==0 and #moves==0,
        'Packet Tracer menus must preserve their anchor even with launch workspace metadata')
end
local packetTracerMain = {address='packet-tracer-main',pid=1234,title='Cisco Packet Tracer',
    class='PacketTracer',mapped=true,hidden=false,floating=false,fullscreen=0,
    monitor=left,tags={},workspace=one,xwayland=true}
events['window.open'](packetTracerMain)
assert(packetTracerMain.workspace==four and #moves==1,
    'The tiled Packet Tracer main window retains launch-workspace recovery')
launchEnvironments[1234] = nil
menu.title='Preferences'
events['window.open'](menu)
assert(#centers==1 and #timers==1, 'Packet Tracer dialogs retain normal floating placement')
print('PASS: Packet Tracer menu anchors, main window launch workspace and normal dialog placement')

-- A splash claims Hyprland's token, then closes before the application's main
-- window maps on the pointer's monitor. The independent per-launch value survives.
reset()
launchEnvironments[1234] = "IGNORED=value\0VELA_LAUNCH_WORKSPACE=1\0" .. launchTime
local splash = {address="splash",pid=1234,title="Starting",class="generic",mapped=true,
    hidden=false,floating=true,fullscreen=0,monitor=left,workspace=one,tags={},
    at={x=10,y=10},size={x=200,y=100}}
windows[splash.address]=splash; events['window.open'](splash)
events['window.close'](splash); windows[splash.address]=nil
current=right
local main = {address="main",pid=1234,title="Application",class="generic",mapped=true,
    hidden=false,floating=false,fullscreen=0,monitor=right,workspace=four,tags={}}
windows[main.address]=main; events['window.open'](main)
assert(main.workspace==one and main.monitor==left and right.active_workspace==four)
assert(#moves==1 and moves[1].follow==false, 'Restore origin without switching focus')
main.workspace=four; main.monitor=right
assert(main.workspace==four, 'Do not keep enforcing origin after a manual move')
main.tags={"vela-no-launch-tracking"}; events['window.open'](main)
assert(main.workspace==four, 'Explicit app placement can opt out')
main.tags={}; launchEnvironments[1234]="VELA_LAUNCH_WORKSPACE=99\0" .. launchTime
events['window.open'](main); assert(main.workspace==four, 'Removed workspace must not be recreated')
launchEnvironments[1234]=string.rep("x",65537)
events['window.open'](main); assert(main.workspace==four, 'Bound the metadata read')
print('PASS: splash-close fallback, inherited origin, opt-out, missing workspace and bounded reads')

-- Same output: the user switches from the launch workspace to another workspace
-- before the main window appears. Its placement must not follow that switch.
reset()
local two = workspace(2, nil, left)
left.active_workspace = two
current = left
launchEnvironments[1234] = "VELA_LAUNCH_WORKSPACE=1\0" .. launchTime
local delayed = {address="delayed",pid=1234,title="Delayed app",class="generic",mapped=true,
    hidden=false,floating=false,fullscreen=0,monitor=left,workspace=two,tags={}}
windows[delayed.address] = delayed
events['window.open'](delayed)
assert(delayed.workspace==one and left.active_workspace==two,
    'Opening a delayed app must neither follow nor undo a same-output workspace switch')
print('PASS: same-monitor workspace switch during delayed launch')

chosen=nil; reset()
local browser={address='browser-new',pid=1234,class='browser',title='New window',mapped=true,
    hidden=false,floating=false,fullscreen=0,monitor=right,workspace=four,tags={}}
windows[browser.address]=browser
for _, marker in ipairs({'', 'VELA_LAUNCH_TIME=' .. (os.time()-121) .. '\0',
                         'VELA_LAUNCH_TIME=' .. (os.time()+60) .. '\0'}) do
    launchEnvironments[1234]='VELA_LAUNCH_WORKSPACE=1\0' .. marker
    events['window.open'](browser)
    assert(browser.workspace==four and #moves==0, 'Missing, expired or future launch time must not route new windows')
end
launchEnvironments[1234]='VELA_LAUNCH_WORKSPACE=1\0' .. launchTime
windows.existing={address='browser-existing',pid=1234,mapped=true,hidden=false,floating=false,workspace=one}
events['window.open'](browser)
assert(browser.workspace==four and #moves==0, 'Established process must not pin new windows to its startup workspace')
windows.existing=nil
events['window.open'](browser)
assert(browser.workspace==one, 'Fresh startup still repairs launch placement')
print('PASS: stale/legacy/future markers, existing process windows and fresh startup fallback')
