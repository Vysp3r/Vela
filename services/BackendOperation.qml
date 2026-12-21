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
    property bool completing: false
    property double generation: 0
    signal finished(bool ok, string error, var data)
    function start(params) {
        if (busy) return false;
        generation++;
        parameters = params || {}; requestId = -1;
        backend.beginOperation();
        backend.acquire(subsystem); deadline.start();
        busy = true;
        dispatch();
        return true;
    }
    function dispatch() {
        if (!busy || completing || requestId >= 0 || !backend.ready) return;
        const current = generation;
        const id = backend.send(method, parameters);
        // A disconnect can finish this operation and start another inside send.
        if (!busy || current !== generation) return;
        parameters = ({});
        if (!Number.isSafeInteger(id) || id <= 0) {
            complete(false, Backend.rejection(id), {});
            return;
        }
        requestId = id;
    }
    function complete(ok, error, data) {
        if (!busy || completing) return;
        completing = true;
        deadline.stop(); parameters = ({}); requestId = -1;
        backend.endOperation();
        backend.release(subsystem);
        completing = false;
        busy = false;
        finished(ok, error, data || {});
    }
    function cancel() { complete(false, "Operation cancelled; refresh before retrying.", {}); }
    property Timer deadline: Timer { interval: root.timeout; onTriggered: root.complete(false, "Operation timed out; refresh before retrying.", {}) }
    property Connections events: Connections {
        target: root.backend
        function onReadyChanged() { if (root.backend.ready) Qt.callLater(root.dispatch); }
        function onResponse(id, ok, error, data) { if (id > 0 && id === root.requestId) root.complete(ok, error, data); }
        function onUnavailable(name) { if (name === root.subsystem) root.complete(false, "Backend disconnected; refresh before retrying.", {}); }
    }
    Component.onDestruction: {
        parameters = ({});
        if (busy && !completing) {
            completing = true;
            backend.endOperation();
            backend.release(subsystem);
        }
    }
}
