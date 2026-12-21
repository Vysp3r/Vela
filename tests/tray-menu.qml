import QtQuick
import QtTest
import Quickshell
import Quickshell.Io
import Quickshell.Services.SystemTray
import "launcher"
import "."

ShellRoot {
    id: root
    readonly property var items: SystemTray.items.values
    Theme { id: style }
    Process {
        id: app
        // The exporter exits with 42 only when it receives the nested click.
        command: ["/usr/lib/qt6/bin/qml", Quickshell.shellPath("tray-app.qml")]
        onExited: code => {
            if (code === 42) console.log("TRAY_MENU_PASS");
            Qt.quit();
        }
    }
    FloatingWindow {
        id: window
        visible: true
        QtObject {
            id: mock
            property string activePopover: ""
            property string summary: ""
            property var connected: []
            property var status: ({devices: [], available: false})
        }
        StatusRow {
            id: row
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: style.controlHeight * 5
            theme: style
            appState: mock
            networkService: mock
            bluetoothService: mock
            audioService: mock
            displayService: mock
            systemActions: mock
            vpnService: ({connected: false})
            trayService: root
            onNativeMenuRequested: { throw Error("DBusMenu was routed outside the launcher"); }
        }
        TestCase { id: keys; when: false }
        Timer {
            interval: 1
            running: true
            onTriggered: {
                app.running = true;
                for (let i = 0; !root.items.length && i < 100; ++i) keys.wait(30);
                const tray = keys.findChild(row, "trayItem0");
                if (!tray) throw Error("No Qt tray item");
                const popup = keys.findChild(tray, "trayMenu");
                if (!popup || !popup.handle) throw Error("No Qt menu");
                for (const scale of [1, 1.35]) {
                    style.textScale = scale;
                    style.largeTargets = scale > 1;
                    keys.wait(30);
                    if (scale === 1) keys.mouseClick(tray, tray.width / 2, tray.height / 2, Qt.RightButton);
                    else keys.keyClick(Qt.Key_Menu);
                    if (!popup.visible) throw Error("Tray menu did not open");
                    const pages = popup.contentItem;
                    const list = pages.currentItem;
                    for (let i = 0; list.count !== 45 && i < 100; ++i) keys.wait(20);
                    keys.wait(50);
                    if (list.count !== 45 || list.selectable(0) || list.selectable(1)) throw Error("Disabled or separator");
                    if (pages.width < style.controlHeight || pages.height < 3 * style.controlHeight) throw Error("Collapsed popup");
                    if (list.model[4].buttonType !== QsMenuButtonType.RadioButton || !list.itemAtIndex(4).Accessible.checked) throw Error("Radio state");
                    const point = pages.mapToItem(window.contentItem, 0, 0);
                    if (point.x < 0 || point.y < 0 || point.x + pages.width > window.width
                        || point.y + pages.height > window.height) throw Error("Popup outside window");
                    if (popup.height > window.height / 2 || pages.height > 10 * style.controlHeight)
                        throw Error("Oversized tray menu " + popup.height + " in window " + window.height);
                    keys.keyClick(Qt.Key_End);
                    keys.wait(50);
                    if (list.currentIndex !== list.count - 1 || !list.atYEnd) throw Error("Last command unreachable");
                    keys.keyClick(Qt.Key_Home);
                    if (list.currentIndex !== 2 || list.model[2].checkState !== Qt.Checked) throw Error("Check state");
                    if (!list.currentItem.Accessible.focused || !list.currentItem.Accessible.checked) throw Error("Accessible focus");
                    keys.keyClick(Qt.Key_Down);
                    keys.keyClick(Qt.Key_Right);
                    keys.wait(100);
                    if (pages.depth !== 2 || pages.currentItem.count !== 2) throw Error("Nested menu");
                    if (pages.height > 3 * style.controlHeight) throw Error("Short submenu did not shrink");
                    if (scale === 1) {
                        keys.keyClick(Qt.Key_Left);
                        if (pages.depth !== 1) throw Error("Back");
                        for (let i = 0; list.model[0].text !== "Updated" && i < 50; ++i) keys.wait(20);
                        if (list.model[0].text !== "Updated") throw Error("Dynamic label");
                        keys.keyClick(Qt.Key_Escape);
                        keys.wait(100);
                        if (popup.visible) throw Error("Dismissal");
                    } else {
                        const action = pages.currentItem.itemAtIndex(1);
                        if (!action || !action.enabled || !action.modelData.icon) throw Error("Missing action or icon");
                        keys.mouseClick(action, action.width / 2, action.height / 2, Qt.LeftButton);
                    }
                }
            }
        }
    }
}
