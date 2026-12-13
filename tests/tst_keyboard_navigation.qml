import QtQuick
import QtTest
import ".."
import "../launcher"

TestCase {
    id: test
    name: "KeyboardNavigation"
    visible: true
    width: 500; height: 400
    when: windowShown
    Theme { id: theme; reducedMotion: true }
    FocusVisibility { scope: viewport }
    Flickable {
        id: viewport
        width: 300; height: 180
        contentWidth: width; contentHeight: 700
        clip: true
        StatusButton { id: first; width: 150; theme: theme; label: "First" }
        Text { y: 50; text: "Not a keyboard stop" }
        StatusButton { y: 80; width: 150; theme: theme; label: "Hidden"; visible: false }
        StatusButton { y: 120; width: 150; theme: theme; label: "Disabled"; enabled: false }
        Flickable {
            id: nested
            y: 400; width: 280; height: 160
            contentWidth: 600; contentHeight: 600
            clip: true
            StatusButton { id: last; x: 350; y: 480; width: 150; theme: theme; label: "Last" }
        }
    }
    StatusButton { id: outside; y: 300; width: 150; theme: theme; label: "Outside" }
    Component {
        id: favorites
        AppGrid {
            y: 200; width: 420; height: 180
            theme: Theme { uiScale: 1.25; textScale: 1.3; fontPointSize: 20; reducedMotion: true }
            appState: QtObject { property int selectedIndex: 0 }
            preferences: QtObject {
                property int pinLimit: 12
                function appName(entry) { return entry.name; }
                function appIcon(entry) { return ""; }
            }
            entries: Array.from({length: 12}, (_, index) => ({id: "app" + index, name: "Application " + index}))
            FocusVisibility { scope: parent }
        }
    }

    function init() {
        outside.forceActiveFocus();
        viewport.contentY = 0;
        nested.contentX = 0; nested.contentY = 0;
    }
    function test_tab_reveals_nested_control_and_reverse() {
        first.forceActiveFocus();
        keyClick(Qt.Key_Tab);
        verify(last.activeFocus, "Tab skips hidden, disabled and decorative items");
        tryVerify(() => nested.contentY > 0 && nested.contentX > 0 && viewport.contentY > 0);
        const point = last.mapToItem(viewport, 0, 0);
        verify(point.y >= 0 && point.y + last.height <= viewport.height);
        keyClick(Qt.Key_Backtab);
        verify(first.activeFocus);
        tryCompare(viewport, "contentY", 0);
    }
    function test_arrow_skips_noninteractive_items() {
        first.forceActiveFocus();
        keyClick(Qt.Key_Down);
        verify(last.activeFocus);
        keyClick(Qt.Key_Up);
        verify(first.activeFocus);
    }
    function test_unrelated_focus_does_not_scroll() {
        viewport.contentY = 200;
        outside.forceActiveFocus();
        wait(30);
        compare(viewport.contentY, 200);
    }
    function test_pinned_rows_scroll_into_view() {
        const grid = createTemporaryObject(favorites, test);
        verify(grid);
        const firstTile = findChild(grid, "pin-app0");
        const lastRow = findChild(grid, "pin-app11");
        grid.appState.selectedIndex = 11;
        verify(grid.contentY > 0, "Selection from the search field reveals the final row");
        grid.appState.selectedIndex = 0;
        compare(grid.contentY, 0);
        firstTile.forceActiveFocus();
        for (let step = 0; step < 4; step++) keyClick(Qt.Key_Right);
        compare(grid.appState.selectedIndex, 3, "Right stops at the end of the four-column row");
        keyClick(Qt.Key_Down);
        keyClick(Qt.Key_Down);
        verify(lastRow.activeFocus);
        tryVerify(() => {
            const top = lastRow.mapToItem(grid, 0, 0).y;
            return top >= 0 && top + lastRow.height <= grid.height;
        });
    }
}
