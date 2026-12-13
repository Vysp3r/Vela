pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

ComboBox {
    id: root
    required property var theme
    property var optionDescriptions: []
    property int recommendedIndex: -1
    property string recommendationReason: ""
    implicitHeight: theme.controlHeight
    opacity: enabled ? 1 : theme.disabledOpacity
    hoverEnabled: true
    font.family: theme.fontFamily
    font.pixelSize: theme.bodyText
    palette.button: theme.view
    palette.buttonText: theme.text
    palette.base: theme.popover
    palette.text: theme.text
    palette.window: theme.popover
    palette.windowText: theme.text
    palette.highlight: theme.accentSurface
    palette.highlightedText: theme.text
    delegate: ItemDelegate {
        id: option
        required property int index
        width: root.popup.width
        text: root.textAt(index)
        font.family: root.font.family
        font.pixelSize: root.font.pixelSize
        font.weight: root.currentIndex === index ? Font.DemiBold : Font.Normal
        palette.text: root.palette.text
        palette.highlightedText: root.palette.highlightedText
        hoverEnabled: root.hoverEnabled
        highlighted: root.highlightedIndex === index
        readonly property var tooltip: optionTip
        readonly property bool recommended: index === root.recommendedIndex
        readonly property string description: (root.optionDescriptions[index] || "")
            + (recommended && root.recommendationReason ? "\nRecommended: " + root.recommendationReason : "")
        Accessible.name: text + (recommended ? ", Recommended" : "")
        Accessible.description: description
        contentItem: Column {
            Text {
                id: optionLabel
                width: parent.width
                text: option.text
                textFormat: Text.PlainText
                font: option.font
                color: root.theme.text
                elide: Text.ElideRight
            }
            Text {
                visible: option.recommended
                text: "Recommended"
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.smallText
                color: root.theme.accent
            }
        }
        ShellToolTip {
            id: optionTip
            objectName: "optionToolTip"
            theme: root.theme
            text: option.description && option.description !== option.text ? option.description
                : optionLabel.truncated ? option.text : ""
            visible: root.popup.visible && !!text && (option.hovered || option.highlighted)
        }
    }
    background: Rectangle {
        radius: root.theme.controlRadius
        color: !root.enabled ? root.theme.card : root.down ? Qt.tint(root.theme.view, root.theme.pressedOverlay) : root.hovered ? Qt.tint(root.theme.view, root.theme.hoverOverlay) : root.theme.view
        border.color: !root.enabled ? "transparent" : root.activeFocus ? root.theme.actionFocus : root.hovered ? root.theme.popoverBorder : root.theme.border
        border.width: root.activeFocus ? root.theme.focusWidth : 1
        Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
    }
}
