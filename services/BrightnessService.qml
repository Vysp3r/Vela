import QtQuick
import Quickshell
Scope {
    id: root
    property var backend: Backend
    property int generation: 0
    property int requestGeneration: 0
    property bool refreshQueued: false
    property var outputs: []
    property string error: ""
    property var pending: ({})
    property var request: ({action: "read"})
    readonly property bool busy: worker.busy
    signal changed(string output, int percent)
    function refresh() { if (!busy) send({action: "read"}); else refreshQueued = true; }
    function setValue(output, percent) {
        if (!output.available) return;
        pending = Object.assign({}, pending, {[output.name]: {action: "write", name: output.name, token: output.token, percent: Math.round(percent)}});
        debounce.restart();
    }
    function flush() {
        if (busy) return;
        const keys = Object.keys(pending); if (!keys.length) return;
        const next = pending[keys[0]], rest = Object.assign({}, pending); delete rest[keys[0]]; pending = rest; send(next);
    }
    function send(value) { request = value; requestGeneration = generation; error = ""; worker.start(value); }
    Timer { id: debounce; interval: 180; onTriggered: root.flush() }
    BackendOperation {
        id: worker
        backend: root.backend
        subsystem: "brightness"
        method: "brightness.request"
        onFinished: (ok, error, value) => {
            if (root.requestGeneration !== root.generation) root.refreshQueued = true;
            else if (!ok) root.error = error;
            else if (value.outputs) root.outputs = value.outputs;
            else { root.outputs = root.outputs.map(o => o.name === value.name ? Object.assign({}, o, value) : o); root.changed(value.name, value.percent); }
            if (root.refreshQueued) { root.refreshQueued = false; Qt.callLater(root.refresh); }
            else Qt.callLater(root.flush);
        }
    }
    Connections { target: root.backend; function onState(name, data) { if (name === "display") { root.generation++; root.pending = ({}); root.outputs = []; root.refresh(); } } }
}
