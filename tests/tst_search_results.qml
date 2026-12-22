import QtQuick
import QtQuick.Controls
import QtTest
import ".."
import "../launcher" as Launcher

TestCase {
    id: test
    name: "SearchResults"
    visible: true
    width: 500; height: 350
    when: windowShown
    Theme { id: theme; reducedMotion: true }
    QtObject { id: state; property int selectedIndex: 0; property string searchText: "app" }
    QtObject {
        id: prefs
        property var favorites: []
        property int pinLimit: 9
        function appName(entry) { return entry.name; }
        function appIcon(entry) { return ""; }
        function toggle(id) { favorites = favorites.includes(id) ? [] : [id]; }
    }
    Launcher.SearchResults {
        id: results
        width: 450; height: 280
        theme: theme; appState: state; preferences: prefs
    }
    SignalSpy { id: activation; target: results; signalName: "activated" }
    Component {
        id: searchInput
        Launcher.SearchField {
            y: 285; width: 450
            onRemoveRequested: index => categories = categories.filter((_, i) => i !== index)
        }
    }
    function test_categoryChips() {
        const field = createTemporaryObject(searchInput, test, {theme:theme, appState:results.appState});
        const games = {id:"game", name:"Games", iconSource:"../icons/input-gaming-symbolic.svg"};
        const development = {id:"development", name:"Development", iconSource:"../icons/applications-development-symbolic.svg"};
        const longTag = {id:"long", name:"An unusually long category label", iconSource:games.iconSource};
        results.appState.searchText = "";
        for (const scale of [1, 1.25]) {
            theme.uiScale = scale;
            theme.lightTheme = scale > 1;
            field.categories = [games];
            wait(30);
            const first = findChild(field, "removeCategory-game");
            verify(first.mapToItem(field, 0, 0).x >= 0, "First chip scrolled out of view");
            field.categories = [games, development, longTag];
            wait(30);
            const last = findChild(field, "removeCategory-long");
            const x = last.mapToItem(field, 0, 0).x;
            verify(x >= 0 && x + last.width <= field.leftPadding, "Newest chip must be fully visible");
            verify(field.width - field.leftPadding - field.rightPadding >= field.width / 3);
            mouseClick(last, last.width / 2, last.height / 2);
            compare(field.categories.length, 2);
        }
    }
    function entries() {
        return [{id: "a", name: "App A"}, {id: "b", name: "App B"},
            {destination: "network", name: "Network", kind: "action"}];
    }
    function refreshApplication() {
        const updated = entries();
        updated[0].name = "App A updated";
        results.entries = updated;
    }
    function init() {
        theme.uiScale = 1;
        theme.lightTheme = false;
        theme.oledBlack = false;
        results.height = 280;
        state.searchText = "app";
        results.entries = entries();
        state.selectedIndex = 0;
        prefs.favorites = [];
        activation.clear();
        wait(30);
    }
    function cleanup() {
        for (let i = 0; i < results.count; ++i) {
            const row = results.itemAtIndex(i);
            const menu = row ? findChild(row, "searchResultMenu") : null;
            if (menu) menu.close();
        }
    }
    function test_menu_first_frame_data() {
        return [
            {tag: "dark-pointer", light: false, oled: false, scale: 1, keyboard: false},
            {tag: "light-keyboard", light: true, oled: false, scale: 1, keyboard: true},
            {tag: "oled-large-pointer", light: false, oled: true, scale: 1.25, keyboard: false}
        ];
    }
    function test_menu_first_frame(data) {
        theme.lightTheme = data.light;
        theme.oledBlack = data.oled;
        theme.uiScale = data.scale;
        mouseMove(results, results.width - 1, results.height - 1);
        state.selectedIndex = 0;
        if (data.keyboard) results.openSelectedMenu();
        else {
            const row = results.itemAtIndex(0);
            mouseClick(row, 30, row.height / 2, Qt.RightButton);
        }
        const menu = findChild(results.itemAtIndex(0), "searchResultMenu");
        tryCompare(menu, "opened", true);
        compare(menu.popupType, Popup.Item);
        compare(menu.background.color, theme.popover);
        const action = menu.itemAt(0);
        verify(!action.highlighted);
        compare(action.text, "Pin");
        compare(action.contentItem.color, theme.text);
        verify(action.height >= theme.controlHeight);
        // Read rendered pixels before any hover. A black/empty first frame must
        // fail even if the QML text and palette properties look correct.
        waitForRendering(action);
        const frame = grabImage(action);
        compare(frame.pixel(frame.width - 2, Math.floor(frame.height / 2)), theme.popover);
        let textPixels = 0;
        for (let y = 0; y < frame.height; ++y)
            for (let x = 0; x < frame.width; ++x) {
                const pixel = frame.pixel(x, y);
                if (Math.abs(pixel.r - theme.popover.r) + Math.abs(pixel.g - theme.popover.g) + Math.abs(pixel.b - theme.popover.b) > 0.3)
                    ++textPixels;
            }
        verify(textPixels > 10, "Menu text was not painted before hover");
        keyClick(Qt.Key_Down);
        compare(menu.currentIndex, 0);
        keyClick(Qt.Key_Return);
        tryCompare(menu, "visible", false);
        compare(prefs.favorites.join(), "a");
        results.openSelectedMenu();
        tryCompare(menu, "opened", true);
        compare(menu.itemAt(0).text, "Unpin");
        keyClick(Qt.Key_Escape);
        tryCompare(menu, "visible", false);
        compare(activation.count, 0);
    }
    function test_right_click_setting_dismisses_unpin_data() {
        return [{tag: "default", automatic: true}, {tag: "explicit", automatic: false}];
    }
    function test_right_click_setting_dismisses_unpin(data) {
        prefs.favorites = ["a"];
        const app = results.itemAtIndex(0);
        const menu = findChild(app, "searchResultMenu");
        // Exercise the row handler even when the overlay leaves the menu open.
        const policy = menu.closePolicy;
        if (!data.automatic) menu.closePolicy = Popup.CloseOnEscape;
        mouseClick(app, 30, app.height / 2, Qt.RightButton);
        tryCompare(menu, "opened", true);
        compare(menu.itemAt(0).text, "Unpin");

        const setting = results.itemAtIndex(2);
        mouseClick(setting, setting.width - 30, setting.height / 2, Qt.RightButton);
        menu.closePolicy = policy;
        tryCompare(menu, "visible", false);
        verify(!findChild(setting, "searchResultMenu").visible);
        compare(prefs.favorites.join(), "a");
        compare(activation.count, 0);
    }
    function test_left_click_survives_refresh() {
        const row = results.itemAtIndex(1);
        const point = row.mapToItem(results, 30, row.height / 2);
        mousePress(row, 30, row.height / 2, Qt.LeftButton);
        refreshApplication();
        wait(30);
        mouseRelease(results, point.x, point.y, Qt.LeftButton);
        compare(activation.count, 1);
        compare(activation.signalArguments[0][0], 1);
        compare(results.itemAtIndex(0).modelData.name, "App A updated");
    }
    function test_right_press_survives_refresh() {
        const row = results.itemAtIndex(1);
        const point = row.mapToItem(results, 30, row.height / 2);
        mousePress(row, 30, row.height / 2, Qt.RightButton);
        refreshApplication();
        wait(30);
        mouseRelease(results, point.x, point.y, Qt.RightButton);
        const menu = findChild(results.itemAtIndex(1), "searchResultMenu");
        verify(menu && menu.visible);
        compare(activation.count, 0);
        menu.close();
    }
    function test_right_click_menu_survives_refresh() {
        const row = results.itemAtIndex(1);
        mouseClick(row, 30, row.height / 2, Qt.RightButton);
        wait(30);
        const menu = findChild(row, "searchResultMenu");
        verify(menu && menu.visible);
        refreshApplication();
        wait(30);
        const currentMenu = findChild(results.itemAtIndex(1), "searchResultMenu");
        verify(currentMenu && currentMenu.visible, "Result refresh closed the app menu");
        currentMenu.itemAt(0).triggered();
        compare(prefs.favorites.join(), "b");
        compare(activation.count, 0);
        currentMenu.close();
    }
    function test_reorder_keeps_application_row() {
        const row = results.itemAtIndex(1);
        state.selectedIndex = 1;
        results.entries = [entries()[1], entries()[0]];
        wait(30);
        compare(results.itemAtIndex(0), row);
        compare(state.selectedIndex, 0);
        compare(results.currentIndex, 0);
        verify(row.selected);
        mouseClick(row, 30, row.height / 2, Qt.LeftButton);
        compare(activation.count, 1);
        compare(activation.signalArguments[0][0], 0);
    }
    function test_refresh_falls_back_when_selected_result_is_removed() {
        state.selectedIndex = 2;
        results.entries = entries().slice(0, 2);
        compare(state.selectedIndex, 1);
        results.entries = [];
        compare(state.selectedIndex, 0);
    }
    function test_new_query_selects_first_result() {
        state.selectedIndex = 1;
        state.searchText = "app b";
        results.entries = entries();
        compare(state.selectedIndex, 0);
    }
    function test_action_identity_and_keyboard_scroll() {
        for (const scale of [1, 1.25]) {
            theme.uiScale = scale;
            const actions = [];
            for (let i = 0; i < 15; ++i)
                actions.push({kind: "action", destination: "setting" + i, name: "Setting " + i});
            results.entries = actions;
            state.selectedIndex = 0;
            wait(30);
            const first = results.itemAtIndex(0);
            results.entries = [actions[1], actions[0]].concat(actions.slice(2));
            wait(30);
            compare(results.itemAtIndex(1), first);
            state.selectedIndex = 12;
            wait(30);
            verify(results.contentY > 0);
            const selected = results.itemAtIndex(12);
            verify(selected);
            compare(selected.modelData.destination, "setting12");
            const point = selected.mapToItem(results, 0, 0);
            verify(point.y >= 0 && point.y + selected.height <= results.height);
        }
    }
}
