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
    readonly property bool busy: batch !== null
    property var batch: null
    property bool retryRead: false
    property string error: ""
    property string notice: ""
    property bool applying: false
    property bool refreshPending: false
    property bool catalogRefreshPending: false
    property var fonts: []
    function icons(entries = DesktopEntries.applications.values) {
        const names = new Set();
        for (const entry of entries) {
            const name = entry.icon;
            if (name && name.length <= 200 && name !== "." && name !== ".." && name.trim()
                    && !/[\\/\x00-\x1f\x7f-\x9f]/.test(name) && Backend.fits(name, 200))
                names.add(name);
            if (names.size === 4096) break;
        }
        return Array.from(names);
    }
    function refresh(catalogChanged = false) {
        catalogRefreshPending = catalogRefreshPending || catalogChanged;
        if (busy) {
            if (catalogChanged) batch.stale = true;
            refreshPending = true;
            return;
        }
        refreshPending = false;
        fonts = Qt.fontFamilies().slice().sort((a, b) => a.localeCompare(b));
        const selected = !!preferences.iconTheme;
        const resolve = selected || catalogRefreshPending;
        catalogRefreshPending = false;
        const names = resolve ? icons() : [];
        begin({action:"read"}, selected ? names : names.filter(name => !Quickshell.iconPath(name, true)), resolve);
    }
    function apply(fontFamily, size, theme) {
        if (busy || (fontFamily !== family && !fonts.includes(fontFamily)) || !iconThemes.some(entry => entry.id === theme)) return;
        begin({action:"apply", family:fontFamily, size, theme}, icons(), true);
    }
    function begin(params, names, resolve) {
        error = ""; notice = "";
        applying = params.action === "apply";
        retryRead = false;
        batch = {names, resolve, offset:0, paths:Object.create(null), stale:false};
        // Keep one worker (and its directory snapshot) across scoped requests.
        backend.acquire("desktop_style");
        submit(params);
    }
    function submit(params) {
        params.icons = [];
        let bytes = Backend.utf8Bytes(JSON.stringify(params));
        for (let i = batch.offset; i < batch.names.length; ++i) {
            const name = batch.names[i];
            bytes += Backend.utf8Bytes(JSON.stringify(name)) + Number(params.icons.length > 0);
            if (bytes > Backend.parameterLimit) break;
            params.icons.push(name);
        }
        batch.sent = params.icons.length;
        operation.start(params);
    }
    function finish(message) {
        error = message;
        applying = false;
        backend.release("desktop_style");
        batch = null;
        if (refreshPending) Qt.callLater(() => { if (refreshPending && !busy) refresh(); });
    }
    function receive(ok, message, data) {
        if (!ok) {
            retryRead = !backend.ready;
            finish(message);
            return;
        }
        const continuation = !!batch.metadata;
        if (!continuation) {
            batch.metadata = true;
            batch.changed = iconTheme !== data.theme;
            family = data.family;
            pointSize = data.size;
            iconTheme = data.theme;
            iconThemes = data.themes;
            loaded = true;
            if (applying) {
                preferences.fontFamily = family;
                preferences.fontPointSize = pointSize;
                preferences.iconTheme = iconTheme;
                preferences.save();
                notice = "Font and icon theme applied. Reopen applications that have not updated.";
            }
        } else if (data.theme !== iconTheme) {
            finish("Icon theme changed. Refresh appearance settings.");
            return;
        }
        if (batch.stale) { finish(""); return; }
        const count = data.processed ?? batch.sent;
        if (!Number.isInteger(count) || count < 0 || count > batch.sent
                || (!count && batch.offset < batch.names.length && continuation)) {
            finish("Invalid icon response.");
            return;
        }
        Object.assign(batch.paths, data.icons);
        batch.offset += count;
        if (batch.offset < batch.names.length) {
            submit({action:"icons", theme:iconTheme});
            return;
        }
        if (batch.resolve) iconPaths = batch.paths;
        else if (batch.changed) iconPaths = ({});
        finish("");
    }
    BackendOperation {
        id: operation
        backend: root.backend
        subsystem: "desktop_style"
        method: "appearance.style"
        onFinished: (ok, error, data) => root.receive(ok, error, data)
    }
    Connections {
        target: root.backend
        function onReadyChanged() {
            if (root.retryRead && root.backend.ready) Qt.callLater(() => {
                if (root.retryRead && !root.busy) root.refresh(true);
            });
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
            if (!root.preferences.ready) return;
            if (root.batch) root.batch.stale = true;
            catalogTimer.restart();
        }
    }
    Connections {
        target: root.preferences
        function onIconThemeChanged() {
            if (root.preferences.ready && root.preferences.iconTheme !== root.iconTheme) root.refresh(true);
        }
        function onReadyChanged() { if (root.preferences.ready) root.refresh(); }
    }
    Component.onCompleted: {
        if (preferences.ready) refresh();
        else fonts = Qt.fontFamilies().slice().sort((a, b) => a.localeCompare(b));
    }
    Component.onDestruction: if (batch) backend.release("desktop_style")
}
