import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Bluetooth

QtObject {
    id: root
    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool radioBlocked: !!adapter && adapter.state === BluetoothAdapterState.Blocked
    readonly property var status: ({
        available: !!adapter, powered: !!adapter && adapter.enabled && !radioBlocked, radioBlocked: radioBlocked,
        discoverable: !!adapter && adapter.discoverable,
        name: adapter ? adapter.name : "", systemName: "",
        devices: adapter ? adapter.devices.values.map(device => ({
            address: device.address, path: device.dbusPath, name: device.name || device.address,
            connected: device.connected, paired: device.paired, trusted: device.trusted,
            blocked: device.blocked, battery: device.batteryAvailable ? Math.round(device.battery * 100) + "%" : ""
        })).sort((a, b) => Number(b.connected) - Number(a.connected) || Number(b.paired) - Number(a.paired) || a.name.localeCompare(b.name)) : []
    })
    readonly property bool busy: action.running
    property string actionErrorText: ""
    property string actionFeedbackKey: ""
    property string actionBusyText: "Applying…"
    readonly property string lastError: actionErrorText
    property string notice: ""
    property bool renaming: false
    property bool pairing: false
    property string pairingName: ""
    property var pairingPrompt: ({kind: "", value: ""})
    property var scanAdapter: null
    readonly property bool scanning: !!scanAdapter && scanAdapter.discovering
    signal nameChangedSuccessfully()
    function refresh() {} // Native BlueZ properties update reactively.
    function setPower(enabled) {
        if (!adapter || radioBlocked || busy) return;
        if (!enabled) stopScan();
        run("power", adapter, String(enabled), enabled ? "Turning on…" : "Turning off…");
    }
    function setDiscoverable(enabled) { run("discoverable", adapter, String(enabled), "Updating visibility…"); }
    function device(address) { return adapter ? adapter.devices.values.find(d => d.address === address) : null; }
    function setConnected(address, connected) { run(connected ? "connect" : "disconnect", device(address), "", connected ? "Connecting…" : "Disconnecting…"); }
    function setTrusted(address, enabled) { run("trusted", device(address), String(enabled), "Updating automatic connections…"); }
    function setBlocked(address, enabled) { run("blocked", device(address), String(enabled), "Updating device…"); }
    function forget(address) { run("forget", device(address), "", "Forgetting device…"); }
    property string pendingName: ""
    property string requestedName: ""
    property var nameAdapter: null
    property bool nameFailed: false
    function setName(name) {
        name = name.trim();
        if (!name || !adapter || (name === adapter.name && !renaming && !pendingName)) return;
        pendingName = name; nameAdapter = adapter; nameFailed = false;
        Qt.callLater(flushName);
    }
    function flushName() {
        if (busy || !pendingName || nameFailed) return;
        if (adapter !== nameAdapter) { pendingName = ""; return; }
        requestedName = pendingName;
        run("name", adapter, requestedName, "Renaming…");
    }
    function resetName() { pendingName = ""; run("reset-name", adapter, "", "Resetting name…"); }
    function startScan() {
        if (!status.powered || busy) return;
        actionErrorText = ""; notice = "";
        scanAdapter = adapter;
        scanAdapter.discovering = true;
        scanTimeout.restart();
    }
    function stopScan() {
        scanTimeout.stop();
        if (scanAdapter) scanAdapter.discovering = false;
        scanAdapter = null;
    }
    function pairDevice(address) {
        const target = device(address);
        if (!target || busy) return;
        pairingName = target.name || address;
        run("pair", target, "", "Pairing…");
    }
    function respondPairing(accept, value) { action.write(JSON.stringify({accept: accept, value: value || ""}) + "\n"); }
    function cancelPairing() { if (pairing) action.write(JSON.stringify({cancel: true}) + "\n"); }
    function run(operation, target, value, busyText) {
        if (busy || !target) return;
        actionErrorText = ""; notice = "";
        renaming = operation === "name" || operation === "reset-name";
        pairing = operation === "pair";
        pairingPrompt = {kind: "", value: ""};
        actionBusyText = busyText;
        action.command = ["timeout", "120", Quickshell.shellPath(".local/bin/vela-backend"), "bluetooth-action", operation, target.dbusPath, value];
        action.running = true;
    }
    onAdapterChanged: stopScan()
    onStatusChanged: if (!status.powered && scanAdapter) stopScan()
    Component.onDestruction: stopScan()
    property Timer scanTimeout: Timer { interval: 60000; onTriggered: root.stopScan() }
    property Process action: Process {
        stdinEnabled: true
        stdout: SplitParser { onRead: data => {
            try {
                const event = JSON.parse(data);
                if (event.error) root.actionErrorText = event.error;
                if (event.notice) root.notice = event.notice;
                if (event.prompt !== undefined) root.pairingPrompt = {kind: event.prompt, value: event.value || ""};
            } catch (error) { root.actionErrorText = "Could not read the Bluetooth response."; }
        } }
        stderr: StdioCollector { id: actionError }
        onExited: code => {
            if (code !== 0 && !root.actionErrorText)
                root.actionErrorText = code === 124 ? "Bluetooth took too long to respond. Try again with the device nearby." : (actionError.text.trim() || "Bluetooth could not complete this action. Try again.");
            if (code === 0 && root.renaming) root.nameChangedSuccessfully();
            if (root.renaming && root.requestedName) {
                if (code !== 0 || root.actionErrorText) root.nameFailed = true;
                else if (root.pendingName === root.requestedName) root.pendingName = "";
                root.requestedName = "";
            }
            if (code === 0 && root.pairing && !root.notice) root.notice = "Paired and connected. Your device can now reconnect automatically.";
            root.renaming = false; root.pairing = false;
            root.pairingPrompt = {kind: "", value: ""};
            Qt.callLater(root.flushName);
        }
    }
}
