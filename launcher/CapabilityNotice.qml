pragma ComponentBehavior: Bound
import QtQuick
Column {
    id: root
    required property var theme
    required property var integrations
    required property var appState
    required property string capability
    spacing: theme.tight
    readonly property var entry: integrations ? integrations.entry(capability) : ({})
    readonly property bool needsAttention: ["Missing software", "Needs configuration"].includes(entry.status)
    visible: !!integrations && needsAttention
    Component.onCompleted: if (integrations) integrations.refresh()
    SettingsDescription { theme: root.theme; text: root.entry.status === "Missing software" ? "Additional software is needed for this feature." : "This feature needs setup." }
    StatusButton {
        width: parent.width; theme: root.theme; label: "Review setup"
        onActivated: { root.integrations.setup.open(root.capability); }
    }
}
