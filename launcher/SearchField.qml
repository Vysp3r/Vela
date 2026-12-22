import QtQuick

SettingsTextField {
    id: root
    required property var appState
    property int itemCount: 0
    readonly property bool inputActiveFocus: activeFocus
    signal resultMenuRequested()
    signal focusPinsRequested()
    signal pinRequested()
    signal moveRequested(int offset)
    signal activate()
    signal dismissRequested()
    signal focusControlsRequested()
    height: theme.searchHeight
    objectName: "launcherSearch"
    function focusInput() { forceActiveFocus() }
    placeholderText: "Search apps, categories and settings…"
    Accessible.name: "Search apps, app categories, settings and shell actions"
    Keys.onMenuPressed: root.resultMenuRequested()
    Keys.onPressed: event => {
        if ((event.modifiers & Qt.ControlModifier) && event.key === Qt.Key_P) { root.pinRequested(); event.accepted = true; }
        if ((event.modifiers & Qt.ControlModifier) && (event.key === Qt.Key_Left || event.key === Qt.Key_Right)) { root.moveRequested(event.key === Qt.Key_Left ? -1 : 1); event.accepted = true; }
    }
    text: root.appState.searchText
    onTextEdited: root.appState.searchText = text
    Keys.onEscapePressed: event => { root.dismissRequested(); event.accepted = true }
    Keys.onBackPressed: event => { root.dismissRequested(); event.accepted = true }
    Keys.onDownPressed: event => {
        if (!root.appState.searchText.trim() && root.itemCount) {
            root.focusPinsRequested(); event.accepted = true; return;
        }
        const step = 1;
        if (!root.itemCount || root.appState.selectedIndex + step >= root.itemCount)
            root.focusControlsRequested();
        else root.appState.selectedIndex += step;
        event.accepted = true;
    }
    Keys.onUpPressed: event => {
        const step = root.appState.searchText ? 1 : 3;
        root.appState.selectedIndex = Math.max(0, root.appState.selectedIndex - step);
        event.accepted = true;
    }
    Keys.onRightPressed: event => {
        if (event.modifiers & Qt.ControlModifier) { root.moveRequested(1); event.accepted = true; return; }
        if (!root.appState.searchText && cursorPosition === text.length) {
            root.appState.selectedIndex = Math.min(Math.max(0, root.itemCount - 1), root.appState.selectedIndex + 1);
            event.accepted = true;
        }
    }
    Keys.onLeftPressed: event => {
        if (event.modifiers & Qt.ControlModifier) { root.moveRequested(-1); event.accepted = true; return; }
        if (!root.appState.searchText && cursorPosition === 0) {
            root.appState.selectedIndex = Math.max(0, root.appState.selectedIndex - 1);
            event.accepted = true;
        }
    }
    onAccepted: root.activate()
}
