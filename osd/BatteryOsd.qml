import QtQuick
import Quickshell
import "../services"
import "../launcher"

PanelWindow {
    id: root
    required property var theme
    required property var service
    signal openBattery()
    property string title: ""
    property string detail: ""
    property bool showing: false
    PopupMonitor { id: popupMonitor }
    screen: popupMonitor.screen
    FadeVisibility { id: visibilityState; theme: root.theme; shown: root.showing }
    visible: visibilityState.presenting
    focusable: false
    mask: Region { item: visibilityState.shown ? card : null }
    aboveWindows: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { bottom: true }
    implicitWidth: 360 * theme.uiScale
    implicitHeight: content.implicitHeight + 3 * theme.section
    Connections {
        target: root.service
        function onLowBattery(title, detail) { root.title = title; root.detail = detail; popupMonitor.select(); root.showing = true; }
    }
    Rectangle {
        id: card
        opacity: visibilityState.opacity
        enabled: visibilityState.shown
        anchors.fill: parent; anchors.bottomMargin: root.theme.section
        radius: root.theme.windowRadius; color: root.theme.popover; border.color: root.theme.popoverBorder
        Column {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.theme.section }
            spacing: root.theme.normal
            SettingsDescription { theme: root.theme; text: root.title + "\n" + root.detail }
            Row {
                width: parent.width; spacing: root.theme.tight
                StatusButton { width: (parent.width-parent.spacing)/2; theme: root.theme; label: "Dismiss"; onActivated: root.showing = false }
                StatusButton { width: (parent.width-parent.spacing)/2; theme: root.theme; label: "Power settings"; onActivated: { root.showing = false; root.openBattery(); } }
            }
        }
    }
}
