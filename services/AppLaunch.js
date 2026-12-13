.pragma library
.import "WorkspaceLogic.js" as WorkspaceLogic

function shellQuote(value) {
    return "'" + String(value).replace(/'/g, "'\\''") + "'";
}
function request(argv, usingLua) {
    if (!argv.length || argv.some(arg => typeof arg !== "string" || /[\x00\r\n]/.test(arg))) return "";
    // Hyprland supplies a fresh token. UWSM service mode does not forward it
    // automatically, so pass it as a per-app property, never session-wide state.
    const command = "uwsm app -t service -p \"Environment=HL_INITIAL_WORKSPACE_TOKEN=$HL_INITIAL_WORKSPACE_TOKEN\" -- "
        + argv.map(shellQuote).join(" ");
    // Shared compositor launch captures the workspace before asynchronous startup.
    // Independent configs retain native token forwarding without requiring Vela Lua.
    if (!usingLua) return "exec " + command;
    return "function() if VELA_DESKTOP then VELA_DESKTOP.launch("
        + WorkspaceLogic.luaString(argv.map(shellQuote).join(" "))
        + ") else hl.exec_cmd(" + WorkspaceLogic.luaString(command) + ") end end";
}
