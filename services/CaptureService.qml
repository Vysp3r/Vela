import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    signal captureStarting()
    signal captureCompleted()
    property var capabilities: ({})
    property bool checked: false
    property string mode: "region"
    property int delaySeconds: 0
    property var preferences: null
    readonly property bool copyToClipboard: preferences ? preferences.screenshotCopyToClipboard : false
    readonly property bool preferencesReady: !preferences || preferences.ready
    function setCopyToClipboard(enabled) {
        if (preferences && preferences.ready) preferences.setScreenshotCopyToClipboard(enabled);
    }
    property bool optionsExpanded: false
    function setOptionsExpanded(expanded) {
        optionsExpanded = expanded;
    }
    readonly property string screenshotDirectory: preferences ? preferences.screenshotDirectory : ""
    function setScreenshotDirectory(path) {
        if (!preferences || !preferences.ready || busy) return;
        if (path && ((path[0] !== "/" && !path.startsWith("davs://") && !path.startsWith("dav://")) || path.indexOf("\u0000") >= 0)) {
            error = "Enter a full folder path or mounted WebDAV address, or leave empty for the default.";
            return;
        }
        preferences.setScreenshotDirectory(path);
        error = "";
    }
    property string error: ""
    property string resultText: ""
    property string savedPath: ""
    readonly property string savedFolder: savedPath.startsWith("/") ? savedPath.slice(0, savedPath.lastIndexOf("/")) || "/" : ""
    property var request: ({})
    property int remainingSeconds: 0
    property double captureDeadline: 0
    readonly property bool screenshotPending: delay.running
    readonly property bool busy: delay.running || captureSettle.running || worker.running
    readonly property bool checking: worker.running && request.action === "capabilities"
    readonly property bool captureUiHidden: captureSettle.running
        || (worker.running && request.action === "capture")
    readonly property string unavailableReason: missingTools(mode)
    readonly property bool available: preferencesReady && checked && !unavailableReason
    function missingTools(captureMode) {
        if (!checked) return "";
        const tools = ["grim"];
        if (captureMode !== "desktop" && captureMode !== "active-window") tools.push("slurp", "hyprpicker", "setpriv");
        if (captureMode === "window" || captureMode === "active-window") tools.push("hyprctl");
        const missing = tools.filter(tool => !capabilities[tool]);
        return missing.length ? "Required for this capture mode: " + missing.join(", ") + "." : "";
    }

    function refresh() {
        if (busy) return;
        request = { action: "capabilities" };
        worker.running = true;
    }
    function capture() {
        captureMode(mode, delaySeconds);
    }
    function captureDirect(mode) {
        if (["desktop", "active-window"].indexOf(mode) < 0) return;
        captureMode(mode, 0);
    }
    function captureMode(mode, seconds) {
        if (busy || !preferencesReady || !checked || missingTools(mode)) return;
        if (["region", "output", "desktop", "window", "active-window"].indexOf(mode) < 0) return;
        error = "";
        resultText = "";
        savedPath = "";
        request = { action: "capture", mode: mode, copy: copyToClipboard };
        const wait = Math.max(0, Math.min(10, seconds));
        delay.interval = Math.max(0, wait * 1000 - captureSettle.interval);
        captureDeadline = Date.now() + wait * 1000;
        remainingSeconds = Math.ceil(wait);
        // The root closes the launcher synchronously before our bounded delay starts.
        captureStarting();
        if (delay.interval > 0) delay.start();
        else captureSettle.start();
    }
    function cancelScreenshot() {
        if (!delay.running && !captureSettle.running) return;
        delay.stop();
        captureSettle.stop();
        resultText = "Screenshot cancelled";
    }
    Component.onCompleted: refresh()
    Timer { id: delay; onTriggered: captureSettle.start() }
    Timer {
        interval: 1000
        repeat: true
        running: root.screenshotPending
        onTriggered: root.remainingSeconds = Math.max(1, Math.round((root.captureDeadline - Date.now()) / 1000))
    }
    // Let the cancellation surface disappear before grim or slurp starts.
    Timer { id: captureSettle; interval: 350; onTriggered: worker.running = true }
    Process {
        id: worker
        command: [Quickshell.shellPath(".local/bin/vela-backend"), "capture"]
        stdinEnabled: true
        onStarted: { write(JSON.stringify(root.request) + "\n"); stdinEnabled = false; }
        onRunningChanged: { if (!running) stdinEnabled = true; }
        stdout: StdioCollector { id: output }
        onExited: code => {
            let cancelled = false;
            try {
                const value = JSON.parse(output.text);
                if (value.capabilities) { root.capabilities = value.capabilities; root.checked = true; }
                if (value.error || code !== 0) root.error = value.error || "Screenshot helper failed.";
                else if (value.cancelled) { root.resultText = "Selection cancelled"; cancelled = true; }
                else if (value.path) {
                    root.savedPath = value.path;
                    root.resultText = value.warning || (value.copied ? "Saved and copied" : "Screenshot saved");
                }
            } catch (error) { root.error = "Screenshot helper response unavailable."; }
            if (root.request.action === "capture" && !cancelled) root.captureCompleted();
        }
    }
}
