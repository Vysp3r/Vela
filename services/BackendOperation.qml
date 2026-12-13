import QtQuick

// One scoped request. Holds its subscription until response, failure or destruction.
QtObject {
    id: root
    property var backend: Backend
    required property string subsystem
    required property string method
    property int timeout: 30000
    property bool busy: false
    property double requestId: -1
    property var parameters: ({})
    signal finished(bool ok, string error, var data)
    function start(params) {
        if (busy) return false;
        busy = true; parameters = params || {}; requestId = -1;
        backend.beginOperation();
        backend.acquire(subsystem); deadline.start();
        dispatch();
        return true;
    }
    function dispatch() {
        if (!busy || requestId >= 0 || !backend.ready) return;
        requestId = backend.send(method, parameters);
        parameters = ({});
    }
    function complete(ok, error, data) {
        if (!busy) return;
        deadline.stop(); parameters = ({}); requestId = -1;
        backend.endOperation();
        backend.release(subsystem); busy = false;
        finished(ok, error, data || {});
    }
    function cancel() { complete(false, "Operation cancelled; refresh before retrying.", {}); }
    property Timer deadline: Timer { interval: root.timeout; onTriggered: root.complete(false, "Operation timed out; refresh before retrying.", {}) }
    property Connections events: Connections {
        target: root.backend
        function onReadyChanged() { if (root.backend.ready) Qt.callLater(root.dispatch); }
        function onResponse(id, ok, error, data) { if (id === root.requestId) root.complete(ok, error, data); }
        function onUnavailable(name) { if (name === root.subsystem) root.complete(false, "Backend disconnected; refresh before retrying.", {}); }
    }
    Component.onDestruction: {
        parameters = ({});
        if (busy) {
            backend.endOperation();
            backend.release(subsystem);
        }
    }
}
