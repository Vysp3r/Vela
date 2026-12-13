import QtQuick

Rectangle {
    id: root
    required property var theme
    required property string title
    property real titleSize: theme.bodyText
    property string subtitle: ""
    property string iconName: ""
    property string appIconSource: ""
    property real iconTileSize: theme.extraLarge * theme.uiScale
    readonly property bool hasIcon: !!iconName || !!appIconSource
    property string badge: ""
    property bool highlighted: false
    property string actionLabel: ""
    property bool actionEnabled: true
    property bool actionToggle: false
    property bool actionChecked: false
    property alias switchObjectName: toggle.objectName
    property var actionService: null
    property string actionKey: title
    property string actionBusyLabel: actionService && actionService.actionBusyText ? actionService.actionBusyText : "Applying…"
    property string settingsLabel: ""
    property bool settingsActive: false
    property alias trailingActions: trailing.data
    property bool expanded: false
    property alias expandedContent: expandedBody.data
    signal settingsActivated()
    function focusSettings() { settings.forceActiveFocus(); }
    signal activated()
    readonly property real headerHeight: Math.max(theme.controlHeight, hasIcon ? iconTileSize : 0,
        words.implicitHeight, action.height, trailing.height) + 2 * theme.normal
    implicitHeight: headerHeight + (expanded ? expandedBody.implicitHeight + theme.normal : 0)
    height: implicitHeight
    radius: theme.cardRadius
    color: theme.card
    border.color: highlighted ? theme.popoverBorder : theme.border

    Item {
        id: header
        width: parent.width
        height: root.headerHeight
        Rectangle {
            id: iconTile
            anchors { left: parent.left; leftMargin: root.theme.normal; verticalCenter: parent.verticalCenter }
            width: root.hasIcon ? root.iconTileSize : 0
            height: root.iconTileSize
            visible: root.hasIcon
            radius: root.theme.controlRadius
            color: root.appIconSource ? "transparent" : root.highlighted ? root.theme.accentSurface : root.theme.popover
            AppIcon {
                objectName: "detailCardIcon"
                lightTheme: root.theme.lightTheme
                anchors.centerIn: parent
                width: root.appIconSource ? parent.width : root.theme.iconSize; height: width
                iconSource: root.appIconSource || (root.iconName ? "../icons/" + root.iconName + ".svg" : "")
            }
        }
        Column {
            id: words
            anchors {
                left: iconTile.right; leftMargin: root.hasIcon ? root.theme.normal : 0
                right: trailing.visible ? trailing.left : settings.visible ? settings.left : toggle.visible ? toggle.left : action.visible ? action.left : parent.right; rightMargin: root.theme.normal
                verticalCenter: parent.verticalCenter
            }
            spacing: root.theme.tight
            Text {
                font.family: root.theme.fontFamily
                width: parent.width
                text: root.title
                textFormat: Text.PlainText
                color: root.theme.text
                font.pixelSize: root.titleSize
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            SettingsDescription {
                theme: root.theme
                visible: !!text
                text: root.subtitle
            }
            SettingsDescription {
                theme: root.theme
                visible: !!text
                text: root.badge
                color: root.highlighted ? root.theme.success : root.theme.mutedText
            }
        }
        StatusButton {
            id: settings
            anchors { right: toggle.visible ? toggle.left : action.visible ? action.left : parent.right; rightMargin: (toggle.visible || action.visible) ? root.theme.tight : root.theme.normal; verticalCenter: parent.verticalCenter }
            width: root.theme.controlHeight
            visible: !!root.settingsLabel
            theme: root.theme
            label: root.settingsLabel
            iconName: "emblem-system-symbolic"
            flat: true
            active: root.settingsActive
            Accessible.checkable: true
            Accessible.checked: root.settingsActive
            onActivated: root.settingsActivated()
        }
        StatusButton {
            id: action
            anchors { right: parent.right; rightMargin: root.theme.normal; verticalCenter: parent.verticalCenter }
            width: Math.min(150 * root.theme.uiScale, root.width * 0.3)
            visible: !!root.actionLabel && !root.actionToggle
            theme: root.theme
            label: root.actionLabel
            actionService: root.actionService
            actionKey: root.actionKey
            busyLabel: root.actionBusyLabel
            enabled: root.actionEnabled
            onActivated: root.activated()
        }

        Row {
            id: trailing
            anchors {
                right: settings.visible ? settings.left : toggle.visible ? toggle.left : action.visible ? action.left : parent.right
                rightMargin: settings.visible || toggle.visible || action.visible ? root.theme.tight : root.theme.normal
                verticalCenter: parent.verticalCenter
            }
            spacing: root.theme.tight
            visible: children.length > 0
        }

        SettingsSwitch {
            id: toggle
            anchors { right: parent.right; rightMargin: root.theme.normal; verticalCenter: parent.verticalCenter }
            width: root.theme.switchWidth
            theme: root.theme
            visible: !!root.actionLabel && root.actionToggle
            enabled: root.actionEnabled
            checked: root.actionChecked
            Accessible.name: root.actionLabel
            onClicked: root.activated()
        }
    }
    Column {
        id: expandedBody
        objectName: "detailCardExpandedContent"
        x: root.theme.normal
        y: header.height
        width: parent.width - 2 * root.theme.normal
        spacing: root.theme.normal
        visible: root.expanded
    }
}
