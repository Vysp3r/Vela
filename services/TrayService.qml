import QtQuick
import Quickshell
import "TrayOrder.js" as TrayOrder
import Quickshell.Services.SystemTray

QtObject {
    id: root
    property var preferences: null
    // XEmbed is independent of the launcher's visual lifetime. The bridge
    // yields to an existing X11 tray owner and is reaped with the shell.
    property bool legacyTrayEnabled: !!Quickshell.env("DISPLAY")
    property ProcessSupervisor legacyBridge: ProcessSupervisor {
        enabled: root.legacyTrayEnabled
        command: [Quickshell.shellPath(".local/bin/vela-tray-bridge")]
        initialDelay: 5000
        maximumDelay: 60000
    }
    property string menuError: ""
    property string menuErrorId: ""
    function openNativeMenu(item, x, y) {
        if (nativeMenu.busy || !item || !items.includes(item)) return;
        if (registeredItems.filter(other => other.id === item.id && other.title === item.title).length !== 1) {
            menuErrorId = item.id;
            menuError = "Multiple identical tray items. Open the application instead.";
            return;
        }
        menuError = "";
        menuErrorId = item.id;
        // Use the pixel containing the pointer. Rounding up can place the
        // popup one pixel beyond it and prevent XWayland pointer entry.
        nativeMenu.start({id: item.id, title: item.title || "", x: Math.floor(x), y: Math.floor(y)});
    }
    property BackendOperation nativeMenu: BackendOperation {
        subsystem: "tray_actions"
        method: "tray.context_menu"
        onFinished: (ok, error) => { root.menuError = ok ? "" : error; }
    }
    property var sessionOrder: []
    property var identities: []
    property int nextIdentity: 0
    onRegisteredItemsChanged: {
        const next=identities.filter(row=>registeredItems.includes(row.item));
        for(const item of registeredItems) if(!next.some(row=>row.item===item)) next.push({item:item,key:"volatile#"+(++nextIdentity)});
        identities=next.slice(-256);
    }
    function keyFor(item) {
        const stable=TrayOrder.stableId(item);
        if(stable && registeredItems.filter(other=>TrayOrder.stableId(other)===stable).length===1) return stable;
        const row=identities.find(row=>row.item===item);return row ? row.key : "";
    }
    readonly property var keyedItems: filteredItems.map(item=>({id:keyFor(item),item:item}))
    readonly property var effectiveOrder: sessionOrder.length ? sessionOrder : preferences ? preferences.trayOrder : []
    readonly property var items: TrayOrder.ordered(keyedItems,effectiveOrder).map(row=>row.item)
    function move(from, to) {
        const next=TrayOrder.move(effectiveOrder, items.map(item=>({id:keyFor(item)})), from, to);
        sessionOrder=next;
        if(preferences) preferences.setTrayOrder(next.filter(key=>!key.startsWith("volatile#")));
    }
    // Add IDs only after a dedicated module reliably owns that application's status.
    property var hiddenIds: []
    property bool vpnVisible: false
    property bool hideVpnWhenOwned: false
    readonly property var registeredItems: SystemTray.items.values
    readonly property var filteredItems: registeredItems.filter(item => {
        const id = (item.id || "").toLowerCase();
        if (id.startsWith("vela-xembed/") && item.status === Status.Passive) return false;
        const title = (item.title || "").toLowerCase();
        if (hideVpnWhenOwned && vpnVisible && (id.includes("vpn") || title.includes("vpn"))) return false;
        return !hiddenIds.some(hidden => id.includes(hidden.toLowerCase()));
    })
}
