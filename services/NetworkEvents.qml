import QtQuick

QtObject {
    id: root
    property bool enabled: true
    property bool initialized: false
    property var network: ({devices: [], wifi: null, wifiEnabled: false, networks: [], profiles: []})
    property var vpn: ({profiles: [], devices: [], visible: false})
    property string error: Backend.errors.network || Backend.error
    property string networkJson: JSON.stringify(network)
    property string vpnJson: JSON.stringify(vpn)
    function refresh() { /* NetworkManager signals keep the authoritative cache current. */ }
    function apply(value) {
        const n = JSON.stringify(value.network);
        const v = JSON.stringify(value.vpn);
        if (n !== networkJson) { networkJson = n; network = value.network; }
        if (v !== vpnJson) { vpnJson = v; vpn = value.vpn; }
    }
    Component.onCompleted: { initialized = true; if (enabled) { Backend.acquire("network"); if (Backend.states.network) apply(Backend.states.network); } }
    Component.onDestruction: if (enabled) Backend.release("network")
    onEnabledChanged: if (initialized) { if (enabled) Backend.acquire("network"); else Backend.release("network"); }
    property Connections connection: Connections {
        target: Backend
        function onState(name, data) { if (name === "network" && root.enabled) root.apply(data); }
    }
}
