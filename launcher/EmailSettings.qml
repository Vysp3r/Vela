pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import QtQuick

Column {
    id: root
    required property var theme
    required property var service
    readonly property var options: service?.options || {}
    property var editing: null
    spacing: theme.section
    SettingsDescription {
        theme: root.theme
        visible: !root.service?.installed
        text: Email.tr("Install vela-email-notifier and restart Vela to monitor IMAP accounts.")
    }
    Connections {
        target: root.service
        function onSaved() { root.editing = null; }
    }
    component Toggle: SettingsSwitch {
        required property string key
        width: parent.width
        theme: root.theme
        checked: !!root.options[key]
        onToggled: root.service.preferences.setEmail({[key]:checked})
    }
    component Choice: SettingsRow {
        id: row
        required property string key
        required property var values
        required property var labels
        theme: root.theme
        SettingsComboBox {
            theme: root.theme
            width: parent.width
            Accessible.name: row.title
            model: row.labels
            currentIndex: row.values.indexOf(root.options[row.key])
            onActivated: index => root.service.preferences.setEmail({[row.key]:row.values[index]})
        }
    }
    Loader {
        width: parent.width
        active: !!root.editing
        sourceComponent: EmailEditor {
            theme: root.theme
            service: root.service
            account: root.editing || {}
            onCancelled: root.editing = null
        }
    }
    Column {
        width: parent.width
        spacing: root.theme.section
        visible: !!root.service?.installed && !root.editing
        SettingsGroup {
            theme: root.theme
            title: ""
            Toggle { key:"enabled"; objectName:"emailEnabled"; text:Email.tr("Monitor email") }
            SettingsDescription { theme:root.theme; text:root.service?.error || ""; visible: !!text }
        }
        SettingsGroup {
            theme: root.theme
            title: Email.tr("Accounts")
            Repeater {
                model: root.service?.accounts || []
                delegate: SettingsRow {
                    id: entry
                    required property var modelData
                    theme: root.theme
                    title: modelData.account.name
                    subtitle: modelData.error ? root.service.describe(modelData.error)
                        : modelData.account.address + (modelData.ready ? "  ·  " + Email.tr("%1 unread").arg(modelData.count) : "")
                    StatusButton {
                        anchors.right: parent.right
                        theme: root.theme
                        label: Email.tr("Edit")
                        onActivated: root.editing = entry.modelData.account
                    }
                }
            }
            Flow {
                width: parent.width
                spacing: root.theme.normal
                StatusButton {
                    objectName: "addEmailAccount"
                    theme: root.theme
                    label: Email.tr("Add account")
                    enabled: (root.options.accounts?.length || 0) < 12
                    onActivated: root.editing = {}
                }
                StatusButton {
                    theme: root.theme
                    label: Email.tr("Refresh")
                    visible: !!root.service?.monitoring
                    onActivated: root.service.refresh()
                }
            }
        }
        SettingsGroup {
            theme: root.theme
            title: Email.tr("Synchronization")
            Toggle { key:"idle"; text:Email.tr("Use IMAP IDLE when available") }
            Choice {
                key:"poll"; title:Email.tr("Polling interval")
                values:[30,60,120,300,600,900,1800,3600]
                labels:values.map(v => v < 60 ? Email.tr("30 seconds") : Email.tr("%1 min").arg(v/60))
            }
        }
        SettingsGroup {
            title: Email.tr("Notifications")
            theme: root.theme
            Toggle { key:"notifications"; text:Email.tr("Desktop notifications") }
            Toggle { key:"summary"; text:Email.tr("Summarize unread mail at startup") }
            Choice {
                key:"reminder"; title:Email.tr("Unread reminders")
                values:[0,15,30,60,120,240]
                labels:values.map(v => v ? Email.tr("%1 min").arg(v) : Email.tr("Off"))
            }
            Toggle { key:"hideSender"; text:Email.tr("Hide sender") }
            Toggle { key:"hideSubject"; text:Email.tr("Hide subject") }
            Toggle { key:"openAction"; text:Email.tr("Offer to open webmail") }
            Toggle { key:"readAction"; text:Email.tr("Offer to mark as read") }
        }
        SettingsGroup {
            title: Email.tr("Launcher panel")
            theme: root.theme
            Toggle { key:"panel"; text:Email.tr("Show email icon") }
            Toggle { key:"count"; text:Email.tr("Show unread count instead of a dot") }
            Toggle { key:"hideEmpty"; text:Email.tr("Hide when there is no unread mail") }
            Toggle { key:"direct"; text:Email.tr("Open webmail on click") }
            Choice {
                key:"limit"; title:Email.tr("Recent messages per account")
                values:[3,5,10,15,20]; labels:values.map(String)
            }
        }
    }
}
