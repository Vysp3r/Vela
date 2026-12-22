pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import QtQuick
import QtQuick.Controls.Basic as Basic

Item {
    id: root
    required property var theme
    required property var center
    signal settings()
    signal opened()

    // Entries are newest first. Preserve that order both between and within apps.
    function grouped(entries) {
        const groups = new Map();
        for (const entry of entries) {
            if (!groups.has(entry.key)) groups.set(entry.key, []);
            const group = groups.get(entry.key);
            group.push({entry:entry, first:group.length === 0});
        }
        return [].concat(...groups.values());
    }
    ListView {
        id: list
        objectName: "notificationHistory"
        anchors { top: parent.top; left: parent.left; right: parent.right; bottom: historyFooter.top; bottomMargin: root.theme.normal }
        clip: true
        spacing: root.theme.tight
        boundsBehavior: Flickable.StopAtBounds
        Basic.ScrollBar.vertical: ShellScrollBar { theme: root.theme }
        model: root.grouped(root.center?.history?.entries || [])
        delegate: Column {
            id: row
            required property var modelData
            readonly property var entry: modelData.entry
            readonly property var notice: entry.live ? root.center.liveNotice(entry.live) : null
            readonly property bool preview: !!(entry.summary || entry.body)
            width: list.width
            spacing: root.theme.tight
            Text {
                visible: row.modelData.first
                width: parent.width
                topPadding: root.theme.tight
                text: row.entry.app
                textFormat: Text.PlainText
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.bodyText
                font.weight: Font.DemiBold
                color: root.theme.text
                elide: Text.ElideRight
            }
            Rectangle {
                width: parent.width
                height: words.implicitHeight + 2 * root.theme.normal
                radius: root.theme.cardRadius
                color: root.theme.card
                border.color: root.theme.border
                border.width: root.theme.highContrast ? 1 : 0
                Column {
                    id: words
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.theme.normal }
                    spacing: root.theme.tight
                    Item {
                        width: parent.width
                        height: Math.max(dismiss.height, headline.implicitHeight)
                        Text {
                            id: headline
                            anchors { left: parent.left; right: time.left; rightMargin: root.theme.normal; verticalCenter: parent.verticalCenter }
                            text: row.entry.summary || (row.preview ? Email.tr("Notification") : Email.tr("Preview hidden"))
                            textFormat: Text.PlainText
                            font.family: root.theme.fontFamily
                            font.pixelSize: root.theme.bodyText
                            color: root.theme.text
                            elide: Text.ElideRight
                        }
                        Text {
                            id: time
                            anchors { right: dismiss.left; rightMargin: root.theme.tight; verticalCenter: parent.verticalCenter }
                            readonly property date received: new Date(row.entry.at)
                            text: received.toDateString() === new Date().toDateString()
                                ? received.toLocaleTimeString(Qt.locale(),Locale.ShortFormat)
                                : Qt.formatDateTime(received,"MMM d, hh:mm")
                            color: root.theme.secondaryText
                            font.family: root.theme.fontFamily
                            font.pixelSize: root.theme.smallText
                        }
                        StatusButton {
                            id: dismiss
                            objectName: "dismissHistoryEntry"
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            width: root.theme.notificationCloseSize
                            height: width
                            theme: root.theme
                            flat: true
                            radius: width / 2
                            label: "×"
                            detail: Email.tr("Dismiss notification")
                            Accessible.name: detail
                            onActivated: root.center.dismissEntry(row.entry)
                        }
                    }
                    SettingsDescription {
                        theme: root.theme
                        text: row.entry.body
                        visible: !!text
                        maximumLineCount: 3
                        elide: Text.ElideRight
                    }
                    Flow {
                        width: parent.width
                        spacing: root.theme.tight
                        visible: actions.count > 0
                        Repeater {
                            id: actions
                            model: row.preview && row.notice ? row.notice.actions : []
                            delegate: StatusButton {
                                required property var modelData
                                theme: root.theme
                                width: Math.min(implicitWidth,words.width)
                                label: String(modelData.text || "").trim() || (modelData.identifier === "default" ? "Open" : "Run action")
                                onActivated: {
                                    const id = modelData.identifier;
                                    const action = row.notice?.actions.find(a => a.identifier === id);
                                    if (!action) return;
                                    root.opened();
                                    action.invoke();
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Column {
        visible: !list.count
        anchors.centerIn: list
        spacing: root.theme.normal
        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.theme.notificationIconSize
            height: width
            sourceSize: Qt.size(width,height)
            source: root.theme.iconPath("notifications-symbolic")
            opacity: 0.55
        }
        SettingsDescription { theme: root.theme; text: Email.tr("No notifications"); width: implicitWidth }
    }
    Row {
        id: historyFooter
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        spacing: root.theme.tight
        StatusButton {
            theme: root.theme
            label: Email.tr("Do Not Disturb")
            active: !!root.center?.dnd
            width: (parent.width - gear.width - 2 * parent.spacing) * 0.56
            onActivated: root.center.setDnd(active ? 0 : -1)
        }
        StatusButton {
            objectName: "clearNotifications"
            theme: root.theme
            label: Email.tr("Clear history")
            width: (parent.width - gear.width - 2 * parent.spacing) * 0.44
            enabled: list.count > 0
            onActivated: root.center.clearHistory()
        }
        StatusButton {
            id: gear
            width: height
            theme: root.theme
            label: Email.tr("Notification settings")
            iconName: "emblem-system-symbolic"
            onActivated: root.settings()
        }
    }
}
