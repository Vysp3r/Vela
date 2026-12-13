pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import ".."
import "../services"

Scope {
    id: root
    required property var service
    property bool animated: true
    WallpaperActivity {
        id: activity
        onEnabledChanged: if (!enabled) reconcile.stop()
        backend: Backend
        monitors: Hyprland.monitors.values
        windows: Hyprland.toplevels.values
        enabled: root.animated && root.service.enabled
            && Quickshell.screens.some(screen => root.service.entry(screen.name).type === "particles")
    }
    // Fullscreen socket events do not carry a window identity. Refresh the
    // existing native cache once per burst before deciding which output is covered.
    Timer {
        id: reconcile
        interval: 100
        onTriggered: { Hyprland.refreshMonitors(); Hyprland.refreshToplevels(); }
    }
    Connections {
        target: Hyprland
        enabled: activity.enabled
        function onRawEvent(event) {
            if (["fullscreen", "activespecial", "activespecialv2"].includes(event.name)) reconcile.restart();
        }
    }
    Variants {
        model: root.service.enabled ? Quickshell.screens : []
        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            readonly property var entry: root.service.entry(modelData.name)
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "vela-wallpaper"
            mask: Region {}
            color: entry.type === "particles" ? "#000000" : entry.color
            Loader {
                anchors.fill: parent
                active: panel.entry.type === "particles"
                sourceComponent: ParticleWallpaper { options: panel.entry.particles || ({}); animated: panel.visible && activity.animate(panel.modelData.name) }
            }
            WallpaperImage {
                anchors.fill: parent
                layout: panel.entry.mode
                outputSize: Qt.size(panel.modelData.width, panel.modelData.height)
                outputScale: panel.modelData.devicePixelRatio
                pngSize: root.service.pngSizes[panel.entry.path] || null
                source: panel.entry.type === "particles" ? "" : root.service.source(panel.entry.path)
                cache: !!panel.entry.path && panel.entry.type !== "particles"
                    && Quickshell.screens.some(screen => {
                        const other = root.service.entry(screen.name);
                        return screen.name !== panel.modelData.name && other.type !== "particles"
                            && other.path === panel.entry.path;
                    })
                onStatusChanged: root.service.reportImage(panel.modelData.name, status === Image.Error)
            }
        }
    }
}
