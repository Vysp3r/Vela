import QtQuick
import QtTest
import QtCore
import ".."
import "../launcher"

TestCase {
    id: test
    name: "AppMenu"
    visible: true
    width: 600; height: 400
    when: windowShown
    Theme { id: theme; reducedMotion: true }
    QtObject {
        id: state
        property int selectedIndex: 0
        property string searchText: "fixture"
        property int pinLimit: 12
        property var favorites: []
        function appName(entry) { return entry.name; }
        function appIcon(entry) { return ""; }
    }
    readonly property var app: ({id: "Vela's 100% #fixture", name: "Fixture"})
    AppGrid {
        id: grid
        width: 550; height: 180
        theme: theme; preferences: state; appState: state
    }
    SearchResults {
        id: results
        y: 190; width: 550; height: 190
        theme: theme; preferences: state; appState: state
    }
    SignalSpy { id: edits; signalName: "modifyRequested" }
    function test_modify_data() {
        return [
            {tag: "pin", pinned: true, entry: app},
            {tag: "result", pinned: false, entry: app},
            {tag: "system", pinned: false, system: true, entry: {id: "vela-system-fixture", name: "System"}},
            {tag: "missing", pinned: false, entry: {id: "vela-missing-fixture", name: "Missing"}},
            {tag: "unavailable", pinned: true, entry: {id: app.id, name: "Gone", unavailable: true}}
        ];
    }
    function test_modify(data) {
        const view = data.pinned ? grid : results;
        view.entries = [data.entry];
        edits.target = view;
        edits.clear();
        wait(30);
        const tile = data.pinned ? findChild(grid, "pin-" + data.entry.id) : results.itemAtIndex(0);
        verify(tile);
        const menu = findChild(tile, data.pinned ? "pinnedAppMenu" : "searchResultMenu");
        verify(menu);
        mouseClick(tile, 30, 30, Qt.RightButton);
        tryCompare(menu, "opened", true);
        const base = data.pinned ? 3 : 1;
        const marker = StandardPaths.findExecutable("vela-editor-fixture").toString();
        const available = !!marker.length && (data.entry === app || !!data.system);
        compare(menu.count, base + (available ? 1 : 0));
        if (available) {
            const item = menu.itemAt(base);
            compare(item.text, "Modify");
            wait(40);
            mouseClick(item);
            tryCompare(edits, "count", 1, 300);
            const locations = StandardPaths.standardLocations(StandardPaths.ApplicationsLocation);
            const dir = decodeURIComponent(locations[data.system ? 1 : 0].toString().slice(7));
            const editor = decodeURIComponent(marker.slice(7)).replace(/vela-editor-fixture$/, "exo-desktop-item-edit");
            compare(edits.signalArguments[0][0], [editor, dir + "/" + data.entry.id + ".desktop"]);
        }
        menu.close();
        view.entries = [];
    }
}
