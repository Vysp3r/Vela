import QtQuick
import Qt.labs.platform as Platform
Platform.SystemTrayIcon {
    visible: true
    icon.source: Qt.resolvedUrl("launcher/vela-logo.svg")
    tooltip: "Vela fixture"
    property Timer update: Timer { interval: 500; running: true; onTriggered: disabled.text = "Updated" }
    property Platform.MenuItemGroup options: Platform.MenuItemGroup { exclusive: true }
    menu: Platform.Menu {
        id: menu
        property Component extraItem: Component { Platform.MenuItem {} }
        Component.onCompleted: {
            for (let i = 0; i < 40; ++i)
                menu.addItem(extraItem.createObject(menu, {text: "Extra " + i}));
        }
        Platform.MenuItem { id: disabled; text: "Disabled"; enabled: false }
        Platform.MenuSeparator {}
        Platform.MenuItem { text: "Check"; checkable: true; checked: true }
        Platform.Menu {
            title: "Nested"
            Platform.MenuItem { text: "Action"; icon.source: Qt.resolvedUrl("launcher/vela-logo.svg"); onTriggered: Qt.exit(42) }
        }
        Platform.MenuItem { text: "Choice"; group: options; checkable: true; checked: true }
    }
}
