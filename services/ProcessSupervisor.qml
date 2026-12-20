import QtQuick
import Quickshell.Io

// Owns a single direct child. Retry timers run only after failure; the startup
// deadline covers 0.3.1's missing public FailedToStart signal.
QtObject {
    id: root
    property list<string> command: []
    property bool enabled: true
    property bool stdinEnabled: false
    readonly property bool running: !!(child && child.running)
    readonly property var processId: child.processId
    property string error: ""
    // Bounded metadata only: never retain/log arbitrary child payloads or credentials.
    property var diagnostics: []
    readonly property string status: !enabled ? "disabled" : error ? "reconnecting" : running ? "running" : "starting"
    function recordDiagnostic(data) {
        diagnosticLine(data);
        const level = /(?:^|\s)(?:ERROR|FATAL|error:|fatal:)(?:\s|$)/.test(data) ? "error"
                    : /(?:^|\s)(?:WARN|WARNING|warning:)(?:\s|$)/.test(data) ? "warning" : "info";
        const rows = diagnostics.slice();
        const last = rows.length ? rows[rows.length - 1] : null;
        if (last && last.level === level) rows[rows.length - 1] = { level: level, count: Math.min(1000000, last.count + 1) };
        else rows.push({ level: level, count: 1 });
        diagnostics = rows.slice(-16);
    }
    function retryNow() {
        if (!enabled || destroying || child.running) return;
        retry.stop();
        nextDelay = initialDelay;
        start();
    }
    property int initialDelay: 1000
    property int maximumDelay: 30000
    property int stableTime: 60000
    property int startupTimeout: 3000
    property int nextDelay: initialDelay
    property double startedAt: 0
    property bool active: false
    property bool destroying: false
    signal line(string data)
    signal diagnosticLine(string data)
    signal recovered()
    signal unavailable()
    function write(data) { if (child.running) child.write(data); }
    function start() {
        if (!enabled || destroying || child.running || active) return;
        active = true;
        startedAt = 0;
        startup.start();
        child.running = true;
    }
    function failed() {
        if (!active) return;
        active = false;
        startup.stop();
        if (!enabled || destroying) return;
        error = "Observer disconnected; reconnecting…";
        unavailable();
        if (startedAt && Date.now() - startedAt >= stableTime) nextDelay = initialDelay;
        retry.interval = nextDelay;
        nextDelay = Math.min(maximumDelay, nextDelay * 2);
        retry.start();
    }
    onEnabledChanged: {
        if (enabled) Qt.callLater(start);
        else { retry.stop(); startup.stop(); active = false; nextDelay = initialDelay; error = ""; child.running = false; }
    }
    Component.onCompleted: start()
    Component.onDestruction: { destroying = true; retry.stop(); startup.stop(); child.running = false; }
    property Timer retry: Timer { onTriggered: root.start() }
    property Timer startup: Timer {
        interval: root.startupTimeout
        onTriggered: { root.child.running = false; root.failed(); }
    }
    property Process child: Process {
        // setpriv execs in place: no resident wrapper, including on shell crash.
        command: ["setpriv", "--pdeathsig", "TERM", "--"].concat(root.command)
        environment: {"LC_ALL": "C"}
        stdinEnabled: root.stdinEnabled
        onStarted: { root.startedAt = Date.now(); root.startup.stop(); root.error = ""; root.recovered(); }
        onExited: { root.failed(); if (root.enabled && !root.retry.running) Qt.callLater(root.start); }
        onRunningChanged: if (!running) Qt.callLater(root.failed)
        stdout: SplitParser { onRead: data => root.line(data) }
        // stderr is a logging channel, not a lifecycle failure signal. Informational
        // tray startup must not overwrite the reconnect/error state.
        stderr: SplitParser { onRead: data => root.recordDiagnostic(data) }
    }
}
