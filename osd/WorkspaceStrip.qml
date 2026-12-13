pragma ComponentBehavior: Bound
import QtQuick
import "../launcher"
import "../services/WindowLogic.js" as WindowLogic

Item {
    id: root
    required property var theme
    required property var items
    required property string current
    property var windows: []
    property real monitorX: 0
    property real monitorY: 0
    property real monitorWidth: 1920
    property real monitorHeight: 1080
    signal activated(var workspace)
    signal cycleRequested(int direction)
    readonly property bool interacting: pointer.pressed
    property string pressedName: ""
    property real pressX: 0
    property real pressY: 0
    property bool clickCancelled: false
    property int pageStart: -1

    readonly property int maximum: theme.workspacePreviewMaximum
    readonly property int start: Math.max(0, Math.min(pageStart < 0
        ? Math.max(0, items.findIndex(w => w.name === current)) - Math.floor(maximum / 2)
        : pageStart, items.length - maximum))
    readonly property var visibleItems: {
        const result = items.slice(start, start + maximum);
        if (start > 0) result.unshift({name: "+" + start, overflow: true, direction: -1});
        if (start + maximum < items.length) result.push({name: "+" + (items.length - start - maximum), overflow: true, direction: 1});
        return result;
    }
    readonly property real cell: width / Math.max(1, visibleItems.length)
    readonly property real previewHeight: Math.max(1, cell - 2 * theme.tight) * monitorHeight / Math.max(1, monitorWidth)
    height: previewHeight + 2 * theme.tight
    onCurrentChanged: pageStart = -1
    onVisibleChanged: if (!visible) cancelPress()
    function activate(item) {
        if (!item) return;
        if (item.overflow) pageStart = Math.max(0, Math.min(items.length - maximum, start + item.direction * maximum));
        else activated(item);
    }
    function cancelPress() { pressedName = ""; clickCancelled = false; }
    function itemAt(x) { return visibleItems[Math.max(0, Math.min(visibleItems.length - 1, Math.floor(x / cell)))]; }
    function scrollPage(direction) {
        pageStart = Math.max(0, Math.min(items.length - maximum, start + direction));
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        z: 20
        preventStealing: true
        hoverEnabled: true
        onWheel: wheel => {
            if (wheel.modifiers === Qt.MetaModifier && !root.interacting && wheel.angleDelta.y) {
                root.cycleRequested(wheel.angleDelta.y > 0 ? -1 : 1);
                wheel.accepted = true;
            } else wheel.accepted = false;
        }
        cursorShape: Qt.PointingHandCursor
        onPressed: mouse => {
            root.pressX = mouse.x; root.pressY = mouse.y;
            root.clickCancelled = false;
            const item = root.itemAt(mouse.x);
            root.pressedName = item && !item.overflow ? item.name : "";
        }
        onPositionChanged: mouse => {
            if (pressed && Math.hypot(mouse.x - root.pressX, mouse.y - root.pressY) >= root.theme.dragThreshold)
                root.clickCancelled = true;
        }
        onReleased: mouse => {
            if (!root.clickCancelled && mouse.x >= 0 && mouse.x <= width && mouse.y >= 0 && mouse.y <= height) {
                const item = root.itemAt(mouse.x);
                if (item && item.overflow) root.scrollPage(item.direction * root.maximum);
                else if (item && item.name === root.pressedName) root.activated(item);
            }
            root.cancelPress();
        }
        onCanceled: root.cancelPress()
    }

    Rectangle {
        visible: root.visibleItems.some(w => w.name === root.current)
        x: Math.max(0, root.visibleItems.findIndex(w => w.name === root.current)) * root.cell
        width: root.cell; height: root.height
        radius: root.theme.controlRadius
        color: root.theme.hoverOverlay
        border.color: root.theme.accent
        border.width: root.theme.focusWidth
        Behavior on x { NumberAnimation { duration: root.theme.pageDuration; easing.type: Easing.OutCubic } }
    }
    Row {
        anchors.fill: parent
        Repeater {
            model: root.visibleItems
            Item {
                id: workspace
                required property var modelData
                width: root.cell; height: root.height
                Accessible.role: Accessible.Button
                Accessible.name: modelData.overflow ? "Show more workspaces" : "Workspace " + modelData.name
                Accessible.onPressAction: root.activate(modelData)
                Rectangle {
                    id: preview
                    x: root.theme.tight; y: root.theme.tight
                    width: workspace.width - 2 * root.theme.tight
                    height: root.previewHeight
                    color: root.theme.view
                    radius: root.theme.controlRadius
                    visible: !workspace.modelData.overflow
                    Item {
                        id: desktop
                        anchors.fill: parent
                        anchors.margins: root.theme.focusWidth
                        clip: true
                        Repeater {
                            model: workspace.modelData.overflow ? [] : root.windows.filter(w => w.workspace && w.workspace.name === workspace.modelData.name)
                            Rectangle {
                                id: windowPreview
                                objectName: "workspaceWindowPreview"
                                required property var modelData
                                readonly property var geometry: modelData.lastIpcObject || ({})
                                readonly property var position: geometry.at || [0, 0]
                                readonly property var size: geometry.size || [0, 0]
                                x: (position[0] - root.monitorX) / Math.max(1, root.monitorWidth) * desktop.width
                                y: (position[1] - root.monitorY) / Math.max(1, root.monitorHeight) * desktop.height
                                width: size[0] / Math.max(1, root.monitorWidth) * desktop.width
                                height: size[1] / Math.max(1, root.monitorHeight) * desktop.height
                                z: (geometry.floating ? 1 : 0) + (modelData.activated ? 2 : 0)
                                color: root.theme.view
                                border.color: root.theme.border
                                clip: true
                                WindowThumbnail {
                                    anchors.fill: parent
                                    theme: root.theme
                                    appId: WindowLogic.appId(windowPreview.modelData)
                                }
                            }
                        }
                    }
                }
                Text {
                    x: root.theme.tight
                    visible: !!workspace.modelData.overflow
                    width: workspace.width - 2 * root.theme.tight
                    height: workspace.height
                    text: workspace.modelData.name
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    color: root.theme.text
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                }
            }
        }
    }
}
