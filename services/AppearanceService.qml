import QtQuick
import Quickshell

Scope {
    id: root
    required property var preferences
    property var backend: Backend
    readonly property string desired: preferences.effectiveLightTheme ? "prefer-light" : "prefer-dark"
    property string applied: ""
    property string requested: ""
    property string error: ""
    onDesiredChanged: sync.restart()
    function reconcile() {
        if (!preferences.ready || operation.busy || applied === desired) return;
        requested = desired;
        operation.start({light: preferences.effectiveLightTheme});
    }
    Timer { id: sync; interval: 0; onTriggered: root.reconcile() }
    BackendOperation {
        id: operation
        backend: root.backend
        subsystem: "appearance"
        method: "appearance.set"
        onFinished: (ok, error, data) => {
            root.applied = ok ? root.requested : "";
            root.error = ok ? "" : error;
            // Coalesce changes made while the previous write was in flight.
            if (root.desired !== root.requested) sync.restart();
        }
    }
    Connections {
        target: root.preferences
        function onReadyChanged() { sync.restart(); }
    }
    Connections {
        target: root.backend
        function onReadyChanged() {
            if (root.backend.ready) sync.restart();
        }
    }
    Component.onCompleted: sync.restart()
}
