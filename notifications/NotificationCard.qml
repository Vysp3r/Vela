pragma ComponentBehavior: Bound
import QtQuick
import "../launcher"

Rectangle {
    id: root
    required property var theme
    required property var notification
    required property string appName
    property bool previews: true
    property bool critical: false
    property url appIconSource: ""
    readonly property bool hovered: enabled && hover.hovered
    readonly property var primary: previews ? notification.actions.find(a => a.identifier === "default"
        || (notification.id === -1 && a.identifier === "open")) : null
    implicitHeight: Math.max(content.implicitHeight, theme.notificationIconSize) + 2 * theme.notificationPadding
    height: implicitHeight
    radius: theme.notificationRadius
    color: theme.popover
    border.color: hovered && primary ? theme.accent : critical ? theme.error : theme.border
    border.width: 1

    HoverHandler { id: hover }
    MouseArea {
        objectName: "notificationBody"
        anchors.fill: parent
        enabled: !!root.primary
        cursorShape: Qt.PointingHandCursor
        onClicked: if (root.primary) root.primary.invoke()
    }

    AppIcon {
        id: appIcon
        anchors { left: parent.left; top: parent.top; margins: root.theme.notificationPadding }
        width: root.theme.notificationCloseSize
        height: width
        lightTheme: root.theme.lightTheme
        iconSource: root.appIconSource.toString() || root.theme.iconPath("notifications-symbolic")
    }

    Column {
        id: content
        anchors { left: appIcon.right; leftMargin: root.theme.normal; right: parent.right; rightMargin: root.theme.notificationPadding; top: parent.top; topMargin: root.theme.notificationPadding }
        spacing: root.theme.tight

        Item {
            width: parent.width
            height: root.theme.notificationCloseSize
            Text {
                anchors { left: parent.left; right: closeButton.left; rightMargin: root.theme.tight; verticalCenter: parent.verticalCenter }
                text: root.appName
                textFormat: Text.PlainText
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.smallText
                color: root.critical ? root.theme.error : root.theme.secondaryText
                elide: Text.ElideRight
            }
            StatusButton {
                id: closeButton
                anchors.right: parent.right
                width: root.theme.notificationCloseSize
                height: width
                theme: root.theme
                flat: true
                radius: width / 2
                label: "×"
                detail: "Dismiss notification"
                Accessible.name: detail
                onActivated: root.notification.dismiss()
            }
        }
        Text {
            width: parent.width
            text: root.previews ? String(root.notification.summary || "").trim() : "Notification"
            visible: text.length > 0
            textFormat: Text.PlainText
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.bodyText
            font.weight: Font.DemiBold
            color: root.theme.text
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Text {
            width: parent.width
            text: root.previews ? String(root.notification.body || "").trim() : "Preview hidden"
            visible: text.length > 0
            textFormat: Text.PlainText
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.bodyText
            color: root.theme.secondaryText
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }
        Flow {
            width: parent.width
            visible: root.previews && root.notification.actions.length > 0
            spacing: root.theme.tight
            Repeater {
                model: root.previews ? root.notification.actions : []
                delegate: StatusButton {
                    required property var modelData
                    required property int index
                    objectName: "notificationAction"
                    width: Math.min(implicitWidth, content.width)
                    theme: root.theme
                    label: String(modelData.text || "").trim() || (modelData.identifier === "default" ? "Open" : root.notification.actions.length === 1 ? "Run action" : "Action " + (index + 1))
                    onActivated: modelData.invoke()
                }
            }
        }
    }
}
