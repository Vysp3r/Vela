import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    readonly property var status: events.vpn
    readonly property bool connected: status.profiles.some(profile => profile.state === "active")
    readonly property bool visible: status.visible
    readonly property bool busy: action.running
    property string actionErrorText: ""
    property string actionFeedbackKey: ""
    readonly property string actionBusyText: "Disconnecting…"
    required property var events
    property string monitorError: events.error
    readonly property string lastError: actionErrorText || monitorError
    function refresh() { events.refresh() }
    function disconnect(uuid) {
        if (!action.running) {
            action.command = ["timeout", "45", "nmcli", "connection", "down", "uuid", uuid];
            root.actionErrorText = ""; action.running = true;
        }
    }
    property Process action: Process { stderr: StdioCollector { id: actionError }
        onExited: (code) => {
            root.actionErrorText = code === 0 ? "" : (actionError.text.trim() || "Action failed (" + code + ")");
            root.refresh();
        } }
}
