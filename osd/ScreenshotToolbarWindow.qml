import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Wayland
import "../services"
import "../launcher"

PanelWindow {
    id: root
    required property var theme
    required property var service
    signal opened()
    property bool showing: false
    PopupMonitor { id: popupMonitor }
    screen: popupMonitor.screen
    FadeVisibility {
        id: visibilityState
        theme: root.theme
        shown: root.showing
        immediate: root.service.captureUiHidden || root.service.screenshotPending
    }
    visible: visibilityState.presenting
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: showing ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "vela-screenshot-toolbar"
    anchors { bottom: true }
    margins.bottom: theme.section
    mask: Region { item: root.showing ? card : null }
    implicitWidth: Math.min(640 * theme.uiScale, (screen ? screen.width : 640) - theme.normal * 2)
    implicitHeight: Math.min(scroller.contentHeight + theme.normal * 2,
        screen ? screen.height - 2 * theme.section : 560 * theme.uiScale)
    function open() {
        if (service.screenshotPending) {
            service.cancelScreenshot();
            return;
        }
        if (service.busy) return;
        popupMonitor.select();
        service.refresh();
        root.opened();
        service.setOptionsExpanded(false);
        scroller.contentY = 0;
        showing = true;
        Qt.callLater(() => toolbar.focusCapture());
    }
    function close() { showing = false; }
    Connections {
        target: root.service
        function onCaptureStarting() { root.close(); }
    }
    Rectangle {
        id: card
        enabled: root.showing
        opacity: visibilityState.opacity
        anchors.fill: parent
        color: root.theme.popover
        radius: root.theme.windowRadius
        border.color: root.theme.popoverBorder
        FocusVisibility { scope: card }
        Flickable {
            id: scroller
            anchors.fill: parent
            anchors.margins: root.theme.normal
            clip: true
            contentHeight: toolbar.implicitHeight + root.theme.tight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ShellScrollBar { theme: root.theme }
            ScreenshotToolbar {
                id: toolbar
                x: root.theme.tight / 2
                y: root.theme.tight / 2
                width: Math.max(0, scroller.width - root.theme.normal)
                theme: root.theme
                service: root.service
                onDismissed: root.close()
            }
        }
    }
}
