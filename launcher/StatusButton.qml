import QtQuick

Rectangle {
    id: root
    required property var theme
    required property string label
    property string iconName: ""
    property bool leadingIcon: false
    property url iconSource: ""
    property bool active: false
    property bool destructive: false
    // Quiet warnings suit repeated row actions and confirmation entry points.
    property bool quietDestructive: false
    property bool suggested: false
    readonly property bool filledAction: (enabled || actionBusy) && (suggested && !destructive)
    readonly property color foreground: filledAction ? theme.actionText
        : destructive ? theme.destructiveActionText
        : actionError ? theme.error
        : prominent ? theme.window : active ? theme.accent : theme.text
    property bool flat: false
    property bool prominent: false
    property bool tile: false
    property real iconSize: tile ? theme.actionTileIconSize : theme.iconSize
    property string detail: label
    property bool tooltipEnabled: true
    property string stateMark: ""
    property bool showLabel: tile || !iconName
    property var actionService: null
    property string actionKey: label
    property string busyLabel: actionService && actionService.actionBusyText ? actionService.actionBusyText : "Applying…"
    readonly property bool submitted: !!actionService && actionService.actionFeedbackKey === actionKey
    property bool startingAction: false
    readonly property bool actionBusy: submitted && !!actionService && actionService.busy
    readonly property string actionError: submitted && !!actionService ? (actionService.actionErrorText || "") : ""
    readonly property string displayLabel: actionBusy ? busyLabel : actionError ? "Failed · Retry" : label
    function trigger() {
        if (!enabled || (actionService && actionService.busy)) return;
        startingAction = true;
        if (actionService) actionService.actionFeedbackKey = actionKey;
        activated();
        startingAction = false;
    }
    Connections {
        target: root.actionService
        function onBusyChanged() {
            if (root.actionService.busy && root.submitted && !root.startingAction) root.actionService.actionFeedbackKey = "";
        }
    }
    property var navigateUp: null
    signal activated()
    height: tile ? theme.actionTileHeight : theme.controlHeight
    radius: theme.controlRadius
    color: !enabled && !actionBusy ? (flat ? "transparent" : theme.buttonBackground)
        : destructive && !quietDestructive ? (mouse.pressed ? theme.destructiveActionPressed : mouse.containsMouse ? theme.destructiveActionHover : theme.destructiveAction)
        : suggested && !destructive ? (mouse.pressed ? theme.suggestedActionPressed : mouse.containsMouse ? theme.suggestedActionHover : theme.suggestedAction)
        : prominent ? (mouse.pressed || mouse.containsMouse ? theme.secondaryText : theme.text)
        : active ? theme.selectionBackground(mouse.pressed, mouse.containsMouse)
        : mouse.pressed ? (flat ? theme.pressedOverlay : theme.buttonPressedBackground)
        : mouse.containsMouse ? (flat ? theme.hoverOverlay : theme.buttonHoverBackground)
        : flat ? "transparent" : theme.buttonBackground
    border.color: activeFocus && enabled ? theme.actionFocus
        : actionBusy ? theme.accent : actionError ? theme.error
        : theme.highContrast && !flat && !prominent ? theme.border : "transparent"
    border.width: theme.focusWidth
    Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
    activeFocusOnTab: enabled
    implicitWidth: Math.max(theme.controlHeight, tileLabel.implicitWidth + 2 * theme.normal)
    opacity: enabled || actionBusy || actionError ? 1 : theme.disabledOpacity
    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.ignored: !visible
    Accessible.focusable: enabled
    Accessible.description: detail + (actionBusy ? " · " + busyLabel : "") + (actionError ? " · " + actionError : "")
    Accessible.onPressAction: trigger()
    Keys.onReturnPressed: trigger()
    Keys.onEnterPressed: trigger()
    Keys.onSpacePressed: trigger()
    Keys.onDownPressed: event => { nextItemInFocusChain(true).forceActiveFocus(); event.accepted = true }
    Keys.onRightPressed: event => { nextItemInFocusChain(true).forceActiveFocus(); event.accepted = true }
    Keys.onUpPressed: event => { if (root.navigateUp) root.navigateUp(); else nextItemInFocusChain(false).forceActiveFocus(); event.accepted = true }
    Keys.onLeftPressed: event => { nextItemInFocusChain(false).forceActiveFocus(); event.accepted = true }
    Image {
        objectName: "statusButtonIcon"
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.tile ? -(tileLabel.implicitHeight + root.theme.normal) / 2 : 0
        visible: !!root.iconName
        width: root.iconSize
        height: width
        sourceSize: Qt.size(width, height)
        source: root.iconName ? (root.filledAction ? "../icons/" + root.iconName + ".svg" : root.prominent ? "../icons/" + (root.theme.lightTheme ? "" : "light/") + root.iconName + ".svg" : root.theme.iconPath(root.iconName)) : ""
        fillMode: Image.PreserveAspectFit
    }
    AppIcon {
        objectName: "statusButtonLeadingIcon"
        anchors.left: parent.left
        anchors.leftMargin: root.theme.normal
        anchors.verticalCenter: parent.verticalCenter
        width: root.iconSize
        height: width
        visible: root.leadingIcon
        lightTheme: root.theme.lightTheme
        iconSource: root.iconSource
    }
    Text {
        id: tileLabel
        objectName: "statusButtonLabel"
        font.family: root.theme.fontFamily
        anchors.centerIn: parent
        anchors.verticalCenterOffset: root.tile && root.iconName ? (root.iconSize + root.theme.normal) / 2 : 0
        visible: root.showLabel
        anchors.horizontalCenterOffset: root.leadingIcon ? (root.iconSize + root.theme.tight) / 2 : 0
        width: Math.max(0, parent.width - (root.leadingIcon ? 2 * root.theme.normal + root.iconSize + root.theme.tight : 2 * root.theme.tight))
        text: root.displayLabel
        textFormat: Text.PlainText
        color: !root.enabled && !root.actionBusy ? root.theme.text : root.foreground
        font.pixelSize: root.tile ? root.theme.bodyText : root.theme.smallText
        elide: Text.ElideRight
        horizontalAlignment: root.leadingIcon ? Text.AlignLeft : Text.AlignHCenter
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onClicked: { root.forceActiveFocus(Qt.MouseFocusReason); root.trigger() }
    }
    Text { textFormat: Text.PlainText; font.family: root.theme.fontFamily; anchors { right: parent.right; top: parent.top; margins: root.theme.tight } text: root.stateMark; color: root.theme.secondaryText; font.pixelSize: root.theme.smallText }
    ShellToolTip {
        objectName: "statusButtonToolTip"
        theme: root.theme
        readonly property bool hasDetail: !!root.detail && root.detail !== root.label && root.detail !== root.displayLabel
        text: root.actionError ? root.detail + " · " + root.actionError
            : hasDetail ? root.detail : root.displayLabel
        visible: root.tooltipEnabled && !!text && (mouse.containsMouse || root.activeFocus)
            && (!!root.actionError || hasDetail || !tileLabel.visible || tileLabel.truncated)
    }
}
