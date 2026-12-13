pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell.Services.Pipewire

Item {
    id: root
    readonly property string uiStateKey: "AudioPage"
    readonly property var uiStateFields: ["showDisabledDevices"]
    enum View { Output, Input, Applications }
    property bool embedded: false
    required property var theme
    required property var audioService
    required property real viewportHeight
    implicitHeight: viewportHeight
    readonly property bool wideNavigation: !embedded && navigation.vertical
    property int currentTab: 0
    property bool showDisabledDevices: false
    readonly property bool viewing: visible && (!root.Window.window || root.Window.window.visible)
    readonly property var applicationGroups: viewing && audioService.ready && currentTab === 2
        ? audioService.groupApplications(audioService.streams) : []
    readonly property var nodes: !audioService.ready ? [] : currentTab === 0 ? audioService.outputs
        : currentTab === 1 ? audioService.inputs : []
    readonly property var inactiveDevices: audioService.ready && currentTab !== 2 ? audioService.inactiveCards(currentTab === 0) : []
    function stopTests() {
        if (typeof audioService.stopMicrophoneTest === "function") audioService.stopMicrophoneTest();
        if (typeof audioService.stopOutputTest === "function") audioService.stopOutputTest();
    }
    onViewingChanged: if (!viewing) stopTests()
    Component.onDestruction: stopTests()
    onCurrentTabChanged: { list.contentY = 0; showDisabledDevices = false; stopTests(); }

    PwObjectTracker {
        objects: root.viewing && root.audioService.ready ? root.audioService.nodesForTab(root.currentTab) : []
    }

    SettingsSidebar {
        id: navigation
        visible: !root.embedded
        objectName: "audioNavigation"
        theme: root.theme
        labels: ["Output", "Input", "Applications"]
        itemNames: []
        breakpoint: root.theme.settingsSidebarBreakpoint
        currentIndex: root.currentTab
        onActivated: index => { root.currentTab = index; }
    }
    Item {
        id: content
        anchors {
            top: root.embedded || root.wideNavigation ? parent.top : navigation.bottom
            topMargin: root.embedded || root.wideNavigation ? 0 : root.theme.normal
            left: root.wideNavigation ? navigation.right : parent.left
            leftMargin: root.wideNavigation ? root.theme.section : 0
            right: parent.right
            bottom: parent.bottom
        }
        Text {
            id: hint
            objectName: "audioViewHint"
            anchors { top: parent.top; left: parent.left; right: parent.right }
            text: !root.audioService.ready ? "Audio is unavailable. Controls will return when it reconnects."
                : root.currentTab === 0 ? "Choose where sound plays."
                : root.currentTab === 1 ? "Choose your microphone and adjust its level."
                : "Adjust volume for each app playing or recording audio."
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.smallText
            color: root.theme.secondaryText
            wrapMode: Text.Wrap
        }
        Flickable {
            id: list
            objectName: "audioDeviceList"
            anchors { top: hint.bottom; topMargin: root.theme.normal; bottom: parent.bottom; left: parent.left; right: parent.right }
            clip: true
            contentHeight: devices.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ShellScrollBar { theme: root.theme }
            Column {
                id: devices
                width: list.width - (list.contentHeight > list.height ? 12 : 0)
                spacing: root.theme.tight
                DetailCard {
                    width: parent.width
                    theme: root.theme
                    visible: root.audioService.ready && !root.nodes.length && !root.inactiveDevices.length && (root.currentTab !== 2 || !root.applicationGroups.length)
                    title: root.currentTab === 2 ? "No active applications" : root.currentTab === 1 ? "No input devices" : "No output devices"
                    subtitle: root.currentTab === 2 ? "Start playback or recording in an app to see its volume controls."
                        : root.currentTab === 1 ? "Connect a microphone to get started." : "Connect speakers or headphones to get started."
                }
                Repeater {
                    model: root.nodes
                    Rectangle {
                        id: deviceCard
                        required property var modelData
                        readonly property bool usable: !!modelData && modelData.ready && !!modelData.audio
                        readonly property bool selected: !!modelData && (modelData === root.audioService.sink || modelData === root.audioService.source)
                        readonly property string deviceName: modelData ? root.audioService.deviceName(modelData) : "Audio device"
                        width: devices.width
                        implicitHeight: body.implicitHeight + 2 * root.theme.normal
                        height: implicitHeight
                        radius: root.theme.cardRadius
                        color: root.theme.card
                        border.color: selected ? root.theme.popoverBorder : root.theme.border
                        Column {
                            id: body
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.theme.normal }
                            spacing: root.theme.tight
                            Row {
                                width: parent.width
                                spacing: root.theme.normal
                                Column {
                                    width: parent.width - (select.visible ? select.width + parent.spacing : 0)
                                    spacing: 3
                                    Text {
                                        id: deviceLabel
                                        width: parent.width
                                        text: deviceCard.deviceName
                                        textFormat: Text.PlainText
                                        font.family: root.theme.fontFamily
                                        font.pixelSize: root.theme.bodyText
                                        font.weight: Font.DemiBold
                                        color: root.theme.text
                                        elide: Text.ElideRight
                                        ToolTip.visible: nameHover.hovered && deviceLabel.truncated
                                        ToolTip.text: deviceLabel.text
                                        HoverHandler { id: nameHover }
                                    }
                                    Text {
                                        width: parent.width
                                        text: !deviceCard.usable ? "Unavailable" : deviceCard.selected ? "Default device"
                                            : deviceCard.modelData && deviceCard.modelData.isStream ? "Application stream" : "Available"
                                        font.family: root.theme.fontFamily
                                        font.pixelSize: root.theme.smallText
                                        color: deviceCard.selected ? root.theme.success : root.theme.mutedText
                                    }
                                }
                                StatusButton {
                                    id: select
                                    objectName: "audioDeviceSelection"
                                    width: 100 * root.theme.uiScale
                                    theme: root.theme
                                    visible: !!deviceCard.modelData && !deviceCard.modelData.isStream
                                    label: deviceCard.selected ? "Selected" : "Use device"
                                    detail: label + " · " + deviceCard.deviceName
                                    enabled: deviceCard.usable && !deviceCard.selected
                                    onActivated: { root.stopTests(); root.audioService.select(deviceCard.modelData); }
                                }
                            }
                            AudioVolumeControl {
                                visible: deviceCard.selected
                                width: parent.width
                                theme: root.theme
                                node: deviceCard.modelData
                                deviceName: deviceCard.deviceName
                            }
                            StatusButton {
                                objectName: "audioOutputTest"
                                width: parent.width; theme: root.theme
                                visible: root.currentTab === 0
                                readonly property bool testing: !!root.audioService.outputTesting && root.audioService.outputTestNode === deviceCard.modelData
                                enabled: deviceCard.usable && (testing || !root.audioService.busy) && typeof root.audioService.startOutputTest === "function"
                                label: testing ? "Stop test sound" : "Test sound"
                                detail: label + " · " + deviceCard.deviceName
                                active: testing
                                onActivated: testing ? root.audioService.stopOutputTest() : root.audioService.startOutputTest(deviceCard.modelData)
                            }
                            SettingsDescription {
                                theme: root.theme
                                visible: root.currentTab === 0 && !!text
                                text: root.audioService.outputTestNode === deviceCard.modelData ? root.audioService.outputTestError || "" : ""
                                color: root.theme.error
                            }
                            StatusButton {
                                objectName: "audioMicrophoneTest"
                                width: parent.width; theme: root.theme
                                visible: root.currentTab === 1 && deviceCard.selected
                                enabled: deviceCard.usable && typeof root.audioService.startMicrophoneTest === "function"
                                readonly property bool testing: root.audioService.microphoneTestNode === deviceCard.modelData
                                label: testing ? "Stop microphone test" : "Test microphone"
                                active: testing
                                onActivated: testing ? root.audioService.stopMicrophoneTest() : root.audioService.startMicrophoneTest(deviceCard.modelData)
                            }
                            Column {
                                width: parent.width; spacing: root.theme.tight
                                visible: root.currentTab === 1 && root.audioService.microphoneTestNode === deviceCard.modelData
                                SettingsDescription { theme: root.theme; text: "Speak to check the input level. Audio is not saved." }
                                Rectangle {
                                    width: parent.width; height: 8 * root.theme.uiScale; radius: height / 2
                                    color: root.theme.popoverBorder
                                    Accessible.role: Accessible.ProgressBar
                                    Accessible.name: "Microphone input level " + Math.round((root.audioService.microphoneLevel || 0) * 100) + "%"
                                    Rectangle {
                                        height: parent.height; radius: parent.radius
                                        width: parent.width * Math.max(0, Math.min(1, root.audioService.microphoneLevel || 0))
                                        color: root.theme.accent
                                    }
                                }
                            }
                            AudioDeviceSettings {
                                width: parent.width
                                visible: deviceCard.selected && !!deviceCard.modelData && !deviceCard.modelData.isStream
                                theme: root.theme
                                audioService: root.audioService
                                device: deviceCard.modelData
                                card: root.audioService.cardFor(deviceCard.modelData)
                            }
                        }
                    }
                }
                Repeater {
                    model: root.applicationGroups
                    AudioApplicationCard {
                        required property var modelData
                        width: devices.width
                        theme: root.theme
                        audioService: root.audioService
                        group: modelData
                    }
                }
                StatusButton {
                    objectName: "audioDisabledDevices"
                    width: parent.width
                    theme: root.theme
                    visible: root.inactiveDevices.length > 0
                    label: (root.showDisabledDevices ? "Hide" : "Show") + " disabled devices (" + root.inactiveDevices.length + ")"
                    stateMark: root.showDisabledDevices ? "−" : "+"
                    onActivated: root.showDisabledDevices = !root.showDisabledDevices
                }
                Repeater {
                    model: root.showDisabledDevices ? root.inactiveDevices : []
                    Rectangle {
                        id: inactive
                        required property var modelData
                        width: devices.width
                        height: inactiveBody.implicitHeight + 2 * root.theme.normal
                        radius: root.theme.cardRadius
                        color: root.theme.card
                        border.color: root.theme.border
                        Column {
                            id: inactiveBody
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.theme.normal }
                            spacing: root.theme.tight
                            Text {
                                width: parent.width
                                text: root.audioService.deviceName(inactive.modelData)
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                font.family: root.theme.fontFamily
                                font.pixelSize: root.theme.bodyText
                                font.weight: Font.DemiBold
                                color: root.theme.text
                            }
                            Text {
                                width: parent.width
                                text: inactive.modelData.activeProfile === "off" ? "Disabled" : "No active " + (root.currentTab === 0 ? "output" : "input") + " in this profile"
                                wrapMode: Text.Wrap
                                font.family: root.theme.fontFamily
                                font.pixelSize: root.theme.smallText
                                color: root.theme.mutedText
                            }
                            AudioDeviceSettings {
                                width: parent.width
                                theme: root.theme
                                audioService: root.audioService
                                device: inactive.modelData
                                card: inactive.modelData
                            }
                        }
                    }
                }
                Text {
                    width: parent.width
                    visible: !!root.audioService.lastError
                    text: root.audioService.lastError
                    wrapMode: Text.Wrap
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    color: root.theme.error
                }
            }
        }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = root.Window.window.activeFocusItem;
            if (!item) return;
            let ancestor = item;
            while (ancestor && ancestor !== devices) ancestor = ancestor.parent;
            if (!ancestor) return;
            const point = item.mapToItem(devices, 0, 0);
            if (point.y < list.contentY) list.contentY = Math.max(0, point.y);
            else if (point.y + item.height > list.contentY + list.height)
                list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, point.y + item.height - list.height));
        }
    }
}
