import QtQuick
import Quickshell
import Quickshell.Io
import "notifications"
import "services"

ShellRoot {
    Component.onCompleted: Quickshell.inhibitReloadPopup()
    property bool observerReady: false
    Connections {
        target: Backend
        function onAvailable(subsystem) { if (subsystem === "notifications") observerReady = true; }
        function onUnavailable(subsystem) { if (subsystem === "notifications") observerReady = false; }
    }
    Theme { id: theme }
    QtObject { id: preferences; property var privacy: ({previews:true,apps:{}}) }
    NotificationStore { id: notices; preferences: preferences }
    NotificationWindow { id: popup; theme: theme; store: notices }
    function popupCards(item) {
        let result = item.objectName === "notificationPopupCard" ? [item.notification.id] : [];
        for (const child of item.children || []) result = result.concat(popupCards(child));
        return result;
    }
    property int snapshotReads: 0
    property int generation: -1
    property int requestedGeneration: 0
    property var snapshotCommand: ["sh", "-c", 'IFS= read -r request; sleep .2; printf "%s\\n" "$request"']
    property int profileReads: 0
    property int networkReads: 0
    property int vpnReads: 0
    property var profileFixture: [{uuid: "initial"}]
    NetworkEvents {
        id: networkEvents
        enabled: false
        error: ""
        network: ({profiles: profileFixture, devices: [], networks: []})
    }
    NetworkService { id: network; events: networkEvents }
    VpnService { id: vpn; events: networkEvents }
    Connections { target: network; function onStatusChanged() { networkReads++; } }
    Connections { target: vpn; function onStatusChanged() { vpnReads++; } }
    property int snapshots: 0
    Snapshot {
        id: snapshot
        command: snapshotCommand
        input: JSON.stringify({generation: requestedGeneration})
        onUpdated: value => { snapshots++; generation = value.generation; }
        onFinished: snapshotReads++
    }
    Timer { interval: 100; repeat: true; running: true; onTriggered: console.log("TEST_STATE", JSON.stringify({observerReady: observerReady, live: notices.notices.length, history: notices.history.entries.map(e => e.summary), summaries: notices.notices.map(n => n.summary), appNames: notices.notices.map(n => notices.appNameFor(n)), profileReads: profileReads, vpnReads: vpnReads, networkReads: networkReads, networkProfiles: network.status.profiles, networkError: network.lastError, snapshots: snapshots, snapshotReads: snapshotReads, generation: generation, snapshotError: snapshot.error, cards: popupCards(popup.contentItem).length, cardIds: popupCards(popup.contentItem), visible: notices.visibleNotices.length, dnd: notices.dnd})) }
    Timer { id: events; interval: 40; repeat: true; onTriggered: { requestedGeneration++; snapshot.schedule(); } }
    IpcHandler {
        target: "test"
        function state(): string { return JSON.stringify({observerReady: observerReady, live: notices.notices.length, history: notices.history.entries.map(e => e.summary), summaries: notices.notices.map(n => n.summary), appNames: notices.notices.map(n => notices.appNameFor(n)), profileReads: profileReads, vpnReads: vpnReads, networkReads: networkReads, networkProfiles: network.status.profiles, networkError: network.lastError, snapshots: snapshots, snapshotReads: snapshotReads, generation: generation, snapshotError: snapshot.error, cards: popupCards(popup.contentItem).length, cardIds: popupCards(popup.contentItem), visible: notices.visibleNotices.length, dnd: notices.dnd}); }
        function networkScanBurst(): void {
            networkEvents.apply({network: {profiles: profileFixture, devices: [], networks: [{ssid: "AP"}]}, vpn: networkEvents.vpn});
            for (let i = 0; i < 100; i++) networkEvents.apply({network: networkEvents.network, vpn: networkEvents.vpn});
        }
        function networkEdit(): void { profileFixture = [{uuid: "edited"}]; networkEvents.network = {profiles: profileFixture, devices: [], networks: []}; }
        function networkFailProfile(): void { networkEvents.error = "Disconnected"; }
        function networkRecoverProfile(): void {
            networkEvents.error = "";
            networkEvents.network = {profiles: [{uuid: "recovered"}], devices: [], networks: []};
        }
        function invokeQueuedAction(): void { notices.notices[3].actions[0].invoke(); }
        function networkDelete(): void { networkEvents.network = {profiles: [], devices: [], networks: []}; }
        function startEvents(): void { events.start(); }
        function stopEvents(): void { events.stop(); requestedGeneration = 42; snapshot.schedule(); }
        function failSnapshot(): void { snapshot.command = ["false"]; snapshot.refresh(); }
        function recoverSnapshot(): void { snapshot.command = snapshotCommand; snapshot.refresh(); }
        function invalidateSnapshot(): void { snapshot.invalidate(); snapshot.refresh(); }
        function refreshBurst(): void { snapshot.refresh(); snapshot.refresh(); snapshot.refresh(); }
        function dndOn(): void { notices.setDnd(30); }
        function dndBriefly(): void { notices.setDnd(0.01); }
        function pauseFirst(): void { notices.hover(notices.notices[0].id, true); }
        function resumeFirst(): void { notices.hover(notices.notices[0].id, false); }
        function clearHistory(): void { popup.clearHistory(); }
        function dismissFirst(): void { notices.notices[0].dismiss(); }
        function reload(): void { Qt.callLater(() => Quickshell.reload(false)); }
    }
}
