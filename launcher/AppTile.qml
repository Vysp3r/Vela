import QtQuick

Rectangle {
    id: root
    objectName: "pin-" + entry.id
    required property var theme
    required property var entry
    required property var preferences
    signal moveRequested(int offset)
    signal navigateRequested(int horizontal, int vertical)
    property bool selected: false
    signal activated()
    signal modifyRequested(var argv)
    radius: theme.cardRadius
    color: selected ? theme.selectionBackground(mouse.pressed, false)
        : mouse.pressed ? Qt.tint(theme.card, theme.pressedOverlay) : theme.card
    border.color: dropTarget.containsDrag ? theme.accent : selected ? theme.actionFocus : theme.border
    border.width: selected || dropTarget.containsDrag ? theme.focusWidth : 1
    Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
    activeFocusOnTab: true
    property bool dragging: false
    Accessible.onPressAction: { if (!entry.unavailable) activated(); }
    Accessible.role: Accessible.Button
    Accessible.name: preferences.appName(entry) + ", pinned. Menu for app actions"
    Keys.onEnterPressed: { if (!entry.unavailable) activated(); }
    Keys.onReturnPressed: { if (!entry.unavailable) activated(); }
    Keys.onDownPressed: navigateRequested(0, 1)
    Keys.onUpPressed: navigateRequested(0, -1)
    Keys.onLeftPressed: event => { if (event.modifiers & Qt.ControlModifier) moveRequested(-1); else navigateRequested(-1, 0); }
    Keys.onRightPressed: event => { if (event.modifiers & Qt.ControlModifier) moveRequested(1); else navigateRequested(1, 0); }
    Keys.onSpacePressed: { if (!entry.unavailable) activated(); }
    Keys.onMenuPressed: menu.popup()
    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) { preferences.toggle(entry.id); event.accepted = true; }
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) { moveRequested(event.key === Qt.Key_Left ? -1 : 1); event.accepted = true; }
    }
    DropArea { id: dropTarget; anchors.fill: parent; keys: ["vela-pinned-app"]; onDropped: drop => { root.preferences.move(drop.source.appId, root.entry.id); drop.acceptProposedAction(); } }
    Item {
        id: dragProxy
        property string appId: root.entry.id
        width: 1; height: 1
        Drag.active: mouse.drag.active
        Drag.source: dragProxy
        Drag.keys: ["vela-pinned-app"]
        Drag.hotSpot.x: 0; Drag.hotSpot.y: 0
    }
    AppMenu {
        objectName: "pinnedAppMenu"
        entry: root.entry
        onModifyRequested: argv => root.modifyRequested(argv)
        id: menu
        theme: root.theme
        ShellMenuItem { theme: root.theme; text: "Unpin"; onTriggered: root.preferences.toggle(root.entry.id) }
        ShellMenuItem { theme: root.theme; text: "Move earlier · Ctrl+Left"; onTriggered: root.moveRequested(-1) }
        ShellMenuItem { theme: root.theme; text: "Move later · Ctrl+Right"; onTriggered: root.moveRequested(1) }
    }
    Column {
        id: contents
        anchors.centerIn: parent
        spacing: root.theme.normal
        AppIcon {
            lightTheme: root.theme.lightTheme
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(1, Math.min(root.theme.appIconSize, root.width - 2 * root.theme.tight,
                root.height - appLabel.implicitHeight - contents.spacing - 2 * root.theme.tight))
            height: width
            iconSource: root.preferences.appIcon(root.entry)
            opacity: root.entry.unavailable ? root.theme.disabledOpacity : 1
        }
        Text {
            id: appLabel
            font.family: root.theme.fontFamily
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(0, root.width - 2 * root.theme.tight)
            text: root.preferences.appName(root.entry)
            textFormat: Text.PlainText
            color: root.theme.text
            font.pixelSize: root.theme.bodyText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
        }
    }
    ShellToolTip {
        theme: root.theme
        text: appLabel.text
        visible: appLabel.truncated && !root.dragging && !menu.visible && (mouse.containsMouse || root.activeFocus)
    }
    MouseArea {
        id: mouse; anchors.fill: parent; hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        drag.target: dragProxy
        onPressed: event => { root.dragging = false; root.forceActiveFocus(); dragProxy.x = event.x; dragProxy.y = event.y; }
        onEntered: root.forceActiveFocus(Qt.MouseFocusReason)
        onPositionChanged: {
            if (drag.active) root.dragging = true;
            else if (!pressed) root.forceActiveFocus(Qt.MouseFocusReason);
        }
        onReleased: { if (drag.active) dragProxy.Drag.drop(); }
        onClicked: event => { if (event.button === Qt.RightButton) menu.popup(); else if (!root.dragging && !root.entry.unavailable) root.activated(); }
    }
}
