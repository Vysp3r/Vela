.pragma library
function forMonitor(items, name) {
    return items.filter(w => w.monitor && w.monitor.name === name
        && w.name !== "special" && !w.name.startsWith("special:"))
        .slice().sort((a, b) => (a.id > 0 ? 0 : 1) - (b.id > 0 ? 0 : 1)
            || (a.id > 0 && b.id > 0 ? a.id - b.id : a.name < b.name ? -1 : a.name > b.name ? 1 : 0));
}
function adjacent(items, current, direction) {
    if (items.length < 2 || !direction) return null;
    const index = items.findIndex(w => w.name === current);
    return index < 0 ? null : items[(index + (direction > 0 ? 1 : -1) + items.length) % items.length];
}
// Quickshell sends dispatch expressions directly to Lua-enabled Hyprland.
function luaString(value) {
    return '"' + String(value).replace(/[\\"\x00-\x1f\x7f]/g, ch => {
        if (ch === '"' || ch === '\\') return '\\' + ch;
        return '\\' + String(ch.charCodeAt(0)).padStart(3, '0');
    }) + '"';
}
function activationRequest(workspace, usingLua) {
    const special = workspace.name === "special" || workspace.name.startsWith("special:");
    if (special) {
        const name = workspace.name === "special" ? "" : workspace.name.slice(8);
        return usingLua ? "hl.dsp.workspace.toggle_special(" + luaString(name) + ")"
            : "togglespecialworkspace " + name;
    }
    const selector = workspace.id > 0 ? String(workspace.id) : "name:" + workspace.name;
    return usingLua ? "hl.dsp.focus({workspace = " + luaString(selector) + "})"
        : "workspace " + selector;
}
