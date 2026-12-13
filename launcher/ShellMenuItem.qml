import QtQuick
import QtQuick.Controls.Basic as Basic

Basic.MenuItem {
    id: root
    required property var theme
    implicitHeight: Math.max(theme.controlHeight, implicitContentHeight + topPadding + bottomPadding)
    leftPadding: theme.normal
    rightPadding: theme.normal
    topPadding: theme.tight
    bottomPadding: theme.tight
    font.family: theme.fontFamily
    font.pixelSize: theme.bodyText
    contentItem: Text {
        text: root.text
        textFormat: Text.PlainText
        font: root.font
        color: root.enabled ? root.theme.text : root.theme.disabledText
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        implicitWidth: 200 * root.theme.uiScale
        radius: root.theme.controlRadius
        color: root.down ? Qt.tint(root.theme.popover, root.theme.pressedOverlay)
            : root.highlighted ? root.theme.accentSurface : root.theme.popover
    }
}
