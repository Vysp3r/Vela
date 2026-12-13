import QtQuick
QtObject {
    property int settingsSection: 0
    property string settingsDestination: "connectivity"
    property string settingsAnchor: ""
    // Incrementing also delivers requests for the destination already on screen.
    property int settingsRequest: 0
    function openSettings(destination, anchor) {
        settingsDestination = destination || "connectivity";
        settingsAnchor = anchor || "";
        settingsRequest++;
        activePopover = "Settings";
    }
    property bool launcherOpen: false
    property string searchText: ""
    property string activePopover: ""
    property int selectedIndex: 0
}
