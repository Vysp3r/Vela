import QtQuick

Column {
    id: root
    required property var theme
    property string errorMessage: ""
    SettingsDescription { theme: root.theme; text: root.errorMessage; visible: !!text; color: root.theme.error }
    property string pendingAction: ""
    readonly property string actionLabel: pendingAction === "logout" ? "Log Out"
        : pendingAction === "restart" ? "Restart" : "Shut Down"
    signal actionRequested(string action)
    spacing: theme.section

    function cancelPending() {
        if (!pendingAction) return false;
        const previous = pendingAction;
        pendingAction = "";
        Qt.callLater(() => {
            for (let i = 0; i < endActions.count; i++) {
                const button = endActions.itemAt(i);
                if (button.modelData.action === previous) button.forceActiveFocus();
            }
        });
        return true;
    }
    function requestConfirmation(action) {
        pendingAction = action;
        Qt.callLater(() => cancelButton.forceActiveFocus());
    }

    Column {
        visible: !root.pendingAction
        width: parent.width
        spacing: root.theme.normal
        Text {
            width: parent.width
            text: "Keep your session"
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.smallText
            color: root.theme.secondaryText
        }
        Row {
            width: parent.width
            spacing: root.theme.normal
            StatusButton {
                width: (parent.width - parent.spacing) / 2
                theme: root.theme
                label: "Lock"
                tile: true
                iconName: "system-lock-screen-symbolic"
                detail: "Lock the screen. Your apps keep running."
                onActivated: root.actionRequested("lock")
            }
            StatusButton {
                width: (parent.width - parent.spacing) / 2
                theme: root.theme
                label: "Suspend"
                tile: true
                iconName: "weather-clear-night-symbolic"
                detail: "Put the computer to sleep and resume your session later."
                onActivated: root.actionRequested("suspend")
            }
        }
        Text {
            width: parent.width
            topPadding: root.theme.tight
            text: "End your session"
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.smallText
            color: root.theme.secondaryText
        }
        Row {
            width: parent.width
            spacing: root.theme.normal
            Repeater {
                id: endActions
                model: [
                    {label: "Log Out…", action: "logout", icon: "system-log-out-symbolic"},
                    {label: "Restart…", action: "restart", icon: "system-reboot-symbolic"},
                    {label: "Shut Down…", action: "shutdown", icon: "system-shutdown-symbolic"}
                ]
                StatusButton {
                    required property var modelData
                    objectName: "power-" + modelData.action
                    width: (parent.width - 2 * parent.spacing) / 3
                    theme: root.theme
                    label: modelData.label
                    tile: true
                    iconName: modelData.icon
                    detail: label + " · Confirmation required"
                    onActivated: root.requestConfirmation(modelData.action)
                }
            }
        }
    }
    Column {
        visible: !!root.pendingAction
        width: parent.width
        spacing: root.theme.section
        Text {
            width: parent.width
            text: root.actionLabel + "?"
            color: root.theme.text
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.headingText
            font.weight: Font.DemiBold
        }
        Text {
            width: parent.width
            text: (root.pendingAction === "logout" ? "This will close your apps and return to the login screen."
                : root.pendingAction === "restart" ? "This will close your apps and restart the computer."
                : "This will close your apps and turn off the computer.")
                + "\n\nSave your work first. Unsaved changes may be lost."
            color: root.theme.secondaryText
            font.family: root.theme.fontFamily
            font.pixelSize: root.theme.bodyText
            wrapMode: Text.Wrap
        }
        Row {
            width: parent.width
            spacing: root.theme.normal
            StatusButton {
                id: cancelButton
                objectName: "power-cancel"
                width: (parent.width - parent.spacing) / 2
                theme: root.theme
                label: "Cancel"
                onActivated: root.cancelPending()
            }
            StatusButton {
                objectName: "power-confirm"
                width: (parent.width - parent.spacing) / 2
                theme: root.theme
                label: root.actionLabel
                destructive: true
                onActivated: { if (root.pendingAction) root.actionRequested(root.pendingAction); }
            }
        }
    }
}
