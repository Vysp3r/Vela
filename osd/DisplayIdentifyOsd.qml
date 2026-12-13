pragma ComponentBehavior: Bound
import QtQuick
import Quickshell

Scope {
    id: root
    required property var theme
    required property var service
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            readonly property int outputIndex: root.service.identifyOutputs.findIndex(output => output.name === modelData.name)
            readonly property var output: root.service.identifyOutputs[outputIndex] || ({})
            visible: root.service.identifying && outputIndex >= 0
            focusable: false
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            anchors.top: true
            margins.top: root.theme.section * 2
            color: "transparent"
            implicitWidth: Math.min(360 * root.theme.uiScale, screen.width - root.theme.section * 2)
            implicitHeight: labels.implicitHeight + root.theme.section * 2
            Rectangle {
                anchors.fill: parent
                color: root.theme.popover
                radius: root.theme.windowRadius
                border.color: root.theme.border
                Column {
                    id: labels
                    anchors.centerIn: parent
                    width: parent.width - root.theme.section * 2
                    spacing: root.theme.tight
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: panel.outputIndex + 1
                        color: root.theme.text; font.family: root.theme.fontFamily
                        font.pixelSize: root.theme.headingText * 2; font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: panel.output.model || panel.modelData.name
                        textFormat: Text.PlainText; wrapMode: Text.Wrap
                        color: root.theme.text; font.family: root.theme.fontFamily; font.pixelSize: root.theme.bodyText
                    }
                    Text {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter
                        text: panel.modelData.name; textFormat: Text.PlainText
                        color: root.theme.secondaryText; font.family: root.theme.fontFamily; font.pixelSize: root.theme.smallText
                    }
                }
            }
        }
    }
}
