pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Item {
    id: root
    readonly property string uiStateKey: "NetworkPage"
    readonly property var uiStateFields: ["selected", "joining"]
    readonly property bool retainUi: !!password.text || networkService.busy
    objectName: "networkPage"
    required property var theme
    required property var networkService
    required property real viewportHeight
    implicitHeight: viewportHeight
    property var selected: null
    property var joining: null
    readonly property var currentJoinNetwork: joining && joining.key
        ? networkService.status.networks.find(n => n.key === joining.key) || null : joining
    readonly property string wifiState: networkService.status.wifi?.state || ""
    readonly property bool hasWifi: !!networkService.status.wifi
    readonly property bool showWifiNetworks: hasWifi && networkService.status.wifiEnabled && !networkService.wifiBlocked
    readonly property bool wifiTransitioning: wifiState === "connecting" || wifiState === "disconnecting"
    readonly property string pageTitle: selected ? selected.name : "Network"
    readonly property var profiles: networkService.status.profiles || []
    readonly property var savedProfiles: profiles.filter(p => !p.device && !networkService.status.networks.some(n => n.uuid === p.uuid))
    readonly property var ethernetDevices: networkService.status.devices.filter(device => device.type === "ethernet")
    readonly property var savedEthernet: savedProfiles.filter(profile => profile.type !== "802-11-wireless")
    readonly property var savedWifi: savedProfiles.filter(profile => profile.type === "802-11-wireless")
    function profileFor(device) { return profiles.find(p => p.uuid === device.uuid) || null; }
    function edit(profile) { selected = profile; joining = null; }
    function join(network) { joining = network; password.text = ""; list.contentY = 0; if (password.visible) password.forceActiveFocus(); else joinButton.forceActiveFocus(); }
    function cancelPending() {
        if (editor.item) return (editor.item as NetworkEditor).cancelPending();
        if (!joining) return false;
        joining = null; password.text = ""; return true;
    }
    function joinMethod(network) {
        if (!network) return "";
        if (network.joinSecurity !== undefined) return network.joinSecurity;
        // An older backend snapshot can stay visible during a development reload.
        const value = network.security;
        if (!value || value === "--") return "open";
        if (value.includes("802.1X") || value.includes("EAP") || value.includes("WEP")) return "";
        if (value.includes("WPA2") || value.includes("WPA1")) return "wpa-psk";
        if (value.includes("WPA3")) return "sae";
        if (value.includes("OWE")) return "owe";
        return "";
    }
    function securityLabel(network) {
        return network.security && network.security !== "--" ? network.security : "Open network";
    }
    Loader {
        id: editor
        anchors.fill: parent
        active: !!root.selected
        sourceComponent: NetworkEditor {
            theme: root.theme; networkService: root.networkService; profile: root.selected
            onClosed: root.selected = null
        }
    }
    LabelText {
        id: actionFeedback
        objectName: "networkActionFeedback"
        visible: !root.selected && !!text
        text: root.networkService.busy ? root.networkService.actionStatusText || "Working…"
            : root.networkService.lastError || root.networkService.feedback || ""
        color: !root.networkService.busy && root.networkService.lastError ? root.theme.error : root.theme.secondaryText
        onTextChanged: if (visible && actionFeedback.text) Accessible.announce(actionFeedback.text)
    }
    Flickable {
        id: list
        objectName: "networkList"
        visible: !root.selected
        anchors { top: actionFeedback.visible ? actionFeedback.bottom : parent.top; left: parent.left; right: parent.right; bottom: parent.bottom }
        anchors.topMargin: actionFeedback.visible ? root.theme.normal : 0
        clip: true; contentHeight: body.implicitHeight; boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ShellScrollBar { theme: root.theme }
        Column {
            id: body
            width: list.width - (list.contentHeight > list.height ? 12 : 0)
            spacing: root.theme.normal
            Column {
                width: parent.width; spacing: root.theme.normal
                visible: !root.joining
                LabelText {
                    objectName: "networkConnectivity"
                    text: root.networkService.connectivityLabel || ""
                    visible: !!text
                }
                Column {
                    objectName: "networkEthernetSection"
                    width: parent.width; spacing: root.theme.normal
                    visible: root.ethernetDevices.length > 0 || root.savedEthernet.length > 0
                    SectionCaption {
                        objectName: "networkEthernetHeading"
                        text: "Ethernet"
                    }
                    Repeater {
                        model: root.ethernetDevices
                        DetailCard {
                            required property var modelData
                            objectName: "networkWired-" + modelData.name
                            width: parent.width; theme: root.theme
                            title: modelData.state === "connected" ? modelData.connection : "Ethernet connection"
                            subtitle: highlighted ? modelData.name : modelData.name + " · " + modelData.state
                            badge: highlighted ? "Connected" : ""
                            iconName: "network-wired-symbolic"
                            settingsLabel: root.profileFor(modelData) ? "Configure " + modelData.connection : ""
                            onSettingsActivated: root.edit(root.profileFor(modelData))
                            highlighted: modelData.state === "connected"
                            actionLabel: modelData.state === "connected" || modelData.state === "disconnecting" ? "Disconnect" : "Connect"
                            actionService: root.networkService
                            actionKey: (modelData.state === "connected" || modelData.state === "disconnecting" ? "disconnect:wired:" : "connect:wired:") + modelData.name
                            actionEnabled: !root.networkService.busy && !["unavailable", "unmanaged", "connecting", "disconnecting"].includes(modelData.state)
                            onActivated: root.networkService.perform(modelData.state === "connected" ? "disconnect" : "wired", {device: modelData.name}, title)
                        }
                    }
                    SectionCaption {
                        objectName: "networkSavedEthernetHeading"
                        text: "Saved connections"
                        visible: root.ethernetDevices.length > 0 && root.savedEthernet.length > 0
                    }
                    Repeater {
                        model: root.savedEthernet
                        SavedProfileCard {}
                    }
                }
                Column {
                    objectName: "networkWifiSection"
                    width: parent.width; spacing: root.theme.normal
                    SectionCaption {
                        objectName: "networkWifiSectionHeading"
                        text: "Wi-Fi"
                    }
                    DetailCard {
                        objectName: "networkAdapterCard"
                        width: parent.width; theme: root.theme
                        switchObjectName: "networkWifiSwitch"
                        title: "Wireless adapter"
                        iconName: root.networkService.status.wifiEnabled ? "network-wireless-symbolic" : "network-wireless-disabled-symbolic"
                        subtitle: !root.hasWifi ? "No Wi-Fi adapter available"
                            : root.networkService.wifiBlocked ? "Blocked by the system. Check airplane mode or the wireless switch."
                            : !root.networkService.status.wifiEnabled ? "Wi-Fi is turned off"
                            : root.wifiState === "connecting" ? "Connecting…"
                            : root.wifiState === "disconnecting" ? "Disconnecting…" : ""
                        actionLabel: root.hasWifi ? "Wi-Fi" : ""
                        actionToggle: true
                        actionChecked: root.hasWifi && root.networkService.status.wifiEnabled
                        actionEnabled: root.hasWifi && !root.networkService.wifiBlocked && !root.networkService.busy
                        onActivated: root.networkService.setWifi(!root.networkService.status.wifiEnabled)
                        trailingActions: [StatusButton {
                            objectName: "networkScan"
                            width: root.theme.controlHeight
                            theme: root.theme
                            visible: root.showWifiNetworks
                            iconName: "view-refresh-symbolic"
                            flat: true
                            actionService: root.networkService
                            actionKey: "scan"
                            label: "Scan for nearby Wi-Fi networks"
                            enabled: !root.networkService.busy
                            onActivated: root.networkService.perform("scan", {device: root.networkService.status.wifi.name})
                        }]
                    }
                    Repeater {
                        model: root.showWifiNetworks ? root.networkService.status.networks : []
                        DetailCard {
                            required property var modelData
                            width: parent.width; theme: root.theme
                            readonly property bool disconnecting: modelData.active && root.wifiState === "disconnecting"
                            readonly property bool connected: modelData.active && root.wifiState === "connected"
                            objectName: "networkNearby-" + (modelData.key || modelData.ssid)
                            title: modelData.ssid
                            iconName: "network-wireless-symbolic"
                            subtitle: (modelData.signal >= 70 ? "Strong signal" : modelData.signal >= 40 ? "Good signal" : "Weak signal") + " · " + root.securityLabel(modelData)
                            badge: connected ? "Connected" : disconnecting ? "Disconnecting…"
                                : modelData.active && root.wifiState === "connecting" ? "Connecting…"
                                : modelData.uuid ? "Saved" : !root.joinMethod(modelData) ? "Setup unavailable" : ""
                            highlighted: connected
                            settingsLabel: root.profileFor(modelData) ? "Edit " + title + " · " + root.securityLabel(modelData) : ""
                            onSettingsActivated: {
                                const profile = root.profileFor(modelData);
                                if (profile) root.edit(profile);
                            }
                            actionService: root.networkService
                            actionKey: (connected || disconnecting ? "disconnect:" : "connect:") + (modelData.key || modelData.ssid)
                            actionLabel: connected || disconnecting ? "Disconnect" : "Connect"
                            actionEnabled: !root.networkService.busy && !root.wifiTransitioning && root.networkService.status.wifiEnabled && (connected || !!modelData.uuid || !!root.joinMethod(modelData))
                            onActivated: {
                                if (connected) root.networkService.disconnectWifi(title);
                                else if (modelData.uuid) root.networkService.perform("connect", {uuid: modelData.uuid, device: root.networkService.status.wifi.name}, title);
                                else root.join(modelData);
                            }
                        }
                    }
                    DetailCard {
                        width: parent.width; theme: root.theme
                        visible: root.showWifiNetworks && root.wifiState === "connected" && !root.networkService.status.networks.some(n => n.active)
                        title: root.networkService.status.wifi ? root.networkService.status.wifi.connection || "Wi-Fi" : "Wi-Fi"
                        badge: "Connected"; highlighted: true; iconName: "network-wireless-symbolic"
                        actionService: root.networkService; actionKey: "disconnect"
                        actionLabel: "Disconnect"; actionEnabled: !root.networkService.busy
                        settingsLabel: root.networkService.status.wifi && root.profileFor(root.networkService.status.wifi) ? "Configure Wi-Fi connection" : ""
                        onSettingsActivated: root.edit(root.profileFor(root.networkService.status.wifi))
                        onActivated: root.networkService.disconnectWifi(title)
                    }
                    DetailCard {
                        objectName: "networkWifiEmpty"
                        width: parent.width; theme: root.theme
                        visible: root.showWifiNetworks && !root.wifiTransitioning && root.wifiState !== "connected"
                            && !root.networkService.status.networks.length
                            && !(root.networkService.busy && root.networkService.currentAction === "scan")
                        title: "No nearby Wi-Fi networks"
                    }
                    SectionCaption {
                        objectName: "networkSavedWifiHeading"
                        text: "Saved networks"
                        visible: root.savedWifi.length > 0
                    }
                    Repeater {
                        model: root.savedWifi
                        SavedProfileCard {}
                    }
                }
            }
            Column {
                width: parent.width; spacing: root.theme.normal; visible: !!root.joining
                DetailCard {
                    width: parent.width; theme: root.theme
                    title: root.joining ? root.joining.ssid : ""
                    subtitle: root.joining ? root.securityLabel(root.joining) : ""
                }
                LabelText {
                    objectName: "networkJoinAvailability"
                    visible: !root.networkService.busy && !!text
                    text: !root.networkService.status.wifi ? "The Wi-Fi adapter is unavailable."
                        : root.networkService.wifiBlocked ? "Wi-Fi is blocked by the system."
                        : !root.networkService.status.wifiEnabled ? "Turn on Wi-Fi before connecting."
                        : !root.currentJoinNetwork ? "This network is no longer in the list. Go back and search again." : ""
                }
                SettingsTextField {
                    id: password; objectName: "networkPassword"
                    width: parent.width; theme: root.theme
                    visible: ["wpa-psk", "sae"].includes(root.joinMethod(root.joining))
                    echoMode: TextInput.Password; inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    placeholderText: "Wi-Fi password"; Accessible.name: "Wi-Fi password"
                    onAccepted: joinButton.trigger()
                }
                StatusButton {
                    id: joinButton
                    actionService: root.networkService; actionKey: "join"; suggested: true
                    objectName: "networkJoin"
                    width: parent.width; theme: root.theme; label: "Connect"
                    enabled: !root.networkService.busy && !root.wifiTransitioning && !!root.networkService.status.wifi
                        && root.networkService.status.wifiEnabled && !!root.joinMethod(root.currentJoinNetwork)
                    onActivated: {
                        const network = root.currentJoinNetwork;
                        if (!network) return;
                        root.networkService.perform("join", {ssid: network.ssid, ssidBytes: network.ssidBytes,
                            security: root.joinMethod(network), password: password.text,
                            device: root.networkService.status.wifi.name, bssid: network.bssid}, network.ssid);
                        password.text = "";
                    }
                }
            }
        }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = root.Window.window.activeFocusItem;
            if (!item || root.selected) return;
            let ancestor = item;
            while (ancestor && ancestor !== body) ancestor = ancestor.parent;
            if (!ancestor) return;
            const point = item.mapToItem(body, 0, 0);
            if (point.y < list.contentY) list.contentY = Math.max(0, point.y);
            else if (point.y + item.height > list.contentY + list.height)
                list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, point.y + item.height - list.height));
        }
    }
    component SectionCaption: LabelText {
        topPadding: root.theme.tight
        font.weight: Font.DemiBold
        Accessible.role: Accessible.Heading
        Accessible.ignored: !visible
    }
    component SavedProfileCard: DetailCard {
        required property var modelData
        readonly property bool wifi: modelData.type === "802-11-wireless"
        width: parent.width; theme: root.theme
        objectName: "networkSaved-" + modelData.uuid
        title: modelData.name
        iconName: wifi ? "network-wireless-symbolic" : "network-wired-symbolic"
        subtitle: modelData.autoconnect ? "Connects automatically" : "Connect manually"
        settingsLabel: "Edit " + modelData.name
        onSettingsActivated: root.edit(modelData)
        actionService: root.networkService
        actionKey: "saved:" + modelData.uuid
        actionLabel: "Connect"
        actionEnabled: !root.networkService.busy && (!wifi
            || root.hasWifi && root.networkService.status.wifiEnabled && !root.wifiTransitioning)
        onActivated: root.networkService.perform("connect", {uuid: modelData.uuid}, title)
    }
    component LabelText: Text {
        width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText
        font.family: root.theme.fontFamily; font.pixelSize: root.theme.smallText; color: root.theme.secondaryText
    }
    Connections {
        target: root.networkService
        ignoreUnknownSignals: true
        function onActionFinished(action, success) { if (action === "join" && success) { root.joining = null; password.text = ""; } }
    }
}
