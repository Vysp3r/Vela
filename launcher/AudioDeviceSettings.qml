pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    required property var theme
    required property var audioService
    required property var device
    property var card: null
    property bool expanded: false
    spacing: theme.tight
    StatusButton {
        id: expander
        objectName: "audioDeviceSettings"
        theme: root.theme
        width: parent.width
        flat: true
        label: "Device settings"
        stateMark: root.expanded ? "−" : "+"
        detail: (root.expanded ? "Collapse" : "Expand") + " settings for " + root.audioService.deviceName(root.device)
        onActivated: root.expanded = !root.expanded
    }
    Loader {
        width: parent.width
        active: root.expanded
        visible: active
        sourceComponent: Component {
            Column {
                width: parent.width
                spacing: root.theme.tight
                Text {
                    text: "Name"
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    color: root.theme.secondaryText
                }
                SettingsTextField {
                    id: nameEditor
                    objectName: "audioNameEditor"
                    theme: root.theme
                    width: parent.width
                    maximumLength: 120
                    text: root.audioService.deviceName(root.device)
                    placeholderText: root.device.description || root.device.name
                    Accessible.name: "Device name"
                    Accessible.description: "Saved when you press Enter or leave the field. Clear to restore the original name."
                    function saveName() {
                        if (text.trim() !== root.audioService.deviceName(root.device)) root.audioService.rename(root.device, text);
                        text = Qt.binding(() => root.audioService.deviceName(root.device));
                    }
                    onAccepted: saveName()
                    onEditingFinished: saveName()
                    Keys.onEscapePressed: {
                        text = Qt.binding(() => root.audioService.deviceName(root.device));
                        expander.forceActiveFocus();
                    }
                }
                Text {
                    visible: !!root.card
                    text: "Profile"
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    color: root.theme.secondaryText
                }
                SettingsComboBox {
                    objectName: "audioHardwareProfile"
                    width: parent.width
                    theme: root.theme
                    visible: !!root.card
                    model: root.card ? root.card.profiles.map(p => p.description) : []
                    currentIndex: root.card ? root.card.profiles.findIndex(p => p.name === root.card.activeProfile) : -1
                    enabled: root.audioService.ready && !root.audioService.busy
                    Accessible.name: root.audioService.deviceName(root.device) + " profile"
                    onActivated: index => root.audioService.setProfile(root.card, root.card.profiles[index].name)
                }
                Text {
                    width: parent.width
                    visible: !!root.card
                    text: "Off disables this hardware. Profiles also affect its other inputs and outputs."
                    wrapMode: Text.Wrap
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    color: root.theme.mutedText
                }
            }
        }
    }
}
