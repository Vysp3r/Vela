import QtQuick
Text {
    required property var theme
    width: parent ? parent.width : implicitWidth
    wrapMode: Text.Wrap
    textFormat: Text.PlainText
    color: theme.secondaryText
    font.family: theme.fontFamily
    font.pixelSize: theme.smallText
}
