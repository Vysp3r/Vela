local cycle = dofile('integrations/hyprland/workspace-cycle.lua')
local monitor, commands = {name='DP-1'}, {}
hl = {
    get_monitor_at_cursor=function() return monitor end,
    exec_cmd=function(command) table.insert(commands, command) end,
}
cycle(1)(); assert(commands[1]=="qs -c vela ipc call workspace cycle 1 'DP-1'")
cycle(-1)(); assert(commands[2]=="qs -c vela ipc call workspace cycle -1 'DP-1'")
monitor.name="Display 'quoted'"
cycle(1)(); assert(commands[3]=="qs -c vela ipc call workspace cycle 1 'Display '\\''quoted'\\'''" )
monitor=nil;cycle(1)();assert(#commands==3)
print('PASS: pointer-monitor cycling delegates to Vela visual order, with safely quoted names')
