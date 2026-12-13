import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var state: ({})
    property var request: ({})
    property string actionFeedbackKey: ""
    property string actionErrorText: ""
    property string feedback: ""
    property string preview: ""
    property bool busy: false
    readonly property bool ready: !!state.policy && !!state.revision
    property var pendingPolicy: null
    property bool saveFailed: false
    readonly property var policy: pendingPolicy || state.policy || ({lockSeconds: 300, suspendSeconds: 0})
    function samePolicy(a, b) {
        return !!a && !!b && a.lockSeconds === b.lockSeconds && a.suspendSeconds === b.suspendSeconds;
    }
    function setPolicy(value) {
        if (!ready) return;
        const delays = [0, 60, 300, 600, 900, 1800, 3600];
        if (!delays.includes(value.lockSeconds) || !delays.includes(value.suspendSeconds)
                || (value.suspendSeconds && (!value.lockSeconds || value.suspendSeconds <= value.lockSeconds))) {
            actionErrorText = "Choose a sleep delay later than the lock delay.";
            return;
        }
        if (samePolicy(value, policy)) return;
        pendingPolicy = {lockSeconds: value.lockSeconds, suspendSeconds: value.suspendSeconds};
        saveFailed = false;
        actionErrorText = "";
        feedback = "";
        saveDelay.restart();
    }
    function flushPolicy() {
        if (busy || !ready || !pendingPolicy || saveFailed) return;
        if (samePolicy(pendingPolicy, state.policy) && state.exists) {
            pendingPolicy = null;
            return;
        }
        run({action: "save", activate: true, revision: state.revision, policy: Object.assign({}, pendingPolicy)});
    }
    function retryPolicy() {
        if (busy) return;
        if (pendingPolicy) { saveFailed = false; flushPolicy(); }
        else run({action: "reconcile"});
    }
    // This timer and queued policy belong to the service, so navigating away or
    // unloading the launcher cannot discard an edit or an in-flight response.
    Timer { id: saveDelay; interval: 250; onTriggered: root.flushPolicy() }
    function run(value) {
        if (busy) return;
        request = value;
        busy = true;
        actionErrorText = "";
        feedback = "";
        worker.running = true;
    }
    function completeRequest(code, text) {
        try {
            let value;
            try { value = JSON.parse(text); }
            catch (error) { throw new Error("Session settings response unavailable."); }
            if (!value || typeof value !== "object" || Array.isArray(value)) throw new Error("Session settings response unavailable.");
            if (code !== 0 || value.error) throw new Error(value.error || "Session settings unavailable.");
            if (request.action !== "preview" && (!value.policy || !value.revision)) throw new Error("Session settings response unavailable.");
            if (value.policy) state = Object.assign({}, state, value);
            if (value.preview) preview = value.preview;
            if (value.activation && ["not-applied", "unavailable"].includes(value.activation.state))
                actionErrorText = value.integration || "Saved timings could not be applied.";
            if (request.action === "save") {
                if (samePolicy(pendingPolicy, request.policy)) pendingPolicy = null;
                saveFailed = false;
            }
            feedback = request.action === "save" || request.action === "restore" || request.action === "reconcile" ? (value.integration || "Saved.") : "";
        } catch (error) {
            actionErrorText = error.message || "Session settings response unavailable.";
            if (request.action === "save") saveFailed = true;
        }
        busy = false;
        if (pendingPolicy && !saveFailed) saveDelay.restart();
    }
    Component.onCompleted: run({action: "reconcile"})
    Process {
        id: worker
        command: [Quickshell.shellPath(".local/bin/vela-backend"), "session-settings"]
        stdinEnabled: true
        onStarted: write(JSON.stringify(root.request) + "\n")
        stdout: StdioCollector { id: output }
        onExited: code => root.completeRequest(code, output.text)
        onRunningChanged: if (!running) Qt.callLater(() => {
            // Failed starts need not emit exited. Let a normal exit consume its
            // response first, then expose a start failure instead of staying busy.
            if (root.busy && !worker.running) root.completeRequest(1, '{"error":"Session settings helper could not run."}');
        })
    }
}
