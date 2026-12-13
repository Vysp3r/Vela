import QtQuick
import Quickshell
import Quickshell.Hyprland

QtObject {
    property string selectedName: ""
    readonly property var screen: Quickshell.screens.find(s => s.name === selectedName)
        || Quickshell.screens.find(s => Hyprland.focusedMonitor && s.name === Hyprland.focusedMonitor.name)
        || Quickshell.screens[0] || null
    function select() { selectedName = Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""; }
}
