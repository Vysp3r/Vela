import QtQuick
import Quickshell
import Quickshell.Io

QtObject {
    id: root
    property var status: ({ mode: "Displays", outputs: [] })
    readonly property bool busy: action.running
    property string actionErrorText: ""
    property string actionFeedbackKey: ""
    property string actionBusyText: "Applying…"
    property string monitorError: ""
    readonly property bool refreshing: snapshot.operation.busy
    readonly property string discoveryError: snapshot.error || monitorError
    readonly property string lastError: actionErrorText || discoveryError
    property bool identifying: false
    property var identifyOutputs: []
    function identify(outputs) {
        identifyOutputs = JSON.parse(JSON.stringify(outputs || status.outputs || []));
        identifying = true;
        identifyTimer.restart();
    }
    property Timer identifyTimer: Timer { interval: 4000; onTriggered: root.identifying = false }
    function refresh() { snapshot.refresh() }
    function settingsAction(name, payload) {
        if (action.running) return;
        actionErrorText = "";
        actionBusyText = name === "apply" ? "Applying…" : name === "confirm" ? "Keeping…" : name === "revert" ? "Reverting…" : "Saving…";
        action.command = [Quickshell.shellPath(".local/bin/vela-backend"), "display-action", name,
            name === "confirm" || name === "revert" ? status.settingsToken || "" : JSON.stringify(payload)];
        action.running = true;
        if (name === "apply") rollbackRefresh.restart();
    }
    function applySettings(outputs) { settingsAction("apply", {outputs: outputs}); }
    function confirmSettings() { settingsAction("confirm", null); }
    function revertSettings() { settingsAction("revert", null); }
    property Timer rollbackRefresh: Timer { interval: 37000; onTriggered: root.refresh() }
    Component.onCompleted: { Backend.acquire("display"); refresh(); rollbackRefresh.start(); }
    property BackendSnapshot snapshot: BackendSnapshot {
        subsystem: "display_reads"
        method: "display.snapshot"
        onUpdated: value => root.status = value
    }
    property Process action: Process {
        stderr: StdioCollector { id: actionError }
        onExited: (code) => {
            if (code !== 0) root.actionErrorText = actionError.text.trim() || "Display action failed";
            root.refresh();
        }
    }
    Component.onDestruction: Backend.release("display")
    property Connections monitor: Connections {
        target: Backend
        function onState(name, data) { if (name === "display") root.snapshot.schedule(); }
        function onAvailable(name) { if (name === "display") { root.monitorError = ""; root.snapshot.schedule(); } }
        function onUnavailable(name) { if (name === "display") root.monitorError = "Display events unavailable; reconnecting…"; }
    }
}
