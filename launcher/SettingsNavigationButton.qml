import QtQuick
import QtQuick.Controls

Button {
    id: control
    required property var theme
    opacity: enabled ? 1 : theme.disabledOpacity
    height: control.theme.controlHeight
    padding: control.theme.normal
    contentItem: Text {
        text: control.text
        textFormat: Text.PlainText
        font.family: control.theme.fontFamily
        font.pixelSize: control.theme.bodyText
        font.weight: control.checked ? Font.DemiBold : Font.Normal
        color: control.checked ? control.theme.accent : control.theme.text
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    background: Rectangle {
        radius: control.theme.controlRadius
        color: control.checked ? control.theme.selectionBackground(control.down, control.hovered)
            : control.down ? control.theme.pressedOverlay : control.hovered ? control.theme.hoverOverlay : "transparent"
        border.width: control.activeFocus ? control.theme.focusWidth : 1
        border.color: control.activeFocus ? control.theme.actionFocus : "transparent"
        Behavior on color { ColorAnimation { duration: control.theme.fastDuration } }
    }
    Accessible.role: Accessible.PageTab
    Accessible.name: text
    Accessible.selected: checked
}
