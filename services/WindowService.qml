import QtQuick
import Quickshell.Hyprland
import "WindowLogic.js" as Logic
import "WorkspaceLogic.js" as WorkspaceLogic

QtObject {
    id: root
    property bool enabled: false
    property var windows: Hyprland.toplevels.values
    property var monitors: workspaceSnapshot ? workspaceSnapshot.monitors : Hyprland.monitors.values
    property var workspaces: workspaceSnapshot ? workspaceSnapshot.workspaces : Hyprland.workspaces.values
    property var workspaceBackend: null
    property var workspaceSnapshot: null
    property var backendPreviewWindows: []
    property string previewRevision: ""
    readonly property var previewWindows: workspaceSnapshot ? backendPreviewWindows : windows
    property bool usingLua: Hyprland.usingLua
    property var dispatch: request => Hyprland.dispatch(request)
    property var refreshToplevels: () => Hyprland.refreshToplevels()
    property var workspacePreviewOwners: []
    readonly property bool workspacePreviewsVisible: workspacePreviewOwners.length > 0
    // Keep the shared read worker subscribed across requests while a popup is visible.
    onWorkspacePreviewsVisibleChanged: {
        if (!workspaceBackend) return;
        if (workspacePreviewsVisible) workspaceBackend.acquire("display_reads");
        else {
            previewOperation.cancel();
            workspaceBackend.release("display_reads");
        }
    }
    // Hyprland's events do not carry resize/reflow geometry. One shared
    // snapshot timer serves every visible switcher and stops entirely when hidden.
    property Timer workspacePreviewRefresh: Timer {
        interval: 200
        repeat: true
        triggeredOnStart: true
        running: root.workspacePreviewsVisible
        onTriggered: {
            if (root.workspaceSnapshot) previewOperation.start({revision: root.previewRevision});
            else root.refreshWindows();
        }
    }
    property Connections workspaceEvents: Connections {
        target: root.workspaceBackend
        function onEvent(name, data) {
            if (name !== "display" || data.workspaceSnapshot === undefined) return;
            root.workspaceSnapshot = data.workspaceSnapshot;
        }
        function onUnavailable(name) {
            if (name === "display") {
                root.previewOperation.cancel();
                root.workspaceSnapshot = null;
            }
        }
    }
    Component.onCompleted: if (workspaceBackend) workspaceBackend.acquire("display")
    Component.onDestruction: {
        if (!workspaceBackend) return;
        if (workspacePreviewsVisible) workspaceBackend.release("display_reads");
        workspaceBackend.release("display");
    }
    property BackendOperation previewOperation: BackendOperation {
        backend: root.workspaceBackend
        subsystem: "display_reads"
        method: "display.preview"
        onFinished: (ok, error, data) => {
            // The backend signal can expose the list as a Qt sequence.
            if (ok && root.workspaceSnapshot && root.workspacePreviewsVisible && data.windows) {
                root.updatePreviews(data.windows);
                root.previewRevision = typeof data.revision === "string" ? data.revision : "";
            }
        }
    }
    property Component previewWindow: Component {
        QtObject {
            required property string address
            property string workspaceName: ""
            readonly property var workspace: ({name: workspaceName})
            property var lastIpcObject: ({})
            readonly property bool activated: lastIpcObject.focusIndex === 0
        }
    }
    function updatePreviews(windows) {
        const previous = new Map(backendPreviewWindows.map(w => [w.address, w]));
        const next = windows.map(data => {
            const window = previous.get(data.address) || previewWindow.createObject(root, {address: data.address});
            previous.delete(data.address);
            window.workspaceName = data.workspace.name;
            if (JSON.stringify(window.lastIpcObject) !== JSON.stringify(data)) window.lastIpcObject = data;
            return window;
        });
        if (next.length !== backendPreviewWindows.length || next.some((w, i) => w !== backendPreviewWindows[i]))
            backendPreviewWindows = next;
        for (const window of previous.values()) window.destroy();
    }
    readonly property bool available: monitors.length > 0
    readonly property bool previewsAllowed: enabled
    onEnabledChanged: if (enabled) refreshWindows()
    function find(address) { return windows.find(w => w.address === address) || null; }
    function appId(window) { return Logic.appId(window); }
    function activate(address) {
        const w = find(address);
        if (!w || !w.wayland) return false;
        w.wayland.activate();
        return true;
    }
    function closeWindow(address) {
        const w = find(address);
        if (!w || !w.wayland) return false;
        w.wayland.close();
        return true;
    }
    function activateWorkspace(name) {
        const w = workspaces.find(item => item.name === name);
        if (!w) return false;
        dispatch(WorkspaceLogic.activationRequest(w, usingLua));
        return true;
    }
    function workspacesForMonitor(name) {
        return WorkspaceLogic.forMonitor(workspaces, name);
    }
    function monitorByName(name) { return monitors.find(item => item.name === name) || null; }
    function cycleWorkspace(monitorName, current, direction) {
        const destination = WorkspaceLogic.adjacent(workspacesForMonitor(monitorName), current, direction);
        return destination ? activateWorkspace(destination.name) : false;
    }
    function setWorkspacePreviewVisible(owner, visible) {
        if (visible && !workspacePreviewOwners.includes(owner))
            workspacePreviewOwners = workspacePreviewOwners.concat([owner]);
        else if (!visible && workspacePreviewOwners.includes(owner))
            workspacePreviewOwners = workspacePreviewOwners.filter(item => item !== owner);
    }
    function refreshWindows() { refreshToplevels(); }
    function moveWindow(address, name) {
        if (!find(address)) return false;
        const destination = workspaces.find(w => w.name === name);
        const request = Logic.moveRequest(address, destination, usingLua);
        if (!request) return false;
        dispatch(request);
        return true;
    }
}
