.pragma library
function appKey(n) { return String(n.desktopEntry || n.appName || "Unknown app").replace(/\.desktop$/, "").slice(0, 256); }
function previews(p, key) { return p.previews !== false && (!p.apps[key] || p.apps[key].previews !== false); }
function visible(critical, dnd, suppressed) { return critical || (!dnd && !suppressed); }
