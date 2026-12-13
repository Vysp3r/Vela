import QtQuick

QtObject {
    id: root
    required property string subsystem
    required property string method
    property string error: ""
    property string lastValue: ""
    property bool queued: false
    signal updated(var value)
    function schedule() { if (!debounce.running) debounce.start(); }
    function refresh() { debounce.stop(); if (operation.busy) queued = true; else operation.start({}); }
    property Timer debounce: Timer { interval: 200; onTriggered: root.refresh() }
    property BackendOperation operation: BackendOperation {
        subsystem: root.subsystem; method: root.method
        onFinished: (ok, error, data) => {
            root.error = error;
            if (ok) {
                const value = JSON.stringify(data);
                if (value !== root.lastValue) { root.lastValue = value; root.updated(data); }
            }
            if (root.queued) { root.queued = false; Qt.callLater(root.refresh); }
        }
    }
}
