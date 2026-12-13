pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Rectangle {
    id: root
    required property var theme
    required property var outputs
    required property int selected
    signal selectedOutput(int index)
    signal movedOutput(int index, real x, real y)
    function snapPosition(index, x, y) {
        const box = boxes[index];
        const threshold = theme.normal / Math.max(factor, 0.001);
        let bestX = threshold, bestY = threshold;
        let snappedX = x, snappedY = y;
        boxes.forEach((other, i) => {
            if (i === index || !outputs[i].enabled) return;
            for (const edge of [other.x, other.x + other.w, other.x - box.w, other.x + other.w - box.w]) {
                if (Math.abs(edge - x) < bestX) { bestX = Math.abs(edge - x); snappedX = edge; }
            }
            for (const edge of [other.y, other.y + other.h, other.y - box.h, other.y + other.h - box.h]) {
                if (Math.abs(edge - y) < bestY) { bestY = Math.abs(edge - y); snappedY = edge; }
            }
        });
        return Qt.point(Math.round(snappedX), Math.round(snappedY));
    }
    implicitHeight: theme.displayOverviewHeight
    radius: theme.controlRadius
    color: theme.view
    readonly property var boxes: outputs.map(m => {
        const size = m.mode.split("@")[0].split("x").map(Number);
        const rotated = m.transform % 2 === 1;
        return {x: m.x, y: m.y, w: size[rotated ? 1 : 0] / m.scale, h: size[rotated ? 0 : 1] / m.scale};
    })
    readonly property var activeBoxes: boxes.filter((b, i) => outputs[i].enabled)
    readonly property real leftEdge: activeBoxes.length ? Math.min(...activeBoxes.map(b => b.x)) : 0
    readonly property real topEdge: activeBoxes.length ? Math.min(...activeBoxes.map(b => b.y)) : 0
    readonly property real spanWidth: activeBoxes.length ? Math.max(1, Math.max(...activeBoxes.map(b => b.x + b.w)) - leftEdge) : 1
    readonly property real spanHeight: activeBoxes.length ? Math.max(1, Math.max(...activeBoxes.map(b => b.y + b.h)) - topEdge) : 1
    readonly property real factor: Math.max(0, Math.min((width - 2 * theme.normal) / spanWidth, (height - 2 * theme.tight) / spanHeight))
    Repeater {
        model: root.outputs.length
        Rectangle {
            id: screen
            required property int index
            readonly property var modelData: root.outputs[index]
            readonly property var box: root.boxes[index] || {x: 0, y: 0, w: 1, h: 1}
            objectName: "displayPreview" + index
            visible: modelData.enabled
            x: (root.width - root.spanWidth * root.factor) / 2 + (box.x - root.leftEdge) * root.factor
            y: (root.height - root.spanHeight * root.factor) / 2 + (box.y - root.topEdge) * root.factor
            width: Math.max(1, box.w * root.factor)
            height: Math.max(1, box.h * root.factor)
            z: pointer.pressed ? 2 : root.selected === index ? 1 : 0
            transform: Translate { x: pointer.offsetX; y: pointer.offsetY }
            radius: root.theme.tight
            color: root.selected === index ? root.theme.accentSurface : root.theme.card
            border.color: root.selected === index || activeFocus ? root.theme.accent : root.theme.border
            border.width: root.theme.focusWidth
            opacity: modelData.enabled ? 1 : root.theme.disabledOpacity
            activeFocusOnTab: true
            Accessible.role: Accessible.Button
            Accessible.selected: root.selected === index
            Accessible.name: "Display " + (index + 1) + ", " + modelData.name + (modelData.enabled ? "" : ", disabled")
            Accessible.description: "Drag to arrange. Arrow keys move 20 logical pixels; hold Shift for one pixel. Position " + modelData.x + ", " + modelData.y
            Accessible.onPressAction: root.selectedOutput(index)
            Keys.onSpacePressed: root.selectedOutput(index)
            Keys.onReturnPressed: root.selectedOutput(index)
            Keys.onPressed: event => {
                const step = event.modifiers & Qt.ShiftModifier ? 1 : 20;
                let dx = 0, dy = 0;
                if (event.key === Qt.Key_Left) dx = -step;
                else if (event.key === Qt.Key_Right) dx = step;
                else if (event.key === Qt.Key_Up) dy = -step;
                else if (event.key === Qt.Key_Down) dy = step;
                else return;
                root.movedOutput(screen.index, screen.modelData.x + dx, screen.modelData.y + dy);
                event.accepted = true;
            }
            Keys.onEnterPressed: root.selectedOutput(index)
            Column {
                anchors.centerIn: parent
                width: Math.max(0, parent.width - 2 * root.theme.tight)
                spacing: root.theme.tight
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: screen.index + 1
                    color: root.theme.text
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.headingText
                    font.weight: Font.DemiBold
                }
                Text {
                    id: modelLabel
                    objectName: "displayPreviewName" + screen.index
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: screen.modelData.model || screen.modelData.name
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.theme.text
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    visible: screen.height >= 3 * implicitHeight + 2 * root.theme.tight
                }
                Text {
                    id: connectorLabel
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: screen.modelData.model ? screen.modelData.name : ""
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: root.theme.secondaryText
                    font.family: root.theme.fontFamily
                    font.pixelSize: root.theme.smallText
                    visible: !!text && screen.height >= 4 * implicitHeight + 2 * root.theme.tight
                }
            }
            MouseArea {
                id: pointer
                anchors.fill: parent
                hoverEnabled: true
                preventStealing: true
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property point startPoint
                property real startX: 0
                property real startY: 0
                property real startFactor: 1
                property real offsetX: 0
                property real offsetY: 0
                property bool moving: false
                property point destination
                onPressed: mouse => {
                    screen.forceActiveFocus(); root.selectedOutput(screen.index);
                    startPoint = mapToItem(root, mouse.x, mouse.y);
                    startX = screen.modelData.x; startY = screen.modelData.y;
                    startFactor = Math.max(root.factor, 0.001);
                    offsetX = 0; offsetY = 0; moving = false;
                }
                onPositionChanged: mouse => {
                    if (!pressed) return;
                    const point = mapToItem(root, mouse.x, mouse.y);
                    const dx = point.x - startPoint.x, dy = point.y - startPoint.y;
                    if (!moving && Math.hypot(dx, dy) < Qt.styleHints.startDragDistance) return;
                    moving = true;
                    destination = root.snapPosition(screen.index, startX + dx / startFactor, startY + dy / startFactor);
                    offsetX = (destination.x - startX) * startFactor;
                    offsetY = (destination.y - startY) * startFactor;
                }
                onReleased: {
                    const commit = moving;
                    moving = false; offsetX = 0; offsetY = 0;
                    if (commit) root.movedOutput(screen.index, destination.x, destination.y);
                }
                onCanceled: { moving = false; offsetX = 0; offsetY = 0; }
            }
            ToolTip.visible: (pointer.containsMouse || activeFocus) && (
                !modelLabel.visible || modelLabel.truncated
                || (!!connectorLabel.text && (!connectorLabel.visible || connectorLabel.truncated)))
            ToolTip.delay: 500
            ToolTip.text: "Display " + (index + 1) + " · " + modelLabel.text
                + (connectorLabel.text ? " · " + connectorLabel.text : "")
        }
    }
}
