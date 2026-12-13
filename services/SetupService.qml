import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var rows: []
    property var preview: null
    property var recovery: []
    property string error: ""
    property string message: ""
    property string action: ""
    property bool reviewed: false
    readonly property bool busy: worker.running
    signal openRequested(string key)
    signal firstRunRequested()
    function open(key) { openRequested(key || ""); }
    signal finishedAction(string action)
    function run(request) {
        if (busy) return;
        error = ""; message = ""; action = request.action;
        if (["preview", "preview-recovery", "status"].includes(action)) preview = null;
        worker.request = JSON.stringify(request);
        worker.running = true;
    }
    function refresh() { run({action: "status"}); }
    Component.onCompleted: run({action: "first-run"})
    Process {
        id: worker
        property string request: ""
        command: root.action === "first-run"
            ? [Quickshell.shellPath(".local/bin/vela-backend"), "setup-welcome"]
            : [Quickshell.shellPath(".local/bin/vela-backend"), "setup", Quickshell.shellPath(".")]
        stdinEnabled: true
        onStarted: {
            if (root.action !== "first-run") write(request + "\n");
            stdinEnabled = false;
        }
        stdout: StdioCollector { id: output }
        onExited: code => {
            stdinEnabled = true;
            try {
                if (code !== 0) throw Error("worker failed");
                const value = JSON.parse(output.text);
                root.error = value.error || "";
                root.message = value.message || "";
                if (value.rows) root.rows = value.rows;
                if (value.recovery) root.recovery = value.recovery;
                if (value.reviewed !== undefined) root.reviewed = value.reviewed;
                if (["preview", "preview-recovery"].includes(root.action) && !root.error) root.preview = value;
                if (root.action === "apply" || root.action === "recover") root.preview = null;
                // Process.running is still true inside onExited. Notify consumers
                // after it settles so the next setup request can load its steps.
                const completedAction = root.action;
                Qt.callLater(() => {
                    if (completedAction === "first-run" && value.show) root.firstRunRequested();
                    root.finishedAction(completedAction);
                });
            } catch (e) {
                root.error = root.action === "first-run"
                    ? "Welcome check unavailable. Rebuild or repair Vela’s backend."
                    : "Setup unavailable. Check storage permissions and repair Vela’s backend, then retry.";
            }
        }
    }
}
