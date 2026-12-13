pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Column {
    id: root
    required property var theme
    required property var service
    property bool pageOpen: visible
    readonly property var profiles: service.capabilities.profiles
    readonly property int activeProfileIndex: profiles.indexOf(service.capabilities.activeProfile)
    readonly property bool applyingProfile: service.actionFeedbackKey === "profile" && service.busy
    readonly property bool checkingControls: service.actionFeedbackKey === "refresh" && service.busy
    objectName: "batteryPage"
    spacing: theme.major
    function checkControls() {
        if (!pageOpen || service.busy) return;
        service.actionFeedbackKey = "refresh";
        service.refresh();
    }
    onPageOpenChanged: if (pageOpen) Qt.callLater(checkControls)
    Component.onCompleted: Qt.callLater(checkControls)

    Component {
        id: powerReading
        Column {
            id: reading
            readonly property var readingLoader: parent
            readonly property var modelData: readingLoader.modelData
            readonly property string fallbackName: readingLoader.fallbackName
            readonly property string deviceName: modelData.model || fallbackName
            readonly property int percentage: root.service.percent(modelData)
            width: parent.width
            spacing: root.theme.tight
            Row {
                width: parent.width
                spacing: root.theme.normal
                Text {
                    width: Math.max(0, parent.width - level.width - parent.spacing)
                    text: reading.deviceName
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    color: root.theme.text
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.bodyText
                    font.weight: Font.DemiBold
                }
                Text {
                    id: level
                    text: reading.percentage >= 0 ? reading.percentage + "%" : "Unknown"
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.bodyText
                    font.weight: Font.DemiBold
                    color: reading.percentage >= 0 && reading.percentage <= 15 ? root.theme.error : root.theme.text
                    Accessible.ignored: reading.percentage >= 0
                }
            }
            ProgressBar {
                id: chargeLevel
                objectName: "powerChargeLevel"
                visible: reading.percentage >= 0
                width: parent.width
                height: root.theme.tight
                padding: 0
                from: 0
                to: 100
                value: Math.max(0, reading.percentage)
                Accessible.name: reading.deviceName + " charge level"
                background: Rectangle {
                    radius: chargeLevel.height / 2
                    color: root.theme.switchTrack
                    border.width: root.theme.highContrast ? 1 : 0
                    border.color: root.theme.border
                }
                contentItem: Item {
                    Rectangle {
                        width: parent.width * chargeLevel.visualPosition
                        height: parent.height
                        radius: height / 2
                        color: reading.percentage <= 15 ? root.theme.error : root.theme.accentBackground
                    }
                }
            }
            SettingsDescription {
                theme: root.theme
                text: root.service.deviceStatus(reading.modelData)
                visible: !!text
            }
            SettingsDescription {
                theme: root.theme
                readonly property real health: reading.modelData.healthPercentage ?? -1
                text: "Battery health " + Math.round(health * 100) + "%"
                visible: !!reading.modelData.healthSupported && health >= 0 && health <= 1
            }
        }
    }

    SettingsGroup {
        theme: root.theme
        objectName: "powerProfiles"
        title: ""
        SettingsRow {
            theme: root.theme
            title: "Power profile"
            subtitle: root.applyingProfile ? root.service.actionBusyText : root.service.capabilities.profileDetail
            visible: root.profiles.length > 0
            SettingsComboBox {
                objectName: "powerProfile"
                width: parent.width
                theme: root.theme
                Accessible.name: "Power profile"
                enabled: !root.service.busy
                model: root.profiles.map(profile => ({
                    "power-saver": "Power Saver",
                    "balanced": "Balanced",
                    "performance": "Performance"
                })[profile] || profile)
                currentIndex: root.activeProfileIndex
                onActivated: index => {
                    // ComboBox selects immediately. Keep the selection tied to the confirmed profile.
                    currentIndex = Qt.binding(() => root.activeProfileIndex);
                    if (index === root.activeProfileIndex || root.service.busy) return;
                    root.service.actionFeedbackKey = "profile";
                    root.service.setProfile(root.profiles[index]);
                }
            }
        }
        SettingsDescription {
            objectName: "powerProfileUnavailable"
            theme: root.theme
            visible: root.profiles.length === 0 && !root.checkingControls && !powerControlsStatus.text
            text: "Power profiles require a compatible power management service, such as power-profiles-daemon."
        }
        SettingsDescription {
            objectName: "powerProfileError"
            theme: root.theme
            visible: !!text
            color: root.theme.error
            text: root.service.actionFeedbackKey === "profile" ? root.service.actionErrorText : ""
        }
    }
    SettingsDescription {
        id: powerControlsStatus
        objectName: "powerControlsStatus"
        theme: root.theme
        visible: !!text
        text: root.checkingControls ? "Checking power controls…"
            : root.service.actionFeedbackKey === "refresh" ? root.service.actionErrorText : ""
        color: root.checkingControls ? root.theme.secondaryText : root.theme.error
    }
    SettingsGroup {
        theme: root.theme
        objectName: "batteryReadings"
        visible: root.service.batteryDevices.length > 0 || root.service.capabilities.batteries.length > 0
        title: "Battery"
        description: root.service.batteryDevices.length
            ? (root.service.onBattery ? "Running on battery power" : "External power connected") : ""
        Repeater {
            model: root.service.batteryDevices
            Loader {
                required property var modelData
                readonly property string fallbackName: "Battery"
                width: parent.width
                sourceComponent: powerReading
            }
        }
        Column {
            objectName: "batteryChargeLimits"
            visible: root.service.capabilities.batteries.length > 0
            width: parent.width
            spacing: root.theme.tight
            Rectangle {
                width: parent.width
                height: 1
                color: root.theme.border
                visible: root.service.batteryDevices.length > 0
            }
            Text {
                width: parent.width
                text: "Charge limits"
                color: root.theme.text
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.bodyText
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
                Accessible.name: text
            }
            SettingsDescription {
                theme: root.theme
                text: root.service.capabilities.chargeDetail
                visible: !!text
            }
            Repeater {
                model: root.service.capabilities.batteries
                Column {
                    id: battery
                    required property var modelData
                    width: parent.width
                    spacing: root.theme.tight
                    SettingsDescription {
                        theme: root.theme
                        visible: !battery.modelData.supported
                        text: battery.modelData.name + " · Charge limits unavailable"
                    }
                    SettingsRow {
                        theme: root.theme
                        visible: battery.modelData.supported
                        title: battery.modelData.name
                        subtitle: {
                            if (!battery.modelData.enabled) return "Full charge allowed";
                            const details = [];
                            if (Number.isFinite(battery.modelData.end)) details.push("Stop at " + battery.modelData.end + "%");
                            if (Number.isFinite(battery.modelData.start)) details.push("Resume below " + battery.modelData.start + "%");
                            return details.length ? details.join(" · ") : "Limits enabled · Your device sets the thresholds";
                        }
                        StatusButton {
                            width: parent.width
                            theme: root.theme
                            objectName: "chargeLimit_" + battery.modelData.path
                            enabled: !root.service.busy
                            detail: root.service.busy ? "Wait for the current power action to finish" : label
                            label: battery.modelData.enabled ? "Allow full charge" : "Enable charge limits"
                            actionService: root.service
                            actionKey: "charge:" + battery.modelData.path
                            onActivated: root.service.setChargeLimit(battery.modelData.path, !battery.modelData.enabled)
                        }
                    }
                }
            }
        }
    }
    SettingsGroup {
        theme: root.theme
        objectName: "upsReadings"
        visible: root.service.upsDevices.length > 0
        title: "UPS"
        Repeater {
            model: root.service.upsDevices
            Loader {
                required property var modelData
                readonly property string fallbackName: "UPS"
                width: parent.width
                sourceComponent: powerReading
            }
        }
    }
}
