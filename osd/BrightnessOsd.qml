import "../launcher"
import QtQuick
import Quickshell
PanelWindow {
    id: root
    required property var theme
    required property var service
    property string output: ""
    property int percent: 0
    property bool showing: false
    screen: Quickshell.screens.find(s => s.name === output) || null
    FadeVisibility { id: visibilityState; theme: root.theme; shown: root.showing && !!root.screen }
    visible: visibilityState.presenting
    anchors { bottom: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    focusable: false
    mask: Region {}
    color: "transparent"
    implicitWidth: indicator.implicitWidth + theme.section
    implicitHeight: indicator.implicitHeight + theme.section
    Connections { target: root.service; function onChanged(output, percent) { root.output = output; root.percent = percent; root.showing = true; hide.restart(); } }
    Timer { id: hide; interval: 1600; onTriggered: root.showing = false }
    LevelIndicator {
        id: indicator
        theme: root.theme
        iconName: "video-display-symbolic"
        label: root.output ? "Brightness · " + root.output : "Brightness"
        percent: root.percent
        opacity: visibilityState.opacity
        anchors.fill: parent
        anchors.bottomMargin: root.theme.section
        anchors.rightMargin: root.theme.section
    }
}
