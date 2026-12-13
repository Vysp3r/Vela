pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

FloatingWindow {
    id: window
    FocusVisibility { scope: wizard }
    required property var theme
    required property var integrations
    required property var appState
    title: "Vela Setup"
    visible: false
    color: theme.window
    implicitWidth: theme.setupWindowWidth
    implicitHeight: theme.setupWindowHeight
    minimumSize: Qt.size(360, 360)

    Connections {
        target: window.integrations.setup
        function onFirstRunRequested() { window.integrations.setup.open(""); }
        function onOpenRequested(key) {
            wizard.begin(key);
            window.appState.launcherOpen = false;
            window.minimized = false;
            window.visible = true;
            Qt.callLater(() => wizard.focusPrimary());
        }
    }
    SetupPage {
        id: wizard
        width: Math.min(parent.width, window.theme.setupWindowWidth) - 2 * window.theme.major
        height: Math.max(0, Math.min(parent.height, window.theme.setupWindowHeight) - 2 * window.theme.major)
        anchors.centerIn: parent
        theme: window.theme
        integrations: window.integrations
        appState: window.appState
        onDismissed: window.visible = false
    }
}
