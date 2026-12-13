.pragma library
.import "WorkspaceLogic.js" as WorkspaceLogic

function appId(window) {
    return String(window.wayland ? window.wayland.appId : (window.lastIpcObject || {}).class || "");
}
function moveRequest(address, workspace, usingLua) {
    if (!/^(?:0x)?[0-9a-f]+$/i.test(address) || !workspace || !workspace.name) return "";
    const selector = workspace.id > 0 ? String(workspace.id) : (workspace.name === "special" || workspace.name.startsWith("special:")) ? workspace.name : "name:" + workspace.name;
    const target = "address:" + ("0x" + address.replace(/^0x/i, ""));
    if (usingLua) return "hl.dsp.window.move({window = " + WorkspaceLogic.luaString(target) + ", workspace = " + WorkspaceLogic.luaString(selector) + ", follow = false})";
    // Legacy dispatch arguments have no quoting syntax for separator/control characters.
    if (/[,\x00-\x1f\x7f]/.test(selector)) return "";
    return "movetoworkspacesilent " + selector + "," + target;
}
