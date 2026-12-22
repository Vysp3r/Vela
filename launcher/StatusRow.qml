pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Services.SystemTray

Item {
    id: root
    required property var audioService

    property var powerService: null
    property var emailService: null
    required property var theme
    required property var appState
    required property var trayService
    required property var networkService
    required property var bluetoothService
    required property var displayService
    required property var vpnService
    required property var systemActions
    signal refocus()
    signal nativeMenuRequested(var item, point position)
    signal pageRequested(string page, var source)
    function openPage(page, source) {
        pageRequested(page, source);
        appState.activePopover = page;
    }
    signal focusAppsRequested()
    function focusFirstControl() {
        const tray = trayItems.itemAt(0);
        if (tray) { tray.forceActiveFocus(); return; }
        if (email.item) { (email.item as Item).forceActiveFocus(); return; }
        for (let index = 0; index < fixedButtons.count; index++) {
            const button = fixedButtons.itemAt(index) as DeviceButton;
            if (button && button.availableInRow && button.enabled) { button.forceActiveFocus(); return; }
        }
        if (batteryStatus.present) batteryStatus.forceActiveFocus();
        else settingsButton.forceActiveFocus();
    }
    function runAction(name) {
        if (!systemActions.run(name)) return;
        appState.activePopover = "";
        appState.launcherOpen = false;
    }
    component DeviceButton: StatusButton { property bool availableInRow: false }
    height: divider.height + controls.height + theme.normal

    Connections {
        target: root.appState
        function onActivePopoverChanged() {
            if (root.appState.activePopover === "Network") root.networkService.refresh();
            if (root.appState.activePopover === "Bluetooth") root.bluetoothService.refresh();
            if (root.appState.activePopover === "Display") root.displayService.refresh();
        }
    }
    Rectangle { id: divider; anchors.top: parent.top; width: parent.width; height: 1; color: root.theme.border }
    Row {
        id: controls
        anchors.bottom: parent.bottom
        width: parent.width
        height: root.theme.controlHeight
        spacing: root.theme.normal
        Row {
            id: contextual
            spacing: root.theme.normal
            Flickable {
                id: trayStrip
                objectName: "reorderableTrayStrip"
                property int insertion: -1
                property int draggingIndex: -1
                property real pointerX: 0
                function position(point) {
                    pointerX=point.x;
                    insertion = point.x >= 0 && point.x < width && point.y >= 0 && point.y < height
                        ? Math.min(trayItems.count-1, Math.max(0, Math.floor((point.x+contentX)/(root.theme.controlHeight+root.theme.tight)))) : -1;
                }
                Timer {
                    interval: 60; repeat: true; running: trayStrip.draggingIndex >= 0 && trayStrip.insertion >= 0
                    onTriggered: {
                        if(trayStrip.pointerX < root.theme.section) trayStrip.contentX=Math.max(0,trayStrip.contentX-root.theme.section);
                        else if(trayStrip.pointerX > trayStrip.width-root.theme.section) trayStrip.contentX=Math.min(Math.max(0,trayStrip.contentWidth-trayStrip.width),trayStrip.contentX+root.theme.section);
                        trayStrip.position(Qt.point(trayStrip.pointerX, trayStrip.height/2));
                    }
                }
                visible: root.trayService.items.length > 0
                width: visible ? Math.min(trayIconsRow.implicitWidth,
                    Math.max(0, controls.width - fixed.width - 2 * controls.spacing)) : 0
                height: root.theme.controlHeight
                contentWidth: trayIconsRow.implicitWidth
                contentHeight: height
                clip: true
                interactive: contentWidth > width
                boundsBehavior: Flickable.StopAtBounds
                Row {
                    id: trayIconsRow
                    spacing: root.theme.tight
                    Repeater {
                        id: trayItems
                        model: root.trayService.items
                        delegate: Rectangle {
                            id: trayItem
                            required property var modelData
                            required property int index
                            objectName: "trayItem" + index
                            opacity: trayStrip.draggingIndex === index ? 0.55 : 1
                            Rectangle {
                                visible: trayStrip.insertion === trayItem.index && trayStrip.draggingIndex >= 0
                                anchors { top: parent.top; bottom: parent.bottom }
                                x: trayStrip.draggingIndex < trayItem.index ? parent.width-2 : 0
                                width: 2; radius: 1; color: root.theme.accent
                            }
                            width: root.theme.controlHeight
                            height: root.theme.controlHeight
                            radius: root.theme.controlRadius
                            color: trayMouse.pressed ? root.theme.pressedOverlay
                                : trayMouse.containsMouse || activeFocus ? root.theme.hoverOverlay : root.theme.popover
                            border.color: activeFocus ? root.theme.accent : "transparent"
                            border.width: root.theme.focusWidth
                            Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.title || modelData.id || "Background app"
                            Accessible.onPressAction: activate()
                            onActiveFocusChanged: if (activeFocus) {
                                const point = mapToItem(trayIconsRow, 0, 0);
                                trayStrip.contentX = Math.max(0, Math.min(trayStrip.contentWidth - trayStrip.width,
                                    point.x < trayStrip.contentX ? point.x : Math.max(trayStrip.contentX, point.x + width - trayStrip.width)));
                            }
                            Keys.onMenuPressed: openMenu()
                            activeFocusOnTab: true
                            function openMenu(mouse) {
                                if (modelData.hasMenu) {
                                    if (modelData.menu) trayMenu.open();
                                    return;
                                }
                                // XWayland can route Escape once the pointer enters the popup.
                                // Use the actual click, keeping the icon anchor for keyboard use.
                                const position = mouse ? mapToGlobal(mouse.x, mouse.y) : mapToGlobal(width / 2, height);
                                root.nativeMenuRequested(modelData, position);
                            }
                            function activate(mouse) {
                                if (modelData.onlyMenu) openMenu(mouse);
                                else modelData.activate();
                            }
                            Keys.onUpPressed: root.focusAppsRequested()
                            Keys.onLeftPressed: nextItemInFocusChain(false).forceActiveFocus()
                            Keys.onRightPressed: nextItemInFocusChain(true).forceActiveFocus()
                            Keys.onReturnPressed: activate()
                            Keys.onEnterPressed: activate()
                            Keys.onSpacePressed: activate()
                            onEnabledChanged: if (!enabled) trayMenu.close()
                            onVisibleChanged: if (!visible) trayMenu.close()
                            TrayMenu { id: trayMenu; objectName: "trayMenu"; theme: root.theme; handle: trayItem.modelData.menu }
                            Image {
                                anchors.centerIn: parent
                                width: 22
                                height: 22
                                source: trayItem.modelData.icon
                                fillMode: Image.PreserveAspectFit
                            }
                            Rectangle {
                                visible: trayItem.modelData.status === Status.NeedsAttention
                                anchors { right: parent.right; top: parent.top; margins: 3 }
                                width: 6
                                height: 6
                                radius: 3
                                color: root.theme.accent
                            }
                            MouseArea {
                                id: trayMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                                property real pressX: 0
                                property real pressY: 0
                                property bool completedDrag: false
                                preventStealing: true
                                onPressed: mouse => { pressX=mouse.x;pressY=mouse.y;completedDrag=false; }
                                onPositionChanged: mouse => {
                                    if(!(pressedButtons & Qt.LeftButton)) return;
                                    if(!completedDrag && Math.hypot(mouse.x-pressX,mouse.y-pressY) >= root.theme.dragThreshold) { completedDrag=true;trayStrip.draggingIndex=trayItem.index; }
                                    if(completedDrag) trayStrip.position(mapToItem(trayStrip,mouse.x,mouse.y));
                                }
                                onReleased: mouse => {
                                    if(completedDrag && trayStrip.insertion >= 0 && typeof root.trayService.move === "function") root.trayService.move(trayItem.index,trayStrip.insertion);
                                    trayStrip.draggingIndex=-1;trayStrip.insertion=-1;
                                }
                                onCanceled: {completedDrag=true;trayStrip.draggingIndex=-1;trayStrip.insertion=-1;}
                                onClicked: mouse => {
                                    if(completedDrag) return;
                                    trayItem.forceActiveFocus();
                                    if (mouse.button === Qt.RightButton) trayItem.openMenu(mouse);
                                    else if(mouse.button === Qt.MiddleButton) trayItem.modelData.secondaryActivate();
                                    else trayItem.activate(mouse);
                                }
                            }
                            ShellToolTip {
                                theme: root.theme
                                visible: !trayMenu.visible && trayStrip.draggingIndex < 0 && (trayMouse.containsMouse || trayItem.activeFocus)
                                text: root.trayService.menuError && root.trayService.menuErrorId === trayItem.modelData.id
                                    ? root.trayService.menuError
                                    : trayItem.modelData.title || trayItem.modelData.tooltipTitle || trayItem.modelData.id || "Background app"
                            }
                        }
                    }
                }
            }

        }
        Item {
            width: Math.max(0, controls.width - contextual.width - fixed.width - 2 * controls.spacing)
            height: 1
        }
        Row {
            id: fixed
            objectName: "fixedSystemButtons"
            Loader {
                id: email
                active: !!root.emailService?.panelVisible
                visible: active
                sourceComponent: EmailButton {
                    theme: root.theme
                    service: root.emailService
                    appState: root.appState
                    navigateUp: () => root.focusAppsRequested()
                }
            }
            spacing: root.theme.tight
            Repeater {
                id: fixedButtons
                model: ["Network", "Bluetooth", "Audio"]
                DeviceButton {
                    navigateUp: () => root.focusAppsRequested()
                    id: systemButton
                    required property string modelData
                    theme: root.theme
                    label: modelData
                    availableInRow: modelData === "Network" ? (root.networkService.connected.length > 0 || root.networkService.status.devices.some(d => d.type !== "loopback"))
                        : modelData === "Bluetooth" ? root.bluetoothService.status.available
                        : !!root.audioService.sink || !!root.audioService.source || (root.audioService.outputs || []).length > 0 || (root.audioService.inputs || []).length > 0
                    visible: availableInRow
                    activeFocusOnTab: enabled && availableInRow
                    onAvailableInRowChanged: if (!availableInRow && activeFocus) root.focusFirstControl()
                    objectName: "status" + modelData + "Button"
                    readonly property var service: modelData === "Network" ? root.networkService : modelData === "Bluetooth" ? root.bluetoothService : root.audioService
                    readonly property string statusText: modelData === "Network" ? (root.networkService.status.devices.length ? root.networkService.summary : "No network devices available") + (root.vpnService.connected ? " · VPN connected" : "")
                        : modelData === "Bluetooth" ? (!root.bluetoothService.status.available ? "Unavailable"
                            : root.bluetoothService.status.radioBlocked ? "Blocked by the system"
                            : !root.bluetoothService.status.powered ? "Off"
                            : root.bluetoothService.status.devices.filter(d => d.connected).map(d => d.name).join(", ") || "No connected devices")
                        : root.audioService.summary
                    detail: label + (service.busy ? " · " + (service.actionBusyText || "Working…") : service.lastError ? " · Error: " + service.lastError : statusText ? " · " + statusText : "")
                    readonly property var outputAudio: root.audioService.sink ? root.audioService.sink.audio : null
                    iconName: {
                        if (modelData === "Network") {
                            if (root.vpnService.connected) return "network-vpn-symbolic";
                            if (root.networkService.connected.some(d => d.type === "ethernet"))
                                return "network-wired-symbolic";
                            if (root.networkService.connected.some(d => d.type === "wifi"))
                                return "network-wireless-symbolic";
                            if (root.networkService.connected.length) return "network-wired-symbolic";
                            if (root.networkService.status.wifi)
                                return root.networkService.status.wifiEnabled ? "network-wireless-offline-symbolic" : "network-wireless-disabled-symbolic";
                            return "network-wired-disconnected-symbolic";
                        }
                        if (modelData === "Bluetooth")
                            return root.bluetoothService.status.available && root.bluetoothService.status.powered
                                ? "bluetooth-active-symbolic" : "bluetooth-disabled-symbolic";
                        if (modelData === "Audio") {
                            const ready = root.audioService.ready && !!outputAudio;
                            return root.theme.volumeIcon(ready ? outputAudio.volume : 0, ready && outputAudio.muted);
                        }
                        return "audio-volume-muted-symbolic";
                    }
                    width: root.theme.controlHeight
                    stateMark: modelData === "Network" && root.vpnService.connected ? "•" : ""
                    active: root.appState.activePopover === modelData
                    onActivated: {
                        root.openPage(root.appState.activePopover === modelData ? "" : modelData, systemButton);
                        root.refocus();
                    }
                }
            }
            StatusButton {
                id: batteryStatus
                objectName: "statusBatteryButton"
                theme: root.theme
                readonly property var batteries: root.powerService ? root.powerService.batteryDevices : []
                readonly property bool present: batteries.length > 0
                readonly property int percentage: present ? root.powerService.percent(batteries[0]) : -1
                visible: present
                activeFocusOnTab: enabled && present
                onPresentChanged: if (!present && activeFocus) root.focusFirstControl()
                width: root.theme.controlHeight
                label: percentage >= 0 ? percentage + "%" : "Battery"
                showLabel: false
                detail: batteries.map(device => (device.model || "Battery / UPS") + " · " + root.powerService.summary(device)).join("\n")
                Accessible.name: "Battery · " + label
                navigateUp: () => root.focusAppsRequested()
                onActivated: root.openPage("Battery", batteryStatus)
                Item {
                    id: batteryGlyph
                    anchors.centerIn: parent
                    width: root.theme.iconSize
                    height: Math.round(width * 0.6)
                    readonly property int stroke: Math.max(1, Math.round(root.theme.uiScale))
                    readonly property color ink: batteryStatus.foreground

                    Rectangle {
                        id: batteryOutline
                        width: parent.width - 2 * batteryGlyph.stroke
                        height: parent.height
                        radius: 2 * batteryGlyph.stroke
                        color: "transparent"
                        border.width: batteryGlyph.stroke
                        border.color: batteryGlyph.ink
                        Item {
                            anchors.fill: parent
                            anchors.margins: 2 * batteryGlyph.stroke
                            Rectangle {
                                objectName: "statusBatteryFill"
                                width: parent.width * Math.max(0, batteryStatus.percentage) / 100
                                height: parent.height
                                radius: batteryGlyph.stroke
                                color: batteryStatus.percentage <= 15 ? root.theme.error : batteryGlyph.ink
                            }
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: batteryStatus.percentage < 0
                            text: "?"
                            color: batteryGlyph.ink
                            font.family: root.theme.fontFamily
                            font.pixelSize: batteryGlyph.height - 2 * batteryGlyph.stroke
                            Accessible.ignored: true
                        }
                    }
                    Rectangle {
                        anchors.left: batteryOutline.right
                        anchors.verticalCenter: batteryOutline.verticalCenter
                        width: 2 * batteryGlyph.stroke
                        height: Math.round(batteryGlyph.height / 2)
                        radius: batteryGlyph.stroke
                        color: batteryGlyph.ink
                    }
                }
            }

            StatusButton {
                id: settingsButton
                objectName: "shellSettingsButton"
                navigateUp: () => root.focusAppsRequested()
                width: root.theme.controlHeight
                theme: root.theme
                label: "Settings"
                iconName: "emblem-system-symbolic"
                active: root.appState.activePopover === "Settings"
                onActivated: root.openPage(active ? "" : "Settings", settingsButton)
            }
            StatusButton {
                navigateUp: () => root.focusAppsRequested()
                width: root.theme.controlHeight
                theme: root.theme
                id: powerButton
                objectName: "statusPowerButton"
                label: "Power"
                iconName: "system-shutdown-symbolic"
                active: root.appState.activePopover === "Power"
                onActivated: {
                    root.openPage(root.appState.activePopover === "Power" ? "" : "Power", powerButton);
                    root.refocus();
                }
            }
        }
    }
}
