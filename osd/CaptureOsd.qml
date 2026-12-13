import QtQuick
import Quickshell
import Quickshell.Wayland
import "../services"
import "../launcher"

PanelWindow {
    id: root
    required property var theme
    required property var service
    signal openCapture()
    signal openFolder(string path)
    property bool show: false
    PopupMonitor { id: popupMonitor }
    screen: popupMonitor.screen
    FadeVisibility { id: visibilityState; theme: root.theme; shown: !root.service.captureUiHidden && (root.show || root.service.screenshotPending); immediate: root.service.captureUiHidden }
    visible: visibilityState.presenting
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: visibilityState.shown ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None
    WlrLayershell.namespace: "vela-capture"
    mask: Region { item: visibilityState.shown ? captureContent : null }
    aboveWindows: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { bottom: true }
    implicitWidth: 420 * theme.uiScale
    implicitHeight: content.implicitHeight + theme.normal * 2 + theme.section
    Timer { id: hideTimer; interval: 6000; onTriggered: root.show = false }
    Connections {
        target: root.service
        function onCaptureStarting() { popupMonitor.select(); root.show = false; hideTimer.stop(); }
        function onCaptureCompleted() { popupMonitor.select(); root.show = true; hideTimer.restart(); }
    }
    Rectangle {
        id: captureContent
        Keys.onEscapePressed: event => {
            if (root.service.screenshotPending) root.service.cancelScreenshot();
            else root.show = false;
            event.accepted = true;
        }
        opacity: visibilityState.opacity
        enabled: visibilityState.shown
        anchors.fill: parent
        anchors.bottomMargin: root.theme.section
        color: root.theme.popover
        radius: root.theme.windowRadius
        border.color: root.theme.popoverBorder
        Column {
            id: content
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: root.theme.normal }
            spacing: root.theme.tight
            Text {
                width: parent.width
                text: root.service.screenshotPending
                    ? "Taking screenshot in " + root.service.remainingSeconds + " s…"
                    : root.service.error || root.service.resultText
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                color: root.service.error ? root.theme.error : root.theme.text
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.bodyText
            }
            Flow {
                id: actions
                width: parent.width
                spacing: root.theme.tight
                readonly property bool showFolder: !root.service.screenshotPending && !!root.service.savedFolder
                readonly property real halfWidth: Math.floor((width - spacing) / 2)
                readonly property real buttonWidth: showFolder && halfWidth >= Math.max(folderButton.implicitWidth, captureButton.implicitWidth)
                    ? halfWidth : width

                StatusButton {
                    id: folderButton
                    objectName: "showScreenshotFolder"
                    width: actions.buttonWidth
                    theme: root.theme
                    visible: actions.showFolder
                    label: "Show in Folder"
                    onActivated: {
                        root.show = false;
                        hideTimer.stop();
                        root.openFolder(root.service.savedFolder);
                    }
                }
                StatusButton {
                    id: captureButton
                    objectName: "capturePopupAction"
                    width: actions.buttonWidth
                    theme: root.theme
                    label: root.service.screenshotPending ? "Cancel Screenshot" : "New Screenshot"
                    detail: root.service.screenshotPending ? "Cancel Screenshot (Print Screen)" : label
                    onActivated: {
                        if (root.service.screenshotPending) root.service.cancelScreenshot();
                        else {
                            root.show = false;
                            hideTimer.stop();
                            root.openCapture();
                        }
                    }
                }
            }
        }
    }
}
