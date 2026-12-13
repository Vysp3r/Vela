pragma ComponentBehavior: Bound
import QtQuick

Rectangle {
    required property var theme
    id: settingRow
    required property string title
    property string subtitle: ""
    default property alias controls: row.controls
    width: parent.width
    implicitHeight: row.implicitHeight + 2 * (row.stacked ? theme.normal : theme.tight)
    readonly property SettingsRowGroup rowGroup: parent as SettingsRowGroup
    readonly property bool firstInGroup: !rowGroup || rowGroup.settingRows[0] === settingRow
    readonly property bool lastInGroup: !rowGroup || rowGroup.settingRows[rowGroup.settingRows.length - 1] === settingRow
    radius: theme.cardRadius
    topLeftRadius: firstInGroup ? radius : 0
    topRightRadius: topLeftRadius
    bottomLeftRadius: lastInGroup ? radius : 0
    bottomRightRadius: bottomLeftRadius
    color: settingRow.theme.card
    // Declare the layout separately from the controls forwarded to its editor.
    readonly property SettingsRow rowLayout: SettingsRow {
        id: row
        parent: settingRow
        anchors {
            left: parent.left
            right: parent.right
            margins: settingRow.theme.normal
            verticalCenter: parent.verticalCenter
        }
        theme: settingRow.theme
        title: settingRow.title
        subtitle: settingRow.subtitle
    }
}
