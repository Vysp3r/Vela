import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var settings: ({version: 1, enabled: false, displays: {"*": {path: "", color: "#000000", mode: "fill"}}})
    property string actionFeedbackKey: ""
    property var saveErrors: ({})
    readonly property string actionErrorText: Object.keys(saveErrors).map(name => (name === "*" ? "Default wallpaper" : name) + ": " + saveErrors[name]).join("\n")
    property string actionBusyText: "Saving…"
    property string loadError: ""
    property var request: ({action: "load"})
    property var imageErrors: ({})
    property var pngSizes: ({})
    property bool ready: false
    property var backendCommand: [Quickshell.shellPath(".local/bin/vela-backend"), "wallpaper"]
    property int operationTimeout: 10000
    property bool timedOut: false
    readonly property bool busy: worker.running
    readonly property bool enabled: settings.enabled
    signal saved()

    readonly property string imageErrorText: Object.keys(imageErrors).map(name => name + ": " + imageErrors[name]).join("\n")
    property var pendingEdits: ({})
    property int editSequence: 0
    readonly property bool saveFailed: Object.keys(saveErrors).length > 0
    readonly property bool hasPending: Object.keys(pendingEdits).length > 0
    function storedEntry(name) {
        const edit = pendingEdits[name];
        if (edit) return edit.inherit && name !== "*" ? storedEntry("*") : edit.value;
        return settings.displays[name] || (name !== "*" ? storedEntry("*") : settings.displays["*"]);
    }
    function inherits(name) {
        return name !== "*" && (pendingEdits[name] ? pendingEdits[name].inherit : !settings.displays[name]);
    }
    function entry(name) { return settings.displays[name] || settings.displays["*"]; }
    function source(path) { return path ? "file://" + path.split("/").map(encodeURIComponent).join("/") : ""; }
    function reportImage(name, failed) {
        const errors = Object.assign({}, imageErrors);
        if (failed) errors[name] = "Image could not be decoded; showing the background color.";
        else delete errors[name];
        imageErrors = errors;
    }
    function save(name, value, inherit) {
        if (!ready) return;
        pendingEdits = Object.assign({}, pendingEdits, {[name]: {
            value: JSON.parse(JSON.stringify(value)), inherit: inherit, sequence: ++editSequence
        }});
        const errors = Object.assign({}, saveErrors); delete errors[name]; saveErrors = errors;
        saveDelay.restart();
    }
    function flush() {
        if (busy || !ready) return;
        const name = Object.keys(pendingEdits).find(key => !saveErrors[key]);
        if (name === undefined) return;
        const edit = pendingEdits[name];
        const next = JSON.parse(JSON.stringify(settings));
        next.enabled = true;
        if (edit.inherit && name !== "*") delete next.displays[name];
        else next.displays[name] = edit.value;
        request = {action: "save", settings: next, target: name, sequence: edit.sequence};
        deadline.restart();
        worker.running = true;
    }
    function retrySave() { saveErrors = ({}); flush(); }
    Timer { id: saveDelay; interval: 180; onTriggered: root.flush() }
    function reload() {
        if (busy) return;
        request = {action: "load"};
        loadError = "";
        // Reload is explicit recovery after a timeout, including an uncertain save.
        saveErrors = ({});
        deadline.restart();
        worker.running = true;
    }
    Component.onCompleted: reload()
    Timer {
        id: deadline
        interval: root.operationTimeout
        onTriggered: {
            root.timedOut = true;
            const message = "Wallpaper settings timed out. Retry loading before saving again.";
            root.ready = false;
            root.loadError = message;
            if (root.request.action === "save") root.saveErrors = Object.assign({}, root.saveErrors, {[root.request.target]: message});
            worker.signal(9);
        }
    }
    Process {
        id: worker
        command: root.backendCommand
        environment: Backend.loaderEnvironment
        property string missingLibrary: ""
        stderr: SplitParser { onRead: data => {
            const library = Backend.loaderLibrary(data);
            if (library) worker.missingLibrary = library;
        } }
        stdinEnabled: true
        onStarted: {
            missingLibrary = "";
            root.timedOut = false;
            deadline.restart();
            write(JSON.stringify(root.request) + "\n");
        }
        stdout: StdioCollector { id: output }
        onExited: code => {
            deadline.stop();
            if (root.timedOut) return;
            try {
                if (!output.text.trim()) throw new Error(Backend.startupError(missingLibrary));
                const value = JSON.parse(output.text);
                if (code !== 0 || value.error) throw new Error(value.error || "Wallpaper settings unavailable.");
                if (root.request.action === "save") {
                    const rest = Object.assign({}, root.pendingEdits);
                    if (rest[root.request.target] && rest[root.request.target].sequence === root.request.sequence)
                        delete rest[root.request.target];
                    root.pendingEdits = rest;
                }
                // Wallpaper is always managed once a valid store has loaded.
                // Keep the legacy field compatible with existing backend versions;
                // loading an old disabled store does not rewrite private settings.
                root.pngSizes = value.pngSizes || ({});
                root.settings = Object.assign({}, value.settings, {enabled: true});
                root.ready = true;
                root.loadError = "";
                if (root.request.action === "save") root.saved();
            } catch (error) {
                if (root.request.action === "load") root.loadError = String(error);
                else root.saveErrors = Object.assign({}, root.saveErrors, {[root.request.target]: String(error)});
            }
            if (root.hasPending) saveDelay.restart();
        }
    }
}
