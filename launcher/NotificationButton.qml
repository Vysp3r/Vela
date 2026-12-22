pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import QtQuick
import QtQuick.Controls.Basic as Basic

StatusButton {
    id: root
    required property var center
    required property var service
    required property var appState
    readonly property var hostWindow: Window.window
    readonly property var history: center?.history || null
    readonly property bool hasEmail: !!service?.monitoring
    readonly property bool reviewing: popup.visible && !popup.email
    readonly property bool unseen: !!history?.unseen
    onReviewingChanged: if (reviewing) history?.markSeen()
    onUnseenChanged: if (reviewing && unseen) Qt.callLater(() => { if (reviewing) history?.markSeen(); })
    onHasEmailChanged: if (!hasEmail) popup.email = false
    objectName: "statusNotificationsButton"
    visible: !!center
    label: unseen ? Email.tr("New notifications") : Email.tr("Notifications")
    detail: label + (center?.dnd ? " · " + Email.tr("Do Not Disturb") : "") + (hasEmail ? "\n" + service.tooltip : "")
    iconName: center?.dnd ? "notifications-disabled-symbolic" : "notifications-symbolic"
    width: theme.controlHeight
    Rectangle {
        objectName: "notificationDot"
        visible: root.unseen
        anchors.centerIn: parent
        anchors.horizontalCenterOffset: Math.round(root.iconSize / 2)
        anchors.verticalCenterOffset: -Math.round(root.iconSize / 2)
        width: Math.round(10 * root.theme.uiScale)
        height: width
        radius: width / 2
        color: root.theme.accent
        border.color: root.theme.popover
        border.width: Math.max(1, Math.round(1.5 * root.theme.uiScale))
    }
    active: popup.visible
    tooltipEnabled: !popup.visible && !menu.visible
    onActivated: {
        popup.email = false;
        popup.open();
    }
    function settings(email) {
        popup.close();
        appState.openSettings(email ? "notifications.email" : "notifications", "");
    }
    function done() { popup.close(); appState.launcherOpen = false; }
    Keys.onMenuPressed: menu.popup()
    TapHandler { acceptedButtons: Qt.RightButton; onTapped: menu.popup() }
    ShellMenu {
        objectName: "notificationMenu"
        id: menu
        theme: root.theme
        ShellMenuItem {
            theme: root.theme
            text: root.center?.dnd ? Email.tr("Turn off Do Not Disturb") : Email.tr("Do Not Disturb")
            onTriggered: root.center.setDnd(root.center.dnd ? 0 : -1)
        }
        ShellMenuItem {
            theme: root.theme
            text: Email.tr("Clear history")
            enabled: !!root.history?.entries.length
            onTriggered: root.center.clearHistory()
        }
        ShellMenuItem { theme: root.theme; text: Email.tr("Notification settings"); onTriggered: root.settings(false) }
    }
    Basic.Popup {
        id: popup
        property bool email: false
        objectName: "notificationPopup"
        popupType: Basic.Popup.Item
        focus: true
        margins: root.theme.normal
        padding: root.theme.section
        width: Math.min(460 * root.theme.uiScale, (root.hostWindow?.width || 640) - 2 * margins)
        height: Math.min((root.hasEmail ? 570 : 450) * root.theme.uiScale, (root.hostWindow?.height || 480) - 2 * margins)
        x: (root.width - width) / 2
        y: root.mapToItem(null,0,0).y > (root.hostWindow?.height || 480) / 2 ? -height-root.theme.tight : root.height+root.theme.tight
        enter: Transition { NumberAnimation { property:"opacity"; from:0; to:1; duration:root.theme.fastDuration } }
        exit: Transition { NumberAnimation { property:"opacity"; from:1; to:0; duration:root.theme.fastDuration } }
        background: Rectangle {
            color: root.theme.popover
            radius: root.theme.cardRadius
            border.color: root.theme.popoverBorder
        }
        contentItem: Item {
            Row {
                id: tabs
                width: parent.width
                spacing: root.theme.tight
                Text {
                    visible: !root.hasEmail
                    text: Email.tr("Notifications")
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.headingText
                    font.weight: Font.DemiBold
                    color: root.theme.text
                }
                StatusButton {
                    objectName: "notificationsTab"
                    visible: root.hasEmail
                    theme: root.theme
                    label: Email.tr("Notifications")
                    active: !popup.email
                    width: (parent.width - parent.spacing)/2
                    onActivated: popup.email = false
                }
                StatusButton {
                    objectName: "emailTab"
                    theme: root.theme
                    visible: root.hasEmail
                    label: Email.tr("Email") + "  ·  " + (root.service?.count || 0)
                    active: popup.email
                    width: (parent.width - parent.spacing)/2
                    onActivated: popup.email = true
                }
            }
            Loader {
                anchors { left: parent.left; right: parent.right; top: tabs.bottom; topMargin: root.theme.normal; bottom: parent.bottom }
                active: popup.visible
                sourceComponent: popup.email && root.hasEmail ? mail : notifications
            }
            Component {
                id: mail
                EmailPane {
                    theme: root.theme
                    service: root.service
                    onSettings: root.settings(true)
                    onOpened: root.done()
                }
            }
            Component {
                id: notifications
                NotificationPane {
                    theme: root.theme
                    center: root.center
                    onSettings: root.settings(false)
                    onOpened: root.done()
                }
            }
        }
    }
}
