pragma ComponentBehavior: Bound
import QtQuick
import "../services/Email.js" as Email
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
    SettingsGroup {
        theme: root.theme
        title: Email.tr("Notification history")
        SettingsSwitch {
            id: remember
            objectName: "rememberNotifications"
            width: parent.width
            theme: root.theme
            text: Email.tr("Remember notifications across sessions")
            checked: root.preferences.privacy.rememberNotifications === true
            onToggled: root.preferences.setPrivacy("rememberNotifications", checked)
        }
        SettingsDescription {
            theme: root.theme
            text: Email.tr("Unread email always loads when monitoring is enabled.")
        }
        SettingsRow {
            visible: remember.checked
            theme: root.theme
            title: Email.tr("Keep notifications")
            SettingsComboBox {
                objectName: "historyRetention"
                theme: root.theme
                width: parent.width
                Accessible.name: Email.tr("Keep notifications")
                model: [Email.tr("1 day"), Email.tr("7 days"), Email.tr("30 days")]
                currentIndex: Math.max(0, [1,7,30].indexOf(root.preferences.privacy.historyDays))
                onActivated: index => root.preferences.setPrivacy("historyDays", [1,7,30][index])
            }
        }
        SettingsSwitch {
            width: parent.width
            theme: root.theme
            visible: remember.checked
            text: Email.tr("Save previews between sessions")
            enabled: root.preferences.privacy.previews
            checked: enabled && root.preferences.privacy.savePreviews === true
            onToggled: root.preferences.setPrivacy("savePreviews", checked)
        }
        SettingsDescription { visible: remember.checked; theme: root.theme; text: Email.tr("Email previews are never saved.") }
    }
}
