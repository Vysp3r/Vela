pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

SettingsTextField {
    id: root
    required property var appState
    property int itemCount: 0
    property var categories: []
    property bool canComplete: false
    readonly property bool hasFilters: categories.length > 0
    readonly property bool inputActiveFocus: activeFocus
    signal resultMenuRequested()
    signal removeRequested(int index)
    signal focusPinsRequested()
    signal pinRequested()
    signal moveRequested(int offset)
    signal activate()
    signal dismissRequested()
    signal focusControlsRequested()
    height: theme.searchHeight
    objectName: "launcherSearch"
    function focusInput() { forceActiveFocus() }
    placeholderText: hasFilters ? "Search apps or add #category…" : "Search apps, categories and settings…"
    Accessible.name: "Search apps, app categories, settings and shell actions"
    Accessible.description: categories.map(item => item.name).join(", ")
    leftPadding: hasFilters ? chips.width + 2 * theme.tight : theme.normal
    Flickable {
        id: chips
        visible: root.hasFilters
        x: root.theme.tight
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(contentWidth, root.width * 0.6)
        height: root.height - 2 * root.theme.tight
        clip: true
        contentWidth: chipRow.width
        contentHeight: height
        boundsBehavior: Flickable.StopAtBounds
        function showLast() { contentX = Math.max(0, contentWidth - width); }
        onContentWidthChanged: showLast()
        onWidthChanged: showLast()
        FocusVisibility { scope: chips }
        Row {
            id: chipRow
            spacing: root.theme.tight
            Repeater {
                model: root.categories
                AbstractButton {
                    id: chip
                    required property var modelData
                    required property int index
                    objectName: "removeCategory-" + modelData.id
                    Accessible.name: "Remove " + modelData.name + " filter"
                    height: chips.height
                    width: Math.min(root.width * 0.5, Math.ceil(nameLabel.implicitWidth + closeLabel.width
                        + root.theme.iconSize + 2 * root.theme.tight + leftPadding + rightPadding))
                    padding: root.theme.tight
                    hoverEnabled: true
                    onClicked: root.removeRequested(index)
                    background: Rectangle {
                        radius: root.theme.controlRadius
                        color: root.theme.selectionBackground(chip.down, chip.hovered)
                        border.width: chip.activeFocus ? root.theme.focusWidth : 0
                        border.color: root.theme.actionFocus
                    }
                    contentItem: Item {
                        AppIcon {
                            id: chipIcon
                            anchors.verticalCenter: parent.verticalCenter
                            width: root.theme.iconSize; height: width
                            iconSource: chip.modelData.iconSource
                            lightTheme: root.theme.lightTheme
                        }
                        Text {
                            id: nameLabel
                            anchors { left: chipIcon.right; right: closeLabel.left; margins: root.theme.tight; verticalCenter: parent.verticalCenter }
                            text: chip.modelData.name
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: root.theme.text
                            font.family: root.theme.fontFamily
                            font.pixelSize: root.theme.smallText
                        }
                        Text {
                            id: closeLabel
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: "×"
                            color: root.theme.text
                            font.family: root.theme.fontFamily
                            font.pixelSize: root.theme.headingText
                        }
                    }
                    ShellToolTip {
                        theme: root.theme
                        text: chip.Accessible.name
                        visible: chip.hovered || chip.activeFocus
                    }
                }
            }
        }
    }
    Keys.onMenuPressed: root.resultMenuRequested()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_Tab && !event.modifiers && root.canComplete) {
            root.activate(); event.accepted = true; return;
        }
        if (event.key === Qt.Key_Backspace && !root.text && root.hasFilters) {
            root.removeRequested(root.categories.length - 1); event.accepted = true; return;
        }
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) { root.pinRequested(); event.accepted = true; }
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) { root.moveRequested(event.key === Qt.Key_Left ? -1 : 1); event.accepted = true; }
    }
    text: root.appState.searchText
    onTextEdited: root.appState.searchText = text
    Keys.onEscapePressed: event => { root.dismissRequested(); event.accepted = true }
    Keys.onBackPressed: event => { root.dismissRequested(); event.accepted = true }
    Keys.onDownPressed: event => {
        if (!root.hasFilters && !root.appState.searchText.trim() && root.itemCount) {
            root.focusPinsRequested(); event.accepted = true; return;
        }
        const step = 1;
        if (!root.itemCount || root.appState.selectedIndex + step >= root.itemCount)
            root.focusControlsRequested();
        else root.appState.selectedIndex += step;
        event.accepted = true;
    }
    Keys.onUpPressed: event => {
        const step = root.hasFilters || root.appState.searchText ? 1 : 3;
        root.appState.selectedIndex = Math.max(0, root.appState.selectedIndex - step);
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        if (event.modifiers & Qt.ControlModifier) { root.moveRequested(1); event.accepted = true; return; }
        if (!root.hasFilters && !root.appState.searchText && cursorPosition === text.length) {
            root.appState.selectedIndex = Math.min(Math.max(0, root.itemCount - 1), root.appState.selectedIndex + 1);
            event.accepted = true;
        }
    }
    Keys.onLeftPressed: event => {
        if (event.modifiers & Qt.ControlModifier) { root.moveRequested(-1); event.accepted = true; return; }
        if (!root.hasFilters && !root.appState.searchText && cursorPosition === 0) {
            root.appState.selectedIndex = Math.max(0, root.appState.selectedIndex - 1);
            event.accepted = true;
        }
    }
    onAccepted: root.activate()
}
