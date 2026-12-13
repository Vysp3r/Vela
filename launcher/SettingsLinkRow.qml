import QtQuick
import QtQuick.Controls
Button {
    id: root
    required property var theme
    opacity: enabled ? 1 : theme.disabledOpacity
    property string title: ""
    property string summary: ""
    property string destination: ""
    property string anchor: ""
    property bool disclosure: false
    property bool expanded: false
    signal activated()
    objectName: destination ? "settingsLink-" + destination : ""
    implicitHeight: Math.max(theme.controlHeight, labels.implicitHeight + 2 * theme.normal)
    width: parent ? parent.width : implicitWidth
    padding: theme.normal
    onClicked: activated()
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
    Accessible.name: title + (summary ? ", " + summary : "")
    Accessible.expandable: disclosure
    Accessible.expanded: expanded
    contentItem: Item {
        id: rowContent
        readonly property int gap: root.disclosure ? root.theme.tight : root.theme.normal
        implicitWidth: Math.max(titleLabel.implicitWidth, summaryLabel.visible ? summaryLabel.implicitWidth : 0)
            + chevron.width + gap
        implicitHeight: labels.implicitHeight
        Column {
            id: labels
            anchors.verticalCenter: parent.verticalCenter
            x: root.disclosure ? chevron.width + rowContent.gap : 0
            width: Math.max(0, parent.width - chevron.width - rowContent.gap)
            spacing: root.theme.tight
            Text { id: titleLabel; width: parent.width; text: root.title; textFormat: Text.PlainText; color: root.theme.text; font.family: root.theme.fontFamily; font.pixelSize: root.theme.bodyText; wrapMode: Text.Wrap }
            Text { id: summaryLabel; width: parent.width; visible: !!root.summary; text: root.summary; textFormat: Text.PlainText; color: root.theme.secondaryText; font.family: root.theme.fontFamily; font.pixelSize: root.theme.smallText; wrapMode: Text.Wrap }
        }
        Text {
            id: chevron
            x: root.disclosure ? 0 : parent.width - width
            width: root.disclosure ? root.theme.iconSize : implicitWidth
            anchors.verticalCenter: parent.verticalCenter
            horizontalAlignment: Text.AlignHCenter
            text: root.disclosure || !root.expanded ? "›" : "⌄"
            rotation: root.disclosure && root.expanded ? 90 : 0
            font.family: root.theme.fontFamily
            color: root.theme.secondaryText
            font.pixelSize: root.theme.headingText
        }
    }
    background: Rectangle {
        radius: root.theme.controlRadius
        readonly property color surface: root.disclosure ? "transparent" : root.theme.card
        color: root.down ? Qt.tint(surface, root.theme.pressedOverlay) : root.hovered ? Qt.tint(surface, root.theme.hoverOverlay) : surface
        border.width: root.activeFocus ? root.theme.focusWidth : root.theme.highContrast ? 1 : 0
        border.color: root.activeFocus ? root.theme.actionFocus : root.theme.border
        Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
    }
}
