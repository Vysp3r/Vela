import QtQuick

// Reveal focus from the innermost viewport outwards, including nested device lists.
Item {
    id: root
    required property Item scope
    readonly property var focusWindow: scope ? scope.Window.window : null

    function revealFocus() {
        const item = focusWindow ? focusWindow.activeFocusItem : null;
        if (!item || !item.visible) return;
        let ancestor = item;
        while (ancestor && ancestor !== scope) ancestor = ancestor.parent;
        if (!ancestor) return;
        ancestor = item.parent;
        while (ancestor) {
            if (ancestor instanceof Flickable) {
                const point = item.mapToItem(ancestor.contentItem, 0, 0);
                const bottom = point.y + Math.min(item.height, ancestor.height);
                const right = point.x + Math.min(item.width, ancestor.width);
                let y = ancestor.contentY;
                let x = ancestor.contentX;
                if (point.y < y) y = point.y;
                else if (bottom > y + ancestor.height) y = bottom - ancestor.height;
                if (point.x < x) x = point.x;
                else if (right > x + ancestor.width) x = right - ancestor.width;
                ancestor.contentY = Math.max(ancestor.originY, Math.min(y,
                    ancestor.originY + Math.max(0, ancestor.contentHeight - ancestor.height)));
                ancestor.contentX = Math.max(ancestor.originX, Math.min(x,
                    ancestor.originX + Math.max(0, ancestor.contentWidth - ancestor.width)));
            }
            if (ancestor === scope) break;
            ancestor = ancestor.parent;
        }
    }

    Connections {
        target: root.focusWindow
        function onActiveFocusItemChanged() { Qt.callLater(root.revealFocus); }
    }
}
