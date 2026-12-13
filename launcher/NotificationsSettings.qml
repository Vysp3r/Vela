pragma ComponentBehavior: Bound
import QtQuick
Column {
    id: root
    required property var theme
    required property var preferences
    required property var notificationCenter
    spacing: theme.normal
    SettingsGroup {
        theme: root.theme; title: ""
        SettingsRow {
            id: dndRow
            theme: root.theme
            title: "Do Not Disturb"
            readonly property double deadline: root.notificationCenter ? root.notificationCenter.dndUntil : 0
            subtitle: deadline > 0 ? "Ends at " + new Date(deadline).toLocaleTimeString(Qt.locale(), Locale.ShortFormat) : ""
            SettingsComboBox {
                objectName: "notificationDnd"
                width: parent.width; theme: root.theme
                enabled: !!root.notificationCenter
                Accessible.name: dndRow.title
                Accessible.description: dndRow.subtitle
                model: ["Off", "30 minutes", "1 hour", "Until turned off"]
                currentIndex: dndRow.deadline > 0 ? -1 : dndRow.deadline < 0 ? 3 : 0
                displayText: dndRow.deadline > 0 ? "On" : currentText
                onActivated: index => root.notificationCenter.setDnd([0, 30, 60, -1][index])
            }
        }
        SettingsSwitch {
            objectName: "notificationPreviews"
            width: parent.width; theme: root.theme
            text: "Message previews"
            checked: root.preferences.privacy.previews
            onToggled: root.preferences.setPrivacy("previews", checked)
        }
    }
}
