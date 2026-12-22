import QtQuick
import QtQuick.Controls

Flickable {
    id: root
    required property var theme
    required property var appState
    required property var preferences
    property var entries: []
    property bool selectionEnabled: true
    clip: true
    acceptedButtons: Qt.NoButton
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: rows ? rows * cellHeight - theme.normal : 0
    ScrollBar.vertical: ShellScrollBar { theme: root.theme }
    signal activated(int index)
    signal modifyRequested(var argv)
    signal focusSearchRequested()
    signal focusControlsRequested()
    function focusSelected() {
        const tile = tiles.itemAt(Math.max(0, Math.min(tiles.count - 1, appState.selectedIndex)));
        if (tile) tile.forceActiveFocus();
    }
    function revealSelected() {
        if (!visible || !selectionEnabled || !rows) return;
        const top = Math.floor(appState.selectedIndex / columns) * cellHeight;
        contentY = Math.max(0, Math.min(top, Math.max(contentY, top + tileHeight - height), contentHeight - height));
    }
    Connections {
        target: root.appState
        function onSelectedIndexChanged() { root.revealSelected(); }
    }
    onHeightChanged: revealSelected()
    onContentHeightChanged: revealSelected()
    onVisibleChanged: revealSelected()
    function navigate(index, horizontal, vertical) {
        const row = Math.floor(index / columns);
        if (vertical < 0 && row === 0) { focusSearchRequested(); return; }
        if (vertical > 0 && row === rows - 1) { focusControlsRequested(); return; }
        const column = index % columns + horizontal;
        if (column < 0 || column >= columns) return;
        const next = tiles.itemAt(Math.min(tiles.count - 1, (row + vertical) * columns + column));
        if (next) next.forceActiveFocus();
    }
    readonly property int columns: 4
    readonly property int rows: Math.ceil(Math.min(entries.length, preferences.pinLimit) / columns)
    readonly property real minimumTileHeight: theme.iconSize + theme.controlHeight + 2 * theme.tight
    readonly property real preferredTileHeight: Math.max(theme.appTileHeight, minimumTileHeight)
    readonly property real tileHeight: Math.max(minimumTileHeight, Math.min(preferredTileHeight,
        (height - Math.max(0, rows - 1) * theme.normal) / Math.max(1, rows)))
    readonly property real preferredHeight: rows ? rows * (preferredTileHeight + theme.normal) - theme.normal : 0
    readonly property real tileWidth: Math.max(0, (width - (contentHeight > height ? theme.normal : 0) - (columns - 1) * theme.normal) / columns)
    readonly property real cellHeight: tileHeight + theme.normal
    Repeater {
        id: tiles
        model: root.entries.slice(0, root.preferences.pinLimit)
        delegate: AppTile {
            required property int index
            required property var modelData
            x: (index % root.columns) * (root.tileWidth + root.theme.normal)
            y: Math.floor(index / root.columns) * root.cellHeight
            width: root.tileWidth
            height: root.tileHeight
            theme: root.theme
            entry: modelData
            preferences: root.preferences
            onMoveRequested: offset => {
                if (root.entries[index + offset]) {
                    const target = index + offset;
                    root.preferences.move(modelData.id, root.entries[target].id);
                    Qt.callLater(() => { const tile = tiles.itemAt(target); if (tile) tile.forceActiveFocus(); });
                }
            }
            selected: (activeFocus || root.selectionEnabled) && root.appState.selectedIndex === index
            onActiveFocusChanged: if (activeFocus) root.appState.selectedIndex = index
            onNavigateRequested: (horizontal, vertical) => {
                root.navigate(index, horizontal, vertical);
            }
            onActivated: root.activated(index)
            onModifyRequested: argv => root.modifyRequested(argv)
        }
    }
}
