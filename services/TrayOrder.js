.pragma library
function stableId(item) {
    const id = String(item.id || "").replace(/^vela-xembed\/:[^/]+\//, "").trim();
    // Native Wine SNI IDs can contain HWND and icon number. The bridge
    // falls back to a generated XID when WM_CLASS is unavailable.
    if (/^wine-0x[0-9a-f]+-\d+$/i.test(id) || id.startsWith("vela-xembed/") || /^xembsni-[0-9a-f]{8}$/.test(id)) return "";
    // D-Bus unique names and PID-suffixed identities are session-local.
    return !id || /^:/.test(id) || /(?:-|_)\d{3,}$/.test(id) ? "" : id;
}
function ordered(items, order) {
    return items.map((item,index)=>({item:item,index:index,key:stableId(item)})).sort((a,b)=>{
        const ai=order.indexOf(a.key),bi=order.indexOf(b.key);
        if(ai>=0 || bi>=0) return (ai<0 ? order.length:ai)-(bi<0 ? order.length:bi) || a.index-b.index;
        return a.key.localeCompare(b.key) || a.index-b.index;
    }).map(r=>r.item);
}
function move(order, visible, from, to) {
    if(from===to || from<0 || to<0 || from>=visible.length || to>=visible.length) return order;
    const ids=visible.map(stableId);
    // Ambiguous IDs cannot safely be restored after restart.
    if(!ids[from] || !ids[to] || ids.filter(id=>id===ids[from]).length!==1 || ids.filter(id=>id===ids[to]).length!==1) return order;
    const next=order.slice();
    for(const id of ids) if(id && !next.includes(id)) next.push(id);
    const key=ids[from];next.splice(next.indexOf(key),1);
    next.splice(next.indexOf(ids[to])+(to>from ? 1:0),0,key);
    // Drop inactive history before evicting any currently visible icons.
    let excess = next.length - 256;
    if (excess <= 0) return next;
    const active = new Set(ids);
    return next.filter(id => {
        if (excess <= 0 || active.has(id)) return true;
        excess--;
        return false;
    }).slice(-256);
}
