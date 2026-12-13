import QtQuick
import QtQuick.Layouts

Rectangle {
    id: root
    required property var theme
    required property string iconName
    required property string label
    required property int percent
    property bool muted: false

    implicitWidth: Math.round(300 * theme.uiScale)
    implicitHeight: content.implicitHeight + 2 * theme.normal
    color: theme.popover
    radius: theme.windowRadius
    border.color: theme.popoverBorder
    Accessible.role: Accessible.StaticText
    Accessible.name: label + ", " + percent + "%"

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: root.theme.normal
        spacing: root.theme.tight
        RowLayout {
            spacing: root.theme.tight
            Image {
                Layout.preferredWidth: root.theme.iconSize
                Layout.preferredHeight: root.theme.iconSize
                source: root.theme.iconPath(root.iconName)
            }
            Text {
                Layout.fillWidth: true
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.bodyText
                color: root.theme.text
                text: root.label
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
            Text {
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.bodyText
                color: root.theme.secondaryText
                text: root.percent + "%"
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: root.theme.sliderTrackHeight
            radius: height / 2
            color: root.theme.popoverBorder
            Rectangle {
                width: parent.width * Math.max(0, Math.min(1, root.percent / 100))
                height: parent.height
                radius: parent.radius
                color: root.muted ? root.theme.mutedText : root.theme.accent
                Behavior on width {
                    NumberAnimation { duration: root.theme.fastDuration; easing.type: Easing.OutCubic }
                }
            }
        }
    }
}
