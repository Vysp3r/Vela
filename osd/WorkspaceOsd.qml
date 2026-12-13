pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Io
import "../services"

Scope {
    id: root
    required property var theme
    required property var service
    signal revealRequested()
    IpcHandler {
        target: "workspace"
        function open(): void { root.revealRequested(); }
        function cycle(direction: int, monitorName: string): void {
            const monitor = root.service.monitorByName(monitorName);
            if (monitor && monitor.activeWorkspace)
                root.service.cycleWorkspace(monitor.name, monitor.activeWorkspace.name, direction);
        }
    }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            objectName: "workspaceSwitcherPanel"
            required property var modelData
            screen: modelData
            readonly property string monitorName: modelData.name
            readonly property var monitor: root.service.monitorByName(monitorName)
            readonly property string current: monitor && monitor.activeWorkspace ? monitor.activeWorkspace.name : ""
            readonly property var items: root.service.workspacesForMonitor(monitorName)
            WorkspaceFeedback {
                id: feedback
                current: panel.current
                duration: root.theme.workspaceDuration
                hovered: pointer.hovered || strip.interacting
            }
            ShortcutInhibitor { window: panel; enabled: panel.visible && (pointer.hovered || strip.interacting) }
            Connections {
                target: root
                function onRevealRequested() { if (panel.monitor?.focused) feedback.reveal(); }
            }
            onVisibleChanged: root.service.setWorkspacePreviewVisible(panel, visible)
            Component.onDestruction: if (root.service) root.service.setWorkspacePreviewVisible(panel, false)
            visible: feedback.showing && items.length > 0
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
            WlrLayershell.namespace: "vela-workspace-switcher"
            mask: Region { item: card }
            exclusionMode: ExclusionMode.Ignore
            anchors.top: true
            color: "transparent"
            implicitWidth: Math.min(Math.min(items.length, root.theme.workspacePreviewMaximum + 2)
                * root.theme.workspacePreviewWidth + 2 * root.theme.normal, modelData.width - 2 * root.theme.section)
            implicitHeight: strip.height + 2 * root.theme.normal + root.theme.section
            Rectangle {
                id: card
                focus: true
                Keys.onEscapePressed: feedback.dismiss()
                Keys.onLeftPressed: root.service.cycleWorkspace(panel.monitorName, panel.current, -1)
                Keys.onRightPressed: root.service.cycleWorkspace(panel.monitorName, panel.current, 1)
                HoverHandler { id: pointer }
                anchors.fill: parent
                anchors.topMargin: root.theme.section
                radius: root.theme.windowRadius
                color: root.theme.popover
                border.color: root.theme.border
                WorkspaceStrip {
                    id: strip
                    anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: root.theme.normal }
                    theme: root.theme
                    items: panel.items
                    current: panel.current
                    windows: panel.visible ? root.service.previewWindows : []
                    onActivated: workspace => { if (workspace.name !== panel.current) root.service.activateWorkspace(workspace.name); }
                    onCycleRequested: direction => root.service.cycleWorkspace(panel.monitorName, panel.current, direction)
                    monitorX: panel.monitor ? panel.monitor.x : 0
                    monitorY: panel.monitor ? panel.monitor.y : 0
                    monitorWidth: panel.modelData.width
                    monitorHeight: panel.modelData.height
                }
            }
        }
    }
}
