import QtQuick
import QtQuick.Controls

Switch {
    id: root
    required property var theme
    opacity: enabled ? 1 : theme.disabledOpacity
    height: Math.max(root.theme.controlHeight, contentItem.implicitHeight + root.theme.tight)
    padding: 0
    hoverEnabled: true
    background: null
    contentItem: Text {
        text: root.text
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        color: root.theme.text
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.bodyText
        verticalAlignment: Text.AlignVCenter
        rightPadding: root.theme.switchWidth + root.theme.normal
    }
    indicator: Rectangle {
        x: root.width - width
        y: (root.height - height) / 2
        width: root.theme.switchWidth
        height: root.theme.switchHeight
        radius: root.theme.switchRadius
        color: root.checked ? (root.down ? root.theme.accentPressed : root.hovered ? root.theme.accentHover : root.theme.accentBackground)
            : root.down ? Qt.tint(root.theme.switchTrack, root.theme.pressedOverlay)
            : root.hovered ? Qt.tint(root.theme.switchTrack, root.theme.hoverOverlay) : root.theme.switchTrack
        border.width: root.activeFocus && root.enabled ? root.theme.focusWidth : root.theme.highContrast ? 1 : 0
        border.color: root.activeFocus && root.enabled ? root.theme.actionFocus : root.theme.text
        Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
        Rectangle {
            width: parent.height - 2 * root.theme.switchThumbInset; height: width; radius: width / 2
            x: root.checked ? parent.width - width - root.theme.switchThumbInset : root.theme.switchThumbInset
            y: root.theme.switchThumbInset
            color: root.checked ? root.theme.accentText : root.theme.text
            Behavior on x { NumberAnimation { duration: root.theme.fastDuration } }
        }
    }
}
