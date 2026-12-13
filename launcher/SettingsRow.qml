pragma ComponentBehavior: Bound
import QtQuick

Item {
    id: root
    required property var theme
    required property string title
    property string subtitle: ""
    property real controlHeight: theme.controlHeight
    default property alias controls: editor.data
    readonly property bool stacked: width < theme.settingsRowBreakpoint
    width: parent.width
    implicitHeight: stacked ? words.implicitHeight + theme.normal + editor.height : Math.max(words.implicitHeight, editor.height)
    Column {
        id: words
        y: root.stacked ? 0 : (root.height - height) / 2
        width: root.stacked ? root.width : root.width - editor.width - root.theme.section
        spacing: root.theme.tight
        Text {
            width: parent.width; text: root.title; textFormat: Text.PlainText
            wrapMode: Text.Wrap; color: root.theme.text
            font.family: root.theme.fontFamily; font.pixelSize: root.theme.bodyText
        }
        SettingsDescription { theme: root.theme; text: root.subtitle; visible: !!text }
    }
    Item {
        id: editor
        x: root.stacked ? 0 : root.width - width
        y: root.stacked ? words.implicitHeight + root.theme.normal : (root.height - height) / 2
        width: root.stacked ? root.width : root.width * 0.45
        height: root.controlHeight
    }
}
