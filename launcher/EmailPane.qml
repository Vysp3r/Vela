pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import QtQuick
import QtQuick.Controls.Basic as Basic

Flickable {
    id: root
    required property var theme
    required property var service
    signal settings()
    signal opened()
    clip: true
    contentHeight: content.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    Basic.ScrollBar.vertical: ShellScrollBar { theme: root.theme }
    Column {
        id: content
        width: parent.width
        spacing: root.theme.normal
        Row {
            spacing: root.theme.normal
            StatusButton { theme:root.theme; label:Email.tr("Refresh"); iconName:"view-refresh-symbolic"; width:height; onActivated:root.service.refresh() }
            StatusButton { theme:root.theme; label:Email.tr("Email settings"); onActivated:root.settings() }
        }
        SettingsDescription { theme:root.theme; text:root.service.error; visible:!!text }
        Repeater {
            model: root.service.accounts
            delegate: SettingsGroup {
                id: group
                required property var modelData
                theme: root.theme
                title: modelData.account.name + "  ·  " + modelData.count
                description: modelData.error ? root.service.describe(modelData.error) : ""
                SettingsDescription {
                    theme:root.theme
                    visible: !group.modelData.count && !group.modelData.error
                    text: group.modelData.ready ? Email.tr("No unread email") : Email.tr("Connecting…")
                }
                Repeater {
                    model: group.modelData.messages
                    delegate: Item {
                        id: entry
                        required property var modelData
                        width: group.width - 2 * root.theme.normal
                        implicitHeight: Math.max(words.implicitHeight,readButton.height)
                        Column {
                            id: words
                            width: parent.width-readButton.width-root.theme.normal
                            spacing: root.theme.tight
                            Text {
                                width: parent.width
                                text: entry.modelData.sender || Email.tr("Unknown sender")
                                textFormat: Text.PlainText
                                color: root.theme.text
                                font.family: root.theme.fontFamily
                                font.pixelSize: root.theme.bodyText
                                font.weight: Font.DemiBold
                                elide: Text.ElideRight
                            }
                            SettingsDescription {
                                theme: root.theme
                                text: entry.modelData.subject || Email.tr("No subject")
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                            SettingsDescription {
                                theme: root.theme
                                text: entry.modelData.folder + (entry.modelData.time ? "  ·  " + new Date(entry.modelData.time).toLocaleString(Qt.locale(),Locale.ShortFormat) : "")
                            }
                        }
                        StatusButton {
                            id: readButton
                            objectName: "markEmailRead"
                            enabled: root.service.canRead(entry.modelData)
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            theme: root.theme
                            label: Email.tr("Mark as read")
                            onActivated: root.service.read(entry.modelData)
                        }
                    }
                }
                StatusButton {
                    theme: root.theme
                    label: Email.tr("Open webmail")
                    visible: !!group.modelData.account.webmail
                    onActivated: { root.service.open(group.modelData.account.webmail); root.opened(); }
                }
            }
        }
    }
}
