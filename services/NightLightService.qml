import QtQuick
import Quickshell
import "Schedule.js" as Schedule
Scope {
    id: root
    property bool backendEnabled: true
    required property var preferences
    readonly property var config: preferences.nightLight
    property double now: Date.now()
    readonly property bool scheduled: Schedule.active(new Date(now).getHours() * 60 + new Date(now).getMinutes(), config.start, config.end)
    readonly property bool requested: config.mode === "Manual" || (config.mode === "Scheduled" && scheduled)
    property bool applied: false
    property string error: ""
    property string clockError: ""
    readonly property bool observing: backendEnabled && preferences.ready && config.mode === "Scheduled"
    readonly property bool owning: backendEnabled && preferences.ready && requested
    property bool observingHeld: false
    property bool owningHeld: false
    property double requestId: -1
    property double stateRequestId: -1
    property bool syncQueued: false
    property int requestTemperature: 0
    function subscriptions() {
        if (observing !== observingHeld) {
            observingHeld = observing;
            if (observing) Backend.acquire("session"); else { Backend.release("session"); clockError = ""; }
        }
        if (owning !== owningHeld) {
            owningHeld = owning;
            if (owning) Backend.acquire("night_light"); else { Backend.release("night_light"); applied = false; error = ""; requestId = -1; stateRequestId = -1; syncQueued = false; }
        }
    }
    onObservingChanged: subscriptions()
    onOwningChanged: { subscriptions(); apply.restart(); }
    function reconcile() { now = Date.now(); }
    onConfigChanged: apply.restart()
    onRequestedChanged: apply.restart()
    SystemClock { enabled: root.config.mode === "Scheduled"; precision: SystemClock.Minutes; onDateChanged: root.reconcile() }
    Timer { id: apply; interval: 200; onTriggered: root.sync() }
    function sync() {
        subscriptions();
        if (!owning || !Backend.ready) return;
        if (requestId >= 0) { syncQueued = config.temperature !== requestTemperature; return; }
        syncQueued = false;
        requestTemperature = config.temperature;
        const id = Backend.send("night_light.set", {enabled: true, temperature: config.temperature});
        if (id <= 0) {
            stateRequestId = -1;
            applied = false;
            error = Backend.rejection(id);
            return;
        }
        requestId = id;
        stateRequestId = id;
    }
    Connections {
        target: Backend
        function onReadyChanged() { if (Backend.ready) apply.restart(); }
        function onResponse(id, ok, error, data) {
            if (id !== root.requestId) return;
            root.requestId = -1;
            if (!ok) { root.applied = false; root.error = error; }
            if (root.syncQueued) Qt.callLater(root.sync);
        }
        function onState(name, data) {
            if (name === "session" && root.observing) { if (data.reconcile) root.reconcile(); root.clockError = data.error || ""; }
            if (name === "night_light" && root.owning && data.requestId === root.stateRequestId) { root.applied = !!data.applied; root.error = data.error || ""; }
        }
        function onUnavailable(name) {
            if (name === "session" && root.observing) root.clockError = "Resume and timezone events unavailable; minute clock checks remain active.";
            if (name === "night_light" && root.owning) { root.applied = false; root.requestId = -1; root.error = "Night Light backend stopped."; }
        }
        function onAvailable(name) { if (name === "session") root.clockError = ""; }
    }
    Component.onDestruction: { if (observingHeld) Backend.release("session"); if (owningHeld) Backend.release("night_light"); }
    Connections { target: root.preferences; function onReadyChanged() { root.reconcile(); root.sync(); } }
    Component.onCompleted: { reconcile(); sync(); }
}
