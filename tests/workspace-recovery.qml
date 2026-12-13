import QtQuick
import Quickshell
import Quickshell.Hyprland
import "services"

ShellRoot {
    id: test
    property int step: 0
    property var originalPreview: null
    readonly property var monitor: windows.monitorByName("DP-1")
    WindowService { id: windows; workspaceBackend: Backend }
    Connections {
        target: Backend
        function onResponse(id, ok, error, data) {
            if (ok && data.unchanged === true && data.revision === windows.previewRevision
                    && data.windows === undefined && windows.workspacePreviewsVisible)
                console.log("WORKSPACE_FIXTURE_UNCHANGED");
        }
    }
    WorkspaceFeedback {
        id: feedback
        initialDelay: 100
        current: test.monitor?.activeWorkspace?.name || ""
    }
    Timer {
        interval: 20
        repeat: true
        running: true
        onTriggered: {
            const current = feedback.current;
            if (test.step === 0 && feedback.initialized && windows.workspaceSnapshot
                    && current === "1" && Hyprland.focusedWorkspace?.name === "1") {
                test.step++;
                console.log("WORKSPACE_FIXTURE_READY");
            } else if (test.step === 1 && current === "2" && feedback.showing) {
                if (Hyprland.focusedWorkspace?.name !== "1"
                        || windows.workspacesForMonitor("DP-1").map(w => w.name).join() !== "2,3"
                        || !windows.cycleWorkspace("DP-1", current, 1)) {
                    console.error("WORKSPACE_FIXTURE_WRONG_MODEL"); Qt.exit(1); return;
                }
                test.step++;
                windows.setWorkspacePreviewVisible("fixture", true);
                windows.setWorkspacePreviewVisible("other-fixture", true);
            } else if (test.step === 2 && windows.previewWindows.length === 1) {
                test.originalPreview = windows.previewWindows[0];
                if (test.originalPreview.workspace.name !== "2"
                        || test.originalPreview.lastIpcObject.title !== undefined
                        || Backend.subscribers.display_reads !== 1) {
                    console.error("WORKSPACE_FIXTURE_WRONG_PREVIEW"); Qt.exit(1); return;
                }
                windows.setWorkspacePreviewVisible("other-fixture", false);
                test.step++;
                console.log("WORKSPACE_FIXTURE_PREVIEW");
            } else if (test.step === 3 && windows.previewWindows[0]?.lastIpcObject.size[0] === 640) {
                if (windows.previewWindows[0] !== test.originalPreview) {
                    console.error("WORKSPACE_FIXTURE_RECREATED_PREVIEW"); Qt.exit(1); return;
                }
                test.step++;
                console.log("WORKSPACE_FIXTURE_RESIZED");
            } else if (test.step === 4 && windows.previewWindows.length === 0) {
                test.step++;
                windows.setWorkspacePreviewVisible("fixture", false);
                if (Backend.subscribers.display_reads) {
                    console.error("WORKSPACE_FIXTURE_LEAKED_PREVIEW_SUBSCRIPTION"); Qt.exit(1); return;
                }
                console.log("WORKSPACE_FIXTURE_CLOSED");
            } else if (test.step === 5 && current === "3") {
                console.log("WORKSPACE_FIXTURE_RECONNECTED");
                Qt.quit();
            }
        }
    }
}
