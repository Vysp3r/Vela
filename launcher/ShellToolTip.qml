import QtQuick
import QtQuick.Controls
ToolTip {
    id: root
    required property var theme
    delay: 500
    padding: theme.normal
    contentItem: Text {
        text: root.text; textFormat: Text.PlainText
        color: root.theme.text; font.family: root.theme.fontFamily; font.pixelSize: root.theme.smallText
        wrapMode: Text.Wrap
        width: Math.min(implicitWidth, 360 * root.theme.uiScale)
    }
    background: Rectangle { color: root.theme.popover; radius: root.theme.controlRadius; border.color: root.theme.border }
}
