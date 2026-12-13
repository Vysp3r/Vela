pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    required property var theme
    required property string title
    property string description: ""
    default property alias controls: body.data
    width: parent.width
    spacing: theme.normal
    Text {
        width: parent.width
        visible: !!root.title
        Accessible.role: Accessible.Heading
        Accessible.name: root.title
        Accessible.ignored: !visible
        text: root.title
        textFormat: Text.PlainText
        color: root.theme.text
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.bodyText
        font.weight: Font.DemiBold
        wrapMode: Text.Wrap
    }
    SettingsDescription { theme: root.theme; text: root.description; visible: !!text }
    Rectangle {
        width: parent.width
        height: body.implicitHeight + 2 * root.theme.normal
        radius: root.theme.cardRadius
        color: root.theme.card
        border.width: root.theme.highContrast ? 1 : 0
        border.color: root.theme.border
        Column {
            id: body
            x: root.theme.normal; y: root.theme.normal
            width: parent.width - 2 * root.theme.normal
            spacing: root.theme.normal
        }
    }
}
