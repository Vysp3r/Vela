pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    id: root
    objectName: "audioApplicationCard"
    required property var theme
    required property var audioService
    required property var group
    implicitHeight: body.implicitHeight + 2 * theme.normal
    height: implicitHeight
    radius: theme.cardRadius
    color: theme.card
    border.color: theme.border
    Column {
        id: body
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.theme.normal }
        spacing: root.theme.tight
        Text {
            width: parent.width
            text: root.group.name
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.bodyText
            font.weight: Font.DemiBold
            color: root.theme.text
        }
        Repeater {
            model: root.group.streams
            Column {
                id: stream
                required property var modelData
                required property int index
                objectName: "audioApplicationStream"
                width: body.width
                spacing: root.theme.tight
                Rectangle {
                    visible: stream.index > 0
                    width: parent.width
                    height: 1
                    color: root.theme.border
                }
                Text {
                    width: parent.width
                    text: root.audioService.streamName(stream.modelData, stream.index, root.group.streams)
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    color: root.theme.secondaryText
                }
                AudioVolumeControl {
                    width: parent.width
                    theme: root.theme
                    node: stream.modelData
                    deviceName: root.group.name + " · " + root.audioService.streamName(stream.modelData, stream.index, root.group.streams)
                }
            }
        }
    }
}
