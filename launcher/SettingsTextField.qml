import QtQuick
import QtQuick.Controls

TextField {
    id: root
    required property var theme
    opacity: enabled ? 1 : theme.disabledOpacity
    implicitHeight: theme.controlHeight
    leftPadding: theme.normal
    rightPadding: theme.normal
    selectByMouse: true
    hoverEnabled: true
    color: theme.text
    placeholderTextColor: theme.mutedText
    selectionColor: theme.suggestedAction
    selectedTextColor: theme.accentText
    font.family: theme.fontFamily
    font.pixelSize: theme.bodyText
    background: Rectangle {
        radius: root.theme.controlRadius
        color: root.enabled ? root.theme.view : root.theme.card
        border.color: !root.enabled ? "transparent" : root.activeFocus ? root.theme.actionFocus : root.hovered ? root.theme.popoverBorder : root.theme.border
        border.width: root.activeFocus ? root.theme.focusWidth : 1
    }
}
