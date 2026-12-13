pragma ComponentBehavior: Bound
import QtQuick

// Adjacent card rows share only the outer corners, including when rows hide.
Column {
    required property var theme
    width: parent.width
    spacing: 1
    readonly property var settingRows: visibleChildren.filter(child => child instanceof SettingsCardRow)
}
