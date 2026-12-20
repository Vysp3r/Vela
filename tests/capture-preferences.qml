import QtQuick
import Quickshell
import "services"
import "osd"

ShellRoot {
    id: root
    property bool expected: Quickshell.env("VELA_TEST_COPY") === "true"
    property bool saving: Quickshell.env("VELA_TEST_SAVE") === "true"
    property double startedAt: 0
    property bool completed: false
    property bool countedDown: false
    property string openedFolder: ""
    function findItem(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children) {
            const match = findItem(child, name);
            if (match) return match;
        }
        return null;
    }
    Connections {
        target: capture
        function onRemainingSecondsChanged() {
            if (capture.screenshotPending && capture.remainingSeconds === 2) root.countedDown = true;
        }
        function onResultTextChanged() {
            if (capture.resultText !== (root.saving ? "Screenshot saved" : "Selection cancelled")) return;
            const elapsed = Date.now() - root.startedAt;
            if (elapsed < (root.saving ? 2900 : 300)) throw Error("CAPTURE_STARTED_EARLY");
            root.completed = true;
        }
    }
    Preferences { id: preferences }
    CaptureService { id: capture; preferences: preferences }
    Theme { id: theme; reducedMotion: true }
    CaptureOsd {
        id: popup
        theme: theme
        service: capture
        onOpenFolder: path => root.openedFolder = path
    }
    Timer {
        interval: 20; running: true; repeat: true
        onTriggered: {
            if (Quickshell.env("VELA_TEST_LOADER_FAILURE") === "true") {
                if (!preferences.error.includes("libexample.so.3")) return;
                if (preferences.ready || preferences.error.includes("SECRET") || !preferences.error.includes(Backend.recoveryHint))
                    throw Error("PREFERENCES_LOADER_FAIL");
                console.log("PREFERENCES_LOADER_PASS");
                Qt.quit();
                return;
            }
            if (!preferences.ready || !capture.checked || capture.busy) return;
            if (capture.optionsExpanded) throw Error("CAPTURE_DEFAULT_EXPANDED");
            if ("captureOptionsExpanded" in preferences.privateSettings()) throw Error("CAPTURE_EXPANSION_SAVED");
            if (root.saving) capture.setCopyToClipboard(root.expected);
            if (root.saving) {
                capture.setOptionsExpanded(root.expected);
                capture.setScreenshotDirectory("davs://example.test/dav/Pictures/Screenshots");
            }
            if (capture.screenshotDirectory !== "davs://example.test/dav/Pictures/Screenshots") throw Error("CAPTURE_FOLDERS_FAIL");
            if (capture.copyToClipboard !== root.expected) throw Error("CAPTURE_PREFERENCE_FAIL");
            capture.mode = "desktop";
            if (!capture.available) throw Error("CLIPBOARD_TOOL_BLOCKED_DESKTOP_CAPTURE");
            capture.mode = "region";
            if (capture.available || !capture.unavailableReason.includes("slurp")
                || capture.unavailableReason.includes("grim")) throw Error("CAPTURE_CAPABILITY_REASON_FAIL");
            capture.mode = "desktop";
            capture.delaySeconds = 3;
            capture.capture();
            if (!capture.screenshotPending || capture.remainingSeconds !== 3) throw Error("CAPTURE_COUNTDOWN_FAIL");
            capture.cancelScreenshot();
            if (capture.busy) throw Error("CAPTURE_CANCEL_FAIL");
            capture.delaySeconds = root.saving ? 3 : 0;
            root.startedAt = Date.now();
            if (root.saving) capture.capture();
            else capture.captureDirect("desktop");
            if (!root.saving && !capture.captureUiHidden) throw Error("DIRECT_CAPTURE_UI_VISIBLE");
            if (capture.request.copy !== root.expected) throw Error("CAPTURE_REQUEST_FAIL");
            stop(); finish.start();
        }
    }
    Timer {
        id: finish
        interval: root.saving ? 3700 : 900
        onTriggered: {
            if (!root.completed || capture.busy) throw Error("CAPTURE_COMPLETION_FAIL");
            if (capture.savedFolder !== (root.saving ? "/mount/WebDAV share #1" : "")) throw Error("CAPTURE_SAVED_FOLDER_FAIL");
            if (root.saving && !root.countedDown) throw Error("CAPTURE_COUNTDOWN_DID_NOT_ADVANCE");
            const folderButton = root.findItem(popup.contentItem, "showScreenshotFolder");
            if (!folderButton || folderButton.visible !== root.saving) throw Error("CAPTURE_FOLDER_BUTTON_VISIBILITY_FAIL");
            const captureButton = root.findItem(popup.contentItem, "capturePopupAction");
            if (!captureButton || !captureButton.visible) throw Error("CAPTURE_ACTION_VISIBILITY_FAIL");
            if (root.saving) {
                if (captureButton.y !== folderButton.y || captureButton.x < folderButton.x + folderButton.width
                    || captureButton.x + captureButton.width > captureButton.parent.width) throw Error("CAPTURE_ACTION_ROW_FAIL");
                folderButton.trigger();
                if (root.openedFolder !== capture.savedFolder || popup.show) throw Error("CAPTURE_OPEN_FOLDER_FAIL");
            } else {
                if (captureButton.x !== 0 || captureButton.width !== captureButton.parent.width) throw Error("CAPTURE_SINGLE_ACTION_WIDTH_FAIL");
            }
            console.log("CAPTURE_PREFERENCES_PASS"); Qt.quit();
        }
    }
}
