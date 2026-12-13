import QtQuick
import QtQuick.Controls

Slider {
    id: root
    required property var theme
    property bool subdued: false
    height: theme.controlHeight
    opacity: enabled ? 1 : theme.disabledOpacity
    hoverEnabled: true
    palette.highlight: root.theme.accentBackground
    background: Rectangle {
        x: root.leftPadding
        y: root.topPadding + root.availableHeight / 2 - height / 2
        width: root.availableWidth; height: root.theme.sliderTrackHeight; radius: height / 2
        color: root.theme.popoverBorder
        Rectangle {
            width: root.visualPosition * parent.width
            height: parent.height; radius: parent.radius
            color: root.subdued ? root.theme.mutedText : root.theme.accentBackground
        }
    }
    handle: Rectangle {
        x: root.leftPadding + root.visualPosition * (root.availableWidth - width)
        y: root.topPadding + (root.availableHeight - height) / 2
        width: root.theme.sliderHandleSize; height: width
        radius: width / 2
        color: root.pressed ? Qt.darker(root.theme.sliderHandle, 1.12)
            : root.hovered ? Qt.darker(root.theme.sliderHandle, 1.04) : root.theme.sliderHandle
        border.width: root.activeFocus && root.enabled ? root.theme.focusWidth : 1
        border.color: root.activeFocus && root.enabled ? root.theme.actionFocus : root.theme.border
        Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
    }
}
