pragma ComponentBehavior: Bound
import QtQuick

Row {
    id: root
    required property var theme
    required property var node
    required property string deviceName
    readonly property bool usable: !!node && node.ready && !!node.audio
    width: parent.width
    spacing: root.theme.normal
    StatusButton {
        id: mute
        objectName: "audioMute"
        width: root.theme.controlHeight
        theme: root.theme
        enabled: root.usable
        active: root.usable && root.node.audio.muted
        label: active ? "Unmute" : "Mute"
        iconName: root.theme.volumeIcon(root.usable ? root.node.audio.volume : 0, active)
        detail: label + " · " + root.deviceName
        onActivated: root.node.audio.muted = !root.node.audio.muted
    }
    SettingsSlider {
        id: volume
        theme: root.theme
        subdued: mute.active
        width: Math.max(0, parent.width - mute.width - level.width - 2 * parent.spacing)
        height: root.theme.controlHeight
        enabled: root.usable
        from: 0; to: 1; stepSize: 0.01
        value: root.usable ? root.node.audio.volume : 0
        onMoved: if (root.usable) root.node.audio.volume = value
        Accessible.name: root.deviceName + " volume"
        Keys.onDownPressed: nextItemInFocusChain(true).forceActiveFocus()
        Keys.onUpPressed: nextItemInFocusChain(false).forceActiveFocus()
    }
    Text {
        id: level
        width: Math.max(48 * root.theme.uiScale, implicitWidth)
        height: root.theme.controlHeight
        verticalAlignment: Text.AlignVCenter
        horizontalAlignment: Text.AlignRight
        text: root.usable ? Math.round(root.node.audio.volume * 100) + "%" : "—"
        font.family: root.theme.fontFamily
        font.pixelSize: root.theme.smallText
        color: mute.active ? root.theme.mutedText : root.theme.secondaryText
    }
}
