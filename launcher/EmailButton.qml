pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import QtQuick
import QtQuick.Controls.Basic as Basic

StatusButton {
    id: root
    required property var service
    required property var appState
    readonly property var hostWindow: Window.window
    objectName: "statusEmailButton"
    readonly property bool counter: service.options.count
    label: counter ? (service.count > 999 ? "999+" : String(service.count)) : Email.tr("Email")
    detail: service.tooltip
    Accessible.name: Email.tr("Email") + " · " + service.count
    leadingIcon: counter
    iconSource: leadingIcon ? "../icons/mail-unread-symbolic.svg" : ""
    iconName: counter ? "" : "mail-unread-symbolic"
    width: counter ? implicitWidth + theme.iconSize + theme.tight : theme.controlHeight
    Rectangle {
        objectName: "emailUnreadDot"
        visible: !root.counter && root.service.count > 0
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: Math.round(root.iconSize / 2)
        anchors.verticalCenterOffset: -Math.round(root.iconSize / 2)
        width: Math.round(10 * root.theme.uiScale)
        height: width
        radius: width / 2
        color: root.theme.accent
        border.color: root.color
        border.width: Math.max(1, Math.round(1.5 * root.theme.uiScale))
    }
    active: popup.visible
    tooltipEnabled: !popup.visible && !menu.visible
    onActivated: {
        if (service.options.direct && service.webmail) {
            service.open(service.webmail);
            appState.launcherOpen = false;
        } else popup.open();
    }
    function settings() { popup.close(); appState.openSettings("notifications.email",""); }
    Keys.onMenuPressed: menu.popup()
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.popup() }
    ShellMenu {
        objectName: "emailMenu"
        id: menu
        theme: root.theme
        ShellMenuItem { theme: root.theme; text: Email.tr("Email settings"); onTriggered: root.settings() }
        ShellMenuItem { theme: root.theme; text: Email.tr("Refresh"); onTriggered: root.service.refresh() }
        ShellMenuItem {
            theme: root.theme
            text: root.service.options.notifications ? Email.tr("Mute notifications") : Email.tr("Enable notifications")
            onTriggered: root.service.preferences.setEmail({notifications:!root.service.options.notifications})
        }
    }
    Basic.Popup {
        id: popup
        objectName: "emailPopup"
        popupType: Basic.Popup.Item
        focus: true
        margins: root.theme.normal
        padding: 0
        width: Math.min(460 * root.theme.uiScale, (root.hostWindow?.width || 640) - 2 * margins)
        height: Math.min(content.implicitHeight + root.theme.section * 2, (root.hostWindow?.height || 480) - 2 * margins, 540 * root.theme.uiScale)
        x: (root.width - width) / 2
        y: root.mapToItem(null,0,0).y > (root.hostWindow?.height || 480) / 2 ? -height-root.theme.tight : root.height+root.theme.tight
        enter: Transition { NumberAnimation { property:"opacity"; from:0; to:1; duration:root.theme.fastDuration } }
        exit: Transition { NumberAnimation { property:"opacity"; from:1; to:0; duration:root.theme.fastDuration } }
        background: null
        contentItem: Rectangle {
            color: root.theme.popover
            radius: root.theme.cardRadius
            border.color: root.theme.popoverBorder
            Flickable {
                anchors.fill: parent
                anchors.margins: root.theme.section
                clip: true
                contentHeight: content.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                Basic.ScrollBar.vertical: ShellScrollBar { theme:root.theme }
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
                                onActivated: { root.service.open(group.modelData.account.webmail); popup.close(); root.appState.launcherOpen = false; }
                            }
                        }
                    }
                }
            }
        }
    }
}
