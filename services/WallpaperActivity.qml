import QtQuick

// Shared rendering policy only. Wallpaper choices remain in WallpaperService.
QtObject {
    id: root
    property bool enabled: false
    required property var backend
    property var monitors: []
    property var windows: []
    property bool held: false
    property bool sessionPaused: false
    readonly property var coveredOutputs: enabled ? monitors.filter(monitor => {
        const workspace = monitor.activeWorkspace;
        if (!workspace) return false;
        // hasFullscreen also includes maximized windows: require true fullscreen.
        // A visible special workspace may expose the wallpaper around its windows.
        if (monitor.lastIpcObject && monitor.lastIpcObject.specialWorkspace
            && monitor.lastIpcObject.specialWorkspace.id !== 0) return false;
        return windows.some(window => window.monitor === monitor && window.workspace === workspace
            && window.lastIpcObject && window.lastIpcObject.fullscreen === 2);
    }).map(monitor => monitor.name) : []
    function animate(name) { return enabled && !sessionPaused && !coveredOutputs.includes(name); }
    function sync() {
        if (enabled === held) return;
        held = enabled;
        if (held) backend.acquire("animation");
        else { backend.release("animation"); sessionPaused = false; }
    }
    onEnabledChanged: sync()
    Component.onCompleted: sync()
    Component.onDestruction: if (held) backend.release("animation")
    property Connections updates: Connections {
        target: root.backend
        function onState(name, data) {
            if (name === "animation" && root.held) root.sessionPaused = data.locked === true || data.active === false;
        }
        function onUnavailable(name) {
            // Do not leave the wallpaper frozen after a lost session observer.
            if (name === "animation") root.sessionPaused = false;
        }
    }
}
