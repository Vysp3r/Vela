pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    readonly property string uiStateKey: "BluetoothPage"
    readonly property var uiStateFields: ["settingsExpanded", "expandedDevice", "adapterNameDraft", "nameEdited"]
    property alias adapterNameDraft: adapterName.text
    property bool nameEdited: false
    readonly property bool retainUi: pairing || bluetoothService.busy
    required property var theme
    required property var bluetoothService
    readonly property var status: bluetoothService.status
    readonly property var knownDevices: status.devices.filter(d => d.paired || d.connected || d.blocked)
    readonly property var nearbyDevices: status.devices.filter(d => !d.paired && !d.connected && !d.blocked)
    readonly property bool pairing: bluetoothService.pairing === true
    readonly property var prompt: bluetoothService.pairingPrompt || ({kind: "", value: ""})
    property bool settingsExpanded: false
    property string expandedDevice: ""
    property string forgetAddress: ""
    property string forgetName: ""
    spacing: theme.normal
    objectName: "bluetoothPage"
    function cancelPending() {
        if (forgetAddress) { forgetAddress = ""; return true; }
        if (pairing) { bluetoothService.cancelPairing(); return true; }
        if (expandedDevice) { expandedDevice = ""; return true; }
        if (settingsExpanded) { settingsExpanded = false; return true; }
        return false;
    }
    Component.onDestruction: { bluetoothService.stopScan(); bluetoothService.cancelPairing(); }
    onVisibleChanged: { if (!visible) { bluetoothService.stopScan(); bluetoothService.cancelPairing(); } }
    onPromptChanged: {
        pairingCode.text = "";
        if (prompt.kind === "pin" || prompt.kind === "passkey") pairingCode.forceActiveFocus();
        else if (prompt.kind) cancelPair.forceActiveFocus();
    }
    DetailCard {
        objectName: "bluetoothAdapterCard"
        width: parent.width; theme: root.theme
        title: "Bluetooth"
        subtitle: !root.status.available ? "No Bluetooth adapter available"
            : root.status.radioBlocked ? "Blocked by the system. Check airplane mode or the wireless switch."
            : root.status.powered ? "" : "Bluetooth is turned off"
        iconName: root.status.powered ? "bluetooth-active-symbolic" : "bluetooth-disabled-symbolic"
        settingsLabel: root.settingsExpanded ? "Hide Bluetooth settings" : "Bluetooth settings"
        actionLabel: "Bluetooth"
        actionToggle: true
        actionChecked: root.status.powered
        actionEnabled: root.status.available && !root.status.radioBlocked && !root.bluetoothService.busy
        onActivated: root.bluetoothService.setPower(!root.status.powered)
        settingsActive: root.settingsExpanded
        onSettingsActivated: root.settingsExpanded = !root.settingsExpanded
        expanded: root.settingsExpanded
        expandedContent: Column {
            width: parent.width; spacing: root.theme.tight
            SectionLabel { text: "Computer name" }
            SettingsTextField {
                id: adapterName
                objectName: "bluetoothComputerName"
                theme: root.theme; width: parent.width
                text: root.status.name || ""
                maximumLength: 248
                enabled: root.status.available
                Accessible.name: "Bluetooth computer name"
                onTextEdited: root.nameEdited = true
                onEditingFinished: {
                    if (!root.nameEdited || !text.trim()) return;
                    root.nameEdited = false;
                    root.bluetoothService.setName(text.trim());
                }
            }
            Hint { visible: root.nameEdited && !adapterName.text.trim(); text: "Enter a computer name."; color: root.theme.error }
            Flow {
                width: parent.width; spacing: root.theme.tight
                StatusButton {
                    theme: root.theme; width: 180 * root.theme.uiScale
                    label: "Use computer name"; actionService: root.bluetoothService
                    enabled: root.status.available && !root.bluetoothService.busy
                    onActivated: root.bluetoothService.resetName()
                }
            }
            SettingsSwitch {
                width: parent.width; theme: root.theme
                text: "Visible to nearby devices"
                checked: root.status.discoverable === true
                enabled: root.status.powered && !root.bluetoothService.busy
                onClicked: root.bluetoothService.setDiscoverable(!root.status.discoverable)
            }
            Hint { visible: root.status.discoverable === true; text: "Nearby devices can find this computer." }
        }
    }

    Hint {
        visible: !!root.bluetoothService.lastError
        text: root.bluetoothService.lastError || ""
        color: root.theme.error
    }
    Hint { visible: !!root.bluetoothService.notice; text: root.bluetoothService.notice || "" }
    Column {
        width: parent.width; spacing: root.theme.tight
        visible: root.pairing
        SectionLabel { text: "Pair with " + (root.bluetoothService.pairingName || "device") }
        Hint {
            text: root.prompt.kind === "confirm" ? "Does this code match the one shown on your device?"
                : root.prompt.kind === "display" ? "Enter this code on your device, then press Enter on that device."
                : root.prompt.kind === "pin" ? "Enter the PIN shown on your device or in its instructions."
                : root.prompt.kind === "passkey" ? "Enter the six-digit code shown on your device."
                : root.prompt.kind === "authorize" ? "Allow this device to pair with your computer?"
                : "Keep the device nearby and in pairing mode. Waiting for it to respond…"
        }
        Hint { visible: !!root.prompt.value; text: root.prompt.value; font.pixelSize: root.theme.titleText }
        SettingsTextField {
            id: pairingCode
            objectName: "bluetoothPairingCode"
            theme: root.theme; width: parent.width
            visible: root.prompt.kind === "pin" || root.prompt.kind === "passkey"
            maximumLength: root.prompt.kind === "passkey" ? 6 : 16
            Accessible.name: root.prompt.kind === "pin" ? "Pairing PIN" : "Pairing code"
            onAccepted: confirmPair.trigger()
        }
        Flow {
            width: parent.width; spacing: root.theme.tight
            StatusButton {
                id: cancelPair
                theme: root.theme; width: 110 * root.theme.uiScale
                label: "Cancel"
                onActivated: root.bluetoothService.cancelPairing()
            }
            StatusButton {
                id: confirmPair
                objectName: "bluetoothConfirmPair"
                theme: root.theme; width: 150 * root.theme.uiScale
                visible: ["pin", "passkey", "confirm", "authorize"].includes(root.prompt.kind)
                label: root.prompt.kind === "confirm" ? "Codes match" : "Pair"
                suggested: true
                enabled: !pairingCode.visible || (root.prompt.kind === "passkey" ? /^[0-9]{1,6}$/.test(pairingCode.text) : pairingCode.text.length > 0)
                onActivated: root.bluetoothService.respondPairing(true, pairingCode.text)
            }
        }
    }
    SectionLabel { text: "Your devices"; visible: root.knownDevices.length > 0 }
    EmptyState {
        visible: root.status.powered && root.knownDevices.length === 0
        title: "No paired devices yet"
        subtitle: "Put your device in pairing mode, then search below."
        iconName: "bluetooth-disabled-symbolic"
    }
    Repeater { model: root.knownDevices; delegate: Device { } }
    SectionLabel { text: "Nearby devices"; visible: root.status.powered }
    StatusButton {
        objectName: "bluetoothScan"
        visible: root.status.powered
        width: parent.width; theme: root.theme
        label: root.bluetoothService.scanning === true ? "Stop searching" : "Search for devices"
        enabled: root.status.powered && !root.bluetoothService.busy
        onActivated: root.bluetoothService.scanning === true ? root.bluetoothService.stopScan() : root.bluetoothService.startScan()
    }
    Hint { visible: root.status.powered; text: root.bluetoothService.scanning === true ? "Searching… Keep your device nearby and in pairing mode." : "Put your device in pairing mode, then search." }
    Repeater { model: root.status.powered ? root.nearbyDevices : []; delegate: Device { } }
    component SectionLabel: Text {
        font.family: root.theme.fontFamily
        color: root.theme.secondaryText
        font.pixelSize: root.theme.smallText
        font.weight: Font.DemiBold
        topPadding: root.theme.tight
    }
    component EmptyState: DetailCard { width: parent.width; theme: root.theme }
    component Hint: Text {
        width: parent.width; wrapMode: Text.Wrap; textFormat: Text.PlainText
        color: root.theme.secondaryText
        font.family: root.theme.fontFamily; font.pixelSize: root.theme.smallText
    }
    component Device: Column {
        id: deviceRow
        required property var modelData
        width: parent.width; spacing: root.theme.tight
        DetailCard {
            objectName: "bluetoothDeviceCard"
            width: parent.width; theme: root.theme
            title: deviceRow.modelData.name
            subtitle: deviceRow.modelData.battery ? "Battery · " + deviceRow.modelData.battery : ""
            badge: deviceRow.modelData.blocked ? "Blocked" : deviceRow.modelData.connected ? "Connected" : deviceRow.modelData.paired ? "Saved" : "Available to pair"
            highlighted: deviceRow.modelData.connected
            iconName: "bluetooth-active-symbolic"
            actionLabel: deviceRow.modelData.connected ? "Disconnect" : deviceRow.modelData.paired ? "Connect" : "Pair"
            actionEnabled: root.status.powered && !root.bluetoothService.busy && !deviceRow.modelData.blocked
            actionService: root.bluetoothService
            actionKey: "device:" + deviceRow.modelData.address
            onActivated: deviceRow.modelData.paired || deviceRow.modelData.connected
                ? root.bluetoothService.setConnected(deviceRow.modelData.address, !deviceRow.modelData.connected)
                : root.bluetoothService.pairDevice(deviceRow.modelData.address)
            settingsLabel: "Device settings for " + deviceRow.modelData.name
            settingsActive: root.expandedDevice === deviceRow.modelData.address
            onSettingsActivated: {
                root.expandedDevice = settingsActive ? "" : deviceRow.modelData.address;
                root.forgetAddress = "";
            }
            expanded: root.expandedDevice === deviceRow.modelData.address
            expandedContent: Column {
                width: parent.width; spacing: root.theme.tight
                Hint { text: deviceRow.modelData.address }
                SettingsSwitch {
                    objectName: "bluetoothAutoConnect"
                    width: parent.width; theme: root.theme
                    text: "Allow automatic connections"
                    visible: deviceRow.modelData.paired
                    checked: deviceRow.modelData.trusted === true
                    enabled: !root.bluetoothService.busy
                    onClicked: root.bluetoothService.setTrusted(deviceRow.modelData.address, !deviceRow.modelData.trusted)
                }
                Hint { visible: deviceRow.modelData.paired; text: "Lets this device reconnect without asking. Block device prevents all connections." }
                SettingsSwitch {
                    width: parent.width; theme: root.theme
                    text: "Block device"
                    checked: deviceRow.modelData.blocked === true
                    enabled: !root.bluetoothService.busy
                    onClicked: root.bluetoothService.setBlocked(deviceRow.modelData.address, !deviceRow.modelData.blocked)
                }
                StatusButton {
                    theme: root.theme; width: parent.width
                    label: "Forget device…"; destructive: true; quietDestructive: true
                    enabled: !root.bluetoothService.busy
                    visible: root.forgetAddress !== deviceRow.modelData.address
                    onActivated: {
                        root.forgetName = deviceRow.modelData.name;
                        root.forgetAddress = deviceRow.modelData.address;
                        cancelForget.forceActiveFocus();
                    }
                }
                Column {
                    width: parent.width; spacing: root.theme.tight
                    visible: root.forgetAddress === deviceRow.modelData.address
                    Hint { text: "Forget “" + root.forgetName + "”? You will need to pair it again to reconnect." }
                    Flow {
                        width: parent.width; spacing: root.theme.tight
                        StatusButton {
                            id: cancelForget
                            theme: root.theme; width: 100 * root.theme.uiScale; label: "Cancel"
                            enabled: !root.bluetoothService.busy
                            onActivated: root.forgetAddress = ""
                        }
                        StatusButton {
                            theme: root.theme; width: 150 * root.theme.uiScale; label: "Forget device"; destructive: true
                            actionService: root.bluetoothService
                            enabled: !root.bluetoothService.busy
                            onActivated: { root.bluetoothService.forget(root.forgetAddress); root.forgetAddress = ""; }
                        }
                    }
                }
            }
        }

    }
}
