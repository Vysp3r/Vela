pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../services"
import "../launcher"

Scope {
    id: root
    required property var theme
    property string errorText: ""
    property bool failed: false
    PopupMonitor { id: monitor }
    function show(error) {
        Quickshell.inhibitReloadPopup();
        popup.active = false;
        errorText = error;
        failed = !!error;
        monitor.select();
        popup.active = true;
    }
    Connections {
        target: Quickshell
        function onReloadCompleted() { root.show("") }
        function onReloadFailed(errorString) { root.show(errorString) }
    }
    LazyLoader {
        id: popup
        PanelWindow {
            screen: monitor.screen
            anchors { top: true; left: true }
            margins { top: 25; left: 25 }
            implicitWidth: Math.min(480, (screen ? screen.width : 530) - 50)
            implicitHeight: content.implicitHeight + 32
            exclusionMode: ExclusionMode.Ignore
            color: "transparent"
            Rectangle {
                anchors.fill: parent
                radius: root.theme.cardRadius
                color: root.theme.window
                border.color: root.failed ? root.theme.error : root.theme.border
                HoverHandler { id: hover }
                Column {
                    id: content
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 16 }
                    spacing: 12
                    Text {
                        font.family: root.theme.fontFamily
                        width: parent.width
                        text: root.failed ? "Quickshell · Reload failed" : "Quickshell · Configuration reloaded"
                        color: root.failed ? root.theme.error : root.theme.text
                        font.pixelSize: root.theme.bodyText
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                    }
                    Flickable {
                        visible: root.failed
                        width: parent.width
                        height: Math.min(200, errorLabel.implicitHeight)
                        contentHeight: errorLabel.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        Text {
                            font.family: root.theme.fontFamily
                            id: errorLabel
                            width: parent.width
                            text: root.errorText
                            textFormat: Text.PlainText
                            color: root.theme.secondaryText
                            font.pixelSize: root.theme.smallText
                            wrapMode: Text.WrapAnywhere
                        }
                    }
                    Row {
                        spacing: 8
                        StatusButton {
                            visible: root.failed
                            width: 108; theme: root.theme; label: "Copy error"
                            onActivated: Quickshell.clipboardText = root.errorText
                        }
                        StatusButton {
                            width: 132; theme: root.theme; label: "Copy log command"
                            onActivated: Quickshell.clipboardText = "qs -c vela log"
                        }
                        StatusButton {
                            width: 72; theme: root.theme; label: "Close"
                            onActivated: popup.active = false
                        }
                    }
                }
                Timer {
                    interval: root.failed ? 10000 : 2500
                    running: !hover.hovered
                    onTriggered: popup.active = false
                }
            }
        }
    }
}
