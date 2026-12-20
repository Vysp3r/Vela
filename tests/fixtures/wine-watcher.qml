import QtQuick
import Quickshell
import "services"
import "services/TrayOrder.js" as TrayOrder
import Quickshell.Io
ShellRoot {
    id: root
    IpcHandler {
        target: "fixture"
        function activate(index: int): string {
            const item = root.items[index];
            item.activate();
            return item.id;
        }
    }
    TrayService {
        id: tray
        legacyTrayEnabled: false
        preferences: QtObject {
            property var trayOrder: []
            function setTrayOrder(order) { trayOrder = order; }
        }
    }
    readonly property var items: tray.items
    property bool checked: false
    readonly property string states: tray.registeredItems.map(item => item.id + "=" + item.status).join(",")
    onStatesChanged: console.log("WATCHER_ITEMS", states)
    onRegisteredCountChanged: if (!registeredCount) { checked = false; console.log("WATCHER_EMPTY"); }
    readonly property int registeredCount: tray.registeredItems.length
    onItemsChanged: if (!checked && items.length === 2) {
        checked = true;
        Qt.callLater(() => {
            const first = items[0];
            if (first.title !== items[1].title || first.id === items[1].id) throw Error("Unexpected Wine metadata");
            tray.move(0, 1);
            const application = TrayOrder.stableId(first);
            if (!application || application !== TrayOrder.stableId(items[0])) throw Error("Expected duplicate application IDs");
            tray.hiddenIds = [application];
            if (items.length) throw Error("Filter failed");
            tray.hiddenIds = [];
            if (items[1] !== first || tray.preferences.trayOrder.length) throw Error("Session order failed");
            console.log("WATCHER_READY", items[0].id, items[1].id);
        });
    }
}
