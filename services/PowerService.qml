import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import "PowerLogic.js" as PowerLogic

Scope {
    id: root
    property var backendCommand: [Quickshell.shellPath(".local/bin/vela-backend"), "power-action"]
    readonly property var devices: UPower.devices.values.filter(device => device.ready && device.isPresent && (device.isLaptopBattery || device.type === UPowerDeviceType.Ups))
    readonly property var batteryDevices: devices.filter(device => device.isLaptopBattery)
    readonly property var upsDevices: devices.filter(device => device.type === UPowerDeviceType.Ups)
    readonly property bool onBattery: UPower.onBattery
    property var capabilities: ({profiles: [], activeProfile: "", profileDetail: "Check power controls to see available profiles.", batteries: [], chargeDetail: ""})
    property var request: ({action: "read"})
    property string actionFeedbackKey: ""
    property string actionErrorText: ""
    property string actionBusyText: "Applying…"
    readonly property bool busy: worker.running
    property var warningLevels: ({})
    signal lowBattery(string title, string detail)

    function refresh() { return send({action: "read"}); }
    function setProfile(profile) { return send({action: "profile", profile: profile}); }
    function setChargeLimit(path, enabled) { return send({action: "charge", path: path, enabled: enabled}); }
    function send(value) {
        if (busy) return false;
        request = value;
        actionErrorText = "";
        actionBusyText = value.action === "read" ? "Checking…" : "Applying…";
        worker.running = true;
        deadline.restart();
        return true;
    }
    function percent(device) { return PowerLogic.percentage(device.percentage); }
    function deviceStatus(device) {
        const charging = device.state === UPowerDeviceState.Charging;
        const time = PowerLogic.duration(charging ? device.timeToFull : device.timeToEmpty);
        return UPowerDeviceState.toString(device.state) + (time ? " · " + time + (charging ? " until full" : " remaining") : "");
    }
    function summary(device) {
        const amount = percent(device);
        return (amount < 0 ? "Charge unknown" : amount + "%") + " · " + deviceStatus(device);
    }
    function checkWarnings() {
        const next = {};
        for (const device of devices) {
            const key = device.nativePath || device.model;
            const result = PowerLogic.warning(warningLevels[key] || 0, percent(device), device.state === UPowerDeviceState.Discharging || device.state === UPowerDeviceState.Empty);
            next[key] = result.level;
            if (result.notify) lowBattery(result.level === 2 ? "Battery critically low" : "Battery low", (device.model || (device.type === UPowerDeviceType.Ups ? "UPS" : "Battery")) + " · " + summary(device));
        }
        warningLevels = next;
    }
    // Native UPower objects keep these bindings reactive without a polling process.
    readonly property string warningState: JSON.stringify(devices.map(device => [device.nativePath, device.percentage, device.state]))
    onWarningStateChanged: checkWarnings()
    Timer { id: deadline; interval: 85000; onTriggered: { root.actionErrorText = "Power service timed out. Reopen Power to check the current settings."; worker.running = false; } }
    Process {
        id: worker
        command: root.backendCommand
        stdinEnabled: true
        onStarted: { write(JSON.stringify(root.request) + "\n"); stdinEnabled = false; }
        stdout: StdioCollector { id: result }
        onExited: code => {
            deadline.stop();
            stdinEnabled = true;
            try {
                const data = JSON.parse(result.text);
                if (code !== 0 || data.error) root.actionErrorText = data.error || "Power action failed.";
                else root.capabilities = data;
            } catch (error) { if (!root.actionErrorText) root.actionErrorText = "Power service unavailable."; }
        }
    }
}
