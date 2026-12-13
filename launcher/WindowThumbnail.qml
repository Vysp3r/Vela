import QtQuick
import Quickshell

// Do not capture window pixels here. Hyprland 0.56.2 dereferences a missing
// monitor during toplevel export; client-side checks cannot close that race.
Item {
    id: root
    required property var theme
    property string appId: ""
    readonly property var entry: appId ? DesktopEntries.heuristicLookup(appId) : null
    AppIcon {
        anchors.centerIn: parent
        width: Math.max(0, Math.min(48, parent.width - 8, parent.height - 8))
        height: width
        lightTheme: root.theme.lightTheme
        iconSource: root.entry && root.entry.icon ? Quickshell.iconPath(root.entry.icon, true) : ""
    }
}
