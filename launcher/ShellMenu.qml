import QtQuick
import QtQuick.Controls.Basic as Basic

Basic.Menu {
    id: root
    required property var theme
    // Layer-shell launchers already own a surface. Keep app menus in its overlay
    // instead of creating a separate platform popup with its own focus/rendering.
    popupType: Basic.Popup.Item
    padding: theme.tight
    margins: theme.normal
    font.family: theme.fontFamily
    font.pixelSize: theme.bodyText
    palette.window: theme.popover
    palette.windowText: theme.text
    palette.text: theme.text
    palette.highlight: theme.accentSurface
    palette.highlightedText: theme.text
    background: Rectangle {
        implicitWidth: 200 * root.theme.uiScale
        implicitHeight: root.theme.controlHeight
        color: root.theme.popover
        radius: root.theme.controlRadius
        border.color: root.theme.popoverBorder
        border.width: 1
    }
}
