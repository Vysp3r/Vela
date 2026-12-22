pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

ListView {
    id: root
    objectName: "launcherSearchResults"
    required property var theme
    required property var appState
    required property var preferences
    property var entries: []
    property bool selectionEnabled: true
    property bool filtersActive: false
    property string reconciledQuery: ""
    signal focusSearchRequested()
    signal activated(int index)
    signal modifyRequested(var argv)
    clip: true
    spacing: theme.tight
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ShellScrollBar { theme: root.theme }
    // Desktop entry and other provider updates must not destroy an app's pressed
    // MouseArea or open menu. Reconcile by identity instead of resetting the view.
    ListModel { id: resultRows; dynamicRoles: true }
    model: resultRows
    function entryKey(entry) {
        return (entry.kind || "app") + ":" + (entry.id || entry.destination || entry.page || entry.action);
    }
    function reconcileEntries() {
        const query = appState.searchText;
        const sameQuery = query === reconciledQuery;
        const previousIndex = sameQuery ? appState.selectedIndex : 0;
        const selectedKey = sameQuery && previousIndex >= 0 && previousIndex < resultRows.count
            ? resultRows.get(previousIndex).key : "";
        let selectedIndex = -1;
        for (let i = 0; i < entries.length; ++i) {
            const key = entryKey(entries[i]);
            if (key === selectedKey) selectedIndex = i;
            let previous = i;
            while (previous < resultRows.count && resultRows.get(previous).key !== key) ++previous;
            if (previous === resultRows.count) resultRows.insert(i, {key: key, entry: entries[i]});
            else {
                if (previous !== i) resultRows.move(previous, i, 1);
                resultRows.setProperty(i, "entry", entries[i]);
            }
        }
        if (resultRows.count > entries.length) resultRows.remove(entries.length, resultRows.count - entries.length);
        reconciledQuery = query;
        if (query.trim() || filtersActive) {
            appState.selectedIndex = selectedIndex >= 0 ? selectedIndex
                : Math.max(0, Math.min(previousIndex, entries.length - 1));
        }
    }
    onEntriesChanged: reconcileEntries()
    Component.onCompleted: reconcileEntries()
    currentIndex: appState.selectedIndex
    onCurrentIndexChanged: { if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain) }
    property AppMenu activeMenu: null
    function openSelectedMenu() {
        const item = itemAtIndex(currentIndex) as SearchDelegate;
        if (item) item.openMenu();
    }
    delegate: SearchDelegate {}
    component SearchDelegate: Rectangle {
        id: row
        readonly property bool selected: root.selectionEnabled && root.appState.selectedIndex === index
        function select() {
            root.appState.selectedIndex = index;
            root.focusSearchRequested();
        }
        function openMenu() {
            if (root.activeMenu && root.activeMenu !== menu) root.activeMenu.close();
            if (!modelData.kind) menu.popup();
        }
        required property int index
        required property var entry
        readonly property var modelData: entry
        width: Math.max(0, root.width - (root.contentHeight > root.height ? root.theme.normal : 0))
        height: Math.max(62 * root.theme.uiScale, labels.implicitHeight + 2 * root.theme.tight)
        radius: root.theme.controlRadius
        color: mouse.pressed || selected ? root.theme.selectionBackground(mouse.pressed, false) : root.theme.card
        border.color: root.theme.actionFocus
        border.width: selected ? root.theme.focusWidth : 0
        Accessible.selected: selected
        Accessible.role: Accessible.ListItem
        Accessible.name: modelData.kind ? modelData.name : root.preferences.appName(modelData)
        Accessible.description: modelData.kind ? (modelData.genericName || "") : ""
        Accessible.onPressAction: root.activated(index)
        AppIcon {
            lightTheme: root.theme.lightTheme
            anchors { left: parent.left; leftMargin: root.theme.normal; verticalCenter: parent.verticalCenter }
            width: 36 * root.theme.uiScale; height: width
            iconSource: row.modelData.kind ? (row.modelData.iconSource || "../icons/" + "video-display-symbolic" + ".svg") : root.preferences.appIcon(row.modelData)
        }
        Column {
            id: labels
            anchors { left: parent.left; leftMargin: 36 * root.theme.uiScale + 2 * root.theme.normal; verticalCenter: parent.verticalCenter; right: parent.right; rightMargin: root.theme.normal }
            spacing: root.theme.tight / 2
            Text { textFormat: Text.PlainText; font.family: root.theme.fontFamily; text: row.modelData.kind ? row.modelData.name : root.preferences.appName(row.modelData); color: root.theme.text; font.pixelSize: root.theme.bodyText; elide: Text.ElideRight; width: parent.width }
            Text { textFormat: Text.PlainText; font.family: root.theme.fontFamily; text: row.modelData.kind ? (row.modelData.genericName || "") : "App" + (row.modelData.genericName || row.modelData.comment ? " · " + (row.modelData.genericName || row.modelData.comment) : ""); visible: !!text; color: root.theme.secondaryText; font.pixelSize: root.theme.smallText; elide: Text.ElideRight; width: parent.width }
        }
        AppMenu {
            entry: row.modelData
            onModifyRequested: argv => root.modifyRequested(argv)
            id: menu
            objectName: "searchResultMenu"
            onAboutToShow: root.activeMenu = menu
            onClosed: if (root.activeMenu === menu) root.activeMenu = null
            theme: root.theme
            ShellMenuItem {
                theme: root.theme
                text: root.preferences.favorites.includes(row.modelData.id) ? "Unpin" : root.preferences.favorites.length >= root.preferences.pinLimit ? "Pin limit reached (" + root.preferences.pinLimit + ")" : "Pin"
                enabled: root.preferences.favorites.includes(row.modelData.id) || root.preferences.favorites.length < root.preferences.pinLimit
                onTriggered: root.preferences.toggle(row.modelData.id)
            }
        }
        MouseArea {
            id: mouse; anchors.fill: parent; hoverEnabled: true; acceptedButtons: Qt.LeftButton | Qt.RightButton
            onEntered: row.select()
            onPositionChanged: if (!pressed) row.select()
            onPressed: row.select()
            onClicked: event => {
                if (event.button === Qt.RightButton) row.openMenu();
                else if (event.button === Qt.LeftButton) root.activated(row.index);
            }
        }
    }
}
