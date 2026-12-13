import QtQuick
import Quickshell.Io

QtObject {
    id: root
    property alias command: worker.command
    property string input: ""
    property string lastValue: ""
    property bool queued: false
    property string error: ""
    signal updated(var value)
    signal finished()
    function invalidate() { lastValue = ""; }
    // A fixed window coalesces bursts without starving a continuous event stream.
    function schedule() { if (!debounce.running) debounce.start(); }
    property Timer debounce: Timer { interval: 200; onTriggered: root.refresh() }
    function refresh() {
        debounce.stop();
        if (process.running) queued = true;
        else process.running = true;
    }
    property Process process: Process {
        id: worker
        stdinEnabled: root.input !== ""
        onStarted: if (root.input !== "") write(root.input + "\n")
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: (code) => {
            if (code !== 0) root.error = errors.text.trim() || "Status unavailable";
            else {
                try {
                    const value = JSON.parse(output.text);
                    const serialized = JSON.stringify(value);
                    root.error = "";
                    if (serialized !== root.lastValue) {
                        root.lastValue = serialized;
                        root.updated(value);
                    }
                }
                catch (e) { root.error = "Invalid status response: " + e; }
            }
            root.finished();
            if (root.queued) { root.queued = false; Qt.callLater(root.refresh); }
        }
    }
}
