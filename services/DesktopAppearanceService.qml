import QtQuick
import Quickshell

Scope {
    id: root
    required property var preferences
    property var backend: Backend
    property var iconThemes: []
    property var iconPaths: ({})
    property string family: ""
    property real pointSize: 11
    property string iconTheme: ""
    property bool loaded: false
    readonly property bool busy: operation.busy
    property string error: ""
    property string notice: ""
    property bool applying: false
    property bool refreshPending: false
    property bool catalogRefreshPending: false
    property bool refreshingIconPaths: false
    property var fonts: Qt.fontFamilies().slice().sort((a, b) => a.localeCompare(b))
    function icons() {
        return [...new Set(DesktopEntries.applications.values.map(entry => entry.icon).filter(icon => !!icon && icon.length <= 200
            && icon !== "." && icon !== ".." && !/[\\/\x00-\x1f\x7f-\x9f]/.test(icon)))].slice(0, 4096);
    }
    function refresh(catalogChanged = false) {
        catalogRefreshPending = catalogRefreshPending || catalogChanged;
        if (busy) {
            refreshPending = true;
            return;
        }
        refreshPending = false;
        fonts = Qt.fontFamilies().slice().sort((a, b) => a.localeCompare(b));
        error = ""; notice = "";
        applying = false;
        const selectedTheme = !!preferences.iconTheme;
        refreshingIconPaths = selectedTheme || catalogRefreshPending;
        catalogRefreshPending = false;
        const names = refreshingIconPaths ? icons() : [];
        operation.start({action: "read", icons: selectedTheme ? names
            : names.filter(name => !Quickshell.iconPath(name, true))});
    }
    function apply(fontFamily, size, theme) {
        if (busy || (fontFamily !== family && !fonts.includes(fontFamily)) || !iconThemes.some(entry => entry.id === theme)) return;
        error = ""; notice = "";
        applying = true;
        operation.start({action: "apply", icons: icons(), family: fontFamily, size: size, theme: theme});
    }
    BackendOperation {
        id: operation
        backend: root.backend
        subsystem: "desktop_style"
        method: "appearance.style"
        onFinished: (ok, error, data) => {
            const applied = root.applying;
            const refreshedIconPaths = root.refreshingIconPaths;
            root.applying = false;
            root.refreshingIconPaths = false;
            root.error = ok ? "" : error;
            if (root.refreshPending) Qt.callLater(() => {
                if (root.refreshPending) root.refresh();
            });
            if (!ok) return;
            const themeChanged = root.iconTheme !== data.theme;
            root.family = data.family;
            root.pointSize = data.size;
            root.iconTheme = data.theme;
            root.iconThemes = data.themes;
            if (applied || refreshedIconPaths) root.iconPaths = data.icons;
            else if (themeChanged) root.iconPaths = ({});
            root.loaded = true;
            if (applied) {
                root.preferences.fontFamily = root.family;
                root.preferences.fontPointSize = root.pointSize;
                root.preferences.iconTheme = root.iconTheme;
                root.preferences.save();
                root.notice = "Font and icon theme applied. Reopen applications that have not updated.";
            }
        }
    }
    Timer {
        id: catalogTimer
        // The desktop entry may be installed before its icon files.
        interval: 1000
        onTriggered: if (root.preferences.ready) root.refresh(true)
    }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() {
            if (root.preferences.ready) catalogTimer.restart();
        }
    }
    Connections {
        target: root.preferences
        function onReadyChanged() { if (root.preferences.ready) root.refresh(); }
    }
    Component.onCompleted: if (preferences.ready) refresh()
}
