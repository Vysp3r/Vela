import QtQuick

QtObject {
    id: root
    readonly property var status: events.network
    readonly property var connected: status.devices.filter(d => d.state === "connected" && d.type !== "loopback")
    readonly property bool wifiBlocked: !!status.wifi && status.wifiHardwareEnabled === false
    readonly property string connectivityLabel: {
        if (!connected.length || monitorError) return "";
        // NMConnectivityState. Unknown can mean that checks are disabled.
        switch (status.connectivity) {
        case 2: return "Sign-in required";
        case 3: return "Limited internet access";
        default: return "";
        }
    }
    readonly property string summary: {
        if (!connected.length) return wifiBlocked ? "Wi-Fi is blocked by the system" : "Disconnected";
        const name = connected[0].connection;
        return connectivityLabel ? name + " · " + connectivityLabel : name;
    }
    readonly property bool busy: wifiAction.busy
    property string actionErrorText: ""
    property string actionFeedbackKey: ""
    property string actionBusyText: "Applying…"
    property string actionTarget: ""
    readonly property string actionStatusText: {
        if (actionTarget && currentAction === "disconnect") return "Disconnecting from “" + actionTarget + "”…";
        if (actionTarget && ["connect", "join", "wired"].includes(currentAction)) return "Connecting to “" + actionTarget + "”…";
        return actionBusyText;
    }
    required property var events
    readonly property var profiles: status.profiles
    property string monitorError: events.error
    readonly property string lastError: actionErrorText || monitorError
    function refresh() { events.refresh() }
    property string feedback: ""
    signal actionFinished(string action, bool success)
    property string currentAction: ""
    function perform(action, data = {}, target = "") {
        if (busy) return;
        data.action = action;

        currentAction = action;
        actionTarget = target;
        feedback = "";
        actionErrorText = "";
        switch (action) {
        case "connect": case "join": case "wired": actionBusyText = "Connecting…"; break;
        case "disconnect": actionBusyText = "Disconnecting…"; break;
        case "scan": actionBusyText = "Searching…"; break;
        case "save": actionBusyText = "Saving…"; break;
        case "forget": actionBusyText = "Forgetting…"; break;
        default: actionBusyText = "Applying…";
        }
        wifiAction.start(data);
    }
    function setWifi(enabled) { if (!wifiBlocked) perform("radio", {enabled: enabled}); }
    function disconnectWifi(name) { if (status.wifi) perform("disconnect", {device: status.wifi.name}, name); }
    property BackendOperation wifiAction: BackendOperation {
        subsystem: "network_actions"
        method: "network.action"
        timeout: 55000
        onFinished: (ok, error, data) => {
            root.actionErrorText = ok ? "" : error || "Network action failed.";
            if (ok) {
                switch (root.currentAction) {
                case "connect": case "join": case "wired": root.feedback = "Connected."; break;
                case "disconnect": root.feedback = "Disconnected. Select a network to reconnect."; break;
                case "save": root.feedback = "Saved. Changes take effect the next time this network connects."; break;
                default: root.feedback = "";
                }
                if (data.notice) root.feedback = data.notice;
            }
            root.actionFinished(root.currentAction, ok);
            root.refresh();
        }
    }
}
