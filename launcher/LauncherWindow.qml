pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Hyprland
import ".."
import "." as LauncherParts
import "../services/AppSearch.js" as AppSearch
import "../services/LauncherCatalog.js" as Catalog
import "../services/AppLaunch.js" as AppLaunch
import "../services/SearchProviders.js" as SearchProviders
import "../services/SettingsDestinations.js" as SettingsDestinations

PanelWindow {
    id: window
    LauncherParts.FocusVisibility { scope: window.card }
    required property var preferences
    required property var mediaService
    required property var audioService
    property var powerService: null
    property var sessionSettingsService: null
    property var integrationService: null
    property var brightnessService: null
    signal captureRequested()
    property var captureService: null

    property var wallpaperService: null
    property var nightLightService: null
    required property var theme
    required property var appState
    required property var trayService
    required property var notificationCenter
    required property var networkService
    required property var bluetoothService
    required property var displayService
    required property var vpnService
    required property var systemActions
    property var settingsMemory: ({pages: {}, navigation: null, resetNavigation: false})
    readonly property var card: contentLoader.item ? (contentLoader.item as LauncherSurface).cardItem : null
    readonly property var detail: contentLoader.item ? (contentLoader.item as LauncherSurface).detailItem : null
    readonly property var searchField: contentLoader.item ? (contentLoader.item as LauncherSurface).searchItem : null
    readonly property bool contentLoaded: contentLoader.active
    // Cancelable grace period avoids rebuilding on an accidental close/reopen.
    Timer {
        id: unloadTimer
        interval: 5000
        repeat: true
        running: !window.visible && contentLoader.active
        onTriggered: {
            if (window.detail && !window.detail.prepareUnload()) return;
            window.pageHistory=[];
            window.pendingOrigin=null;
            contentLoader.active=false;
            // Collect discarded JS wrappers only after the hidden UI is gone.
            Qt.callLater(() => gc());
        }
    }
    LauncherParts.FadeVisibility {
        id: visibilityState
        property bool openingNativeMenu: false
        theme: window.theme
        shown: window.appState.launcherOpen
        immediate: openingNativeMenu || (!!window.captureService && window.captureService.busy)
            || window.appState.activePopover === "Bluetooth"
            || (window.appState.activePopover === "Settings" && window.appState.settingsDestination === "bluetooth")
    }
    visible: visibilityState.presenting
    screen: Quickshell.screens.find(item => Hyprland.focusedMonitor && item.name === Hyprland.focusedMonitor.name)
        || Quickshell.screens[0]
    mask: Region { item: window.appState.launcherOpen ? contentLoader : null }
    focusable: appState.launcherOpen
    aboveWindows: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; bottom: true; left: true; right: true }

    // Persisted order includes removable placeholders for missing or hidden apps.
    readonly property var favoriteIds: preferences.favorites
    property var applications: DesktopEntries.applications.values
    // Bind to the applications model so favorites populate after its async startup scan.
    property string previousPage: ""
    property var pageHistory: []
    property bool restoringPage: false
    property bool normalizingPage: false
    property var pendingOrigin: null
    function captureOrigin(source) {
        pendingOrigin = {page: appState.activePopover,
            focusName: source ? source.objectName : "", scroll: detail ? detail.scrollPosition : 0};
    }
    function navigatePage(page, source) {
        captureOrigin(source);
        appState.activePopover = page;
    }
    function settingsRoute(page) {
        const route = Catalog.ipcRoute(page);
        return route && route.destination ? route : null;
    }
    function openSettings(destination, anchor) {
        if (typeof appState.openSettings === "function") appState.openSettings(destination, anchor);
        else {
            appState.activePopover = "Settings";
            Qt.callLater(() => { if (detail) detail.openSettings(destination, anchor); });
        }
    }
    function findNamed(item, name) {
        if (!item || !name) return null;
        if (item.objectName === name) return item;
        for (const child of item.children || []) {
            const found = findNamed(child, name);
            if (found) return found;
        }
        return null;
    }
    function restoreOrigin(entry) {
        const target = findNamed(card, entry.focusName);
        if (target && target.visible) target.forceActiveFocus(Qt.BacktabFocusReason);
        else if (!appState.activePopover) searchField.focusInput();
        else detail.focusBack();
        detail.restoreScroll(entry.scroll || 0);
    }
    function backPage() {
        const history = pageHistory.slice();
        const entry = history.pop() || {page: "", focusName: "", scroll: 0};
        pageHistory = history;
        restoringPage = true;
        appState.activePopover = entry.page;
        restoringPage = false;
        Qt.callLater(() => restoreOrigin(entry));
    }
    property var favorites: favoriteIds.map(id => applications.find(entry => entry && entry.id === id && !entry.noDisplay)
        || ({id: id, name: id + " (unavailable)", unavailable: true})).slice(0, window.preferences.pinLimit)
    readonly property var results: activeSearchIndex ? search(appState.searchText) : []
    property var currentItems: searching ? results : favorites
    onCurrentItemsChanged: {
        if (!searching)
            appState.selectedIndex = Math.max(0, Math.min(appState.selectedIndex, currentItems.length - 1));
    }
    property date now: new Date()
    readonly property bool detailView: Catalog.detailPages.includes(appState.activePopover)

    // Track desktop entry fields only while a launcher query needs them.
    readonly property bool searchIndexActive: appState.launcherOpen && searching
    property var selectedCategories: []
    property bool otherCategoriesExpanded: false
    readonly property bool searching: selectedCategories.length > 0 || appState.searchText.trim().length > 0
    // Subscribe to the query only after the index exists. An empty catalogue is still active.
    readonly property var activeSearchIndex: searchIndexActive ? buildSearchIndex() : null
    readonly property var searchIndex: activeSearchIndex || []
    // Reuse category counts across edits, releasing them with the picker.
    readonly property bool categorySearchActive: searchIndexActive && AppSearch.isCategoryQuery(appState.searchText.trim().toLowerCase())
    readonly property var activeCategories: categorySearchActive && activeSearchIndex
        ? AppSearch.categoryCatalog(activeSearchIndex, selectedCategories) : null
    function buildSearchIndex() {
        return applications.filter(entry => entry && !entry.noDisplay)
            .map(entry => AppSearch.normalize(entry, window.preferences.appName(entry)));
    }
    function search(raw) {
        const query = raw.trim().toLowerCase();
        if (!query && !selectedCategories.length) return [];
        const apps = AppSearch.ranked(activeSearchIndex || buildSearchIndex(), query, activeCategories, selectedCategories, otherCategoriesExpanded);
        const actions = selectedCategories.length || AppSearch.isCategoryQuery(query) ? [] : SearchProviders.search(raw).concat(Catalog.actions());
        return AppSearch.merge(apps, actions, query);
    }
    function removeCategory(index) {
        selectedCategories = selectedCategories.filter((_, i) => i !== index);
        appState.selectedIndex = 0;
        searchField.focusInput();
    }
    function launch(index) {
        const entry = currentItems[index];
        if (!entry || entry.unavailable) return;
        if (entry.kind === "categoryGroup") {
            otherCategoriesExpanded = !otherCategoriesExpanded;
            searchField.focusInput();
            return;
        }
        if (entry.kind === "category") {
            selectedCategories = selectedCategories.concat([entry]);
            appState.searchText = "";
            appState.selectedIndex = 0;
            searchField.focusInput();
            return;
        }
        if (entry.kind === "action") {
            if (entry.destination) { captureOrigin(card.Window.window ? card.Window.window.activeFocusItem : null); openSettings(entry.destination, entry.anchor || ""); return; }
            if(entry.section !== undefined) { captureOrigin(card.Window.window ? card.Window.window.activeFocusItem : null); openSettings(SettingsDestinations.resolve(entry.section).id, ""); return; }
            if (entry.page) appState.activePopover = entry.page;
            else if (entry.action === "lock" && systemActions.run("lock")) appState.launcherOpen = false;
            return;
        }
        launchCommand([entry.id + ".desktop"]);
    }
    function launchCommand(argv) {
        const request = AppLaunch.request(argv, Hyprland.usingLua);
        if (!request) return;
        Hyprland.dispatch(request);
        appState.launcherOpen = false;
    }
    function handleEscape() {
        if (appState.activePopover) {
            if (window.detailView && detail) detail.closePage();
            else backPage();
        }
        else if (categorySearchActive) appState.searchText = "";
        else if (selectedCategories.length) {
            removeCategory(selectedCategories.length - 1);
            appState.searchText = "category:";
        }
        else if (appState.searchText) appState.searchText = "";
        else appState.launcherOpen = false;
    }
    function updateOpenState() {
        if (appState.launcherOpen) {
            contentLoader.active = true;
            pageHistory = [];
            previousPage = "";
            now = new Date();
            appState.searchText = "";
            appState.activePopover = "";
            appState.selectedIndex = 0;
            Qt.callLater(() => { if (window.searchField) window.searchField.focusInput(); });
        } else {
            // Navigation belongs to this launcher visit; drafts have a separate lifetime.
            selectedCategories = [];
            otherCategoriesExpanded = false;
            settingsMemory.resetNavigation = true;
            settingsMemory.navigation = null;
        }
    }
    Timer {
        interval: Math.max(1, 60000 - (window.now.getTime() % 60000))
        running: window.visible
        repeat: true
        onTriggered: window.now = new Date()
    }
    Connections {
        target: DesktopEntries
        function onApplicationsChanged() { window.applications = DesktopEntries.applications.values }
    }
    Connections {
        target: window.appState
        function onLauncherOpenChanged() { window.updateOpenState(); }
        function onSettingsRequestChanged() {
            // A fresh search/shortcut request takes precedence over the default reopening.
            window.settingsMemory.resetNavigation = false;
            window.settingsMemory.navigation = null;
        }
        function onSearchTextChanged() {
            window.otherCategoriesExpanded = false;
            window.appState.selectedIndex = 0;
        }
        function onActivePopoverChanged() {
            if (window.normalizingPage) return;
            const requested = window.appState.activePopover;
            if (requested === "Capture") {
                window.appState.activePopover = "";
                window.appState.launcherOpen = false;
                window.captureRequested();
                return;
            }
            const route = window.settingsRoute(requested);
            if (route) {
                window.normalizingPage = true;
                window.openSettings(route.destination, route.anchor);
                window.normalizingPage = false;
            }
            const next = window.appState.activePopover;
            const previous = window.previousPage;
            window.previousPage = next;
            if (window.restoringPage || previous === next) return;
            if (next) {
                const focus = window.card && window.card.Window.window ? window.card.Window.window.activeFocusItem : null;
                window.pageHistory = window.pageHistory.concat([window.pendingOrigin || {page: previous,
                    focusName: focus ? focus.objectName : "", scroll: window.detail ? window.detail.scrollFor(previous) : 0}]);
                window.pendingOrigin = null;
                if (next !== "Settings") Qt.callLater(() => { if (window.detail) window.detail.focusBack(); });
            } else {
                window.pageHistory = [];
                if (window.visible) Qt.callLater(() => { if (window.searchField) window.searchField.focusInput(); });
            }
        }
    }

    Loader {
        id: contentLoader
        objectName: "launcherContentLoader"
        anchors.fill: parent
        opacity: visibilityState.opacity
        enabled: window.appState.launcherOpen
        active: window.visible
        sourceComponent: LauncherSurface {}
    }
    Component.onCompleted: if (appState.launcherOpen) updateOpenState()
    component LauncherSurface: Item {
        property alias cardItem: card
        property alias detailItem: detail
        property alias searchItem: searchField

        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (window.appState.activePopover) window.appState.activePopover = "";
                else window.appState.launcherOpen = false;
            }
        }
        Rectangle {
            id: card
            objectName: "launcherCard"
            readonly property real pinnedHeight: 2 * window.theme.major + header.implicitHeight + searchField.height
                + (window.favorites.length ? appGrid.preferredHeight : emptyLauncherHint.implicitHeight)
                + status.height + 3 * contentColumn.spacing
            // Measure the home page independently of search text and page visibility.
            Text {
                id: emptyLauncherHint
                visible: false
                width: contentColumn.width
                text: "Search for an app, then right-click or press Ctrl+P to pin it."
                font.family: window.theme.fontFamily
                font.pixelSize: window.theme.bodyText
                wrapMode: Text.Wrap
            }
            Keys.onPressed: event => {
                if (event.key === Qt.Key_F1) { window.navigatePage("Keyboard help", window.card.Window.window.activeFocusItem); event.accepted = true; }
            }
            Keys.onEscapePressed: event => { window.handleEscape(); event.accepted = true }
            Keys.onBackPressed: event => { window.handleEscape(); event.accepted = true }
            anchors.centerIn: parent
            width: Math.min(window.appState.activePopover === "Settings" ? window.theme.settingsPanelWidth : detail.networkConfiguring ? window.theme.networkPanelWidth : window.appState.activePopover === "Display" ? window.theme.displayPanelWidth : window.appState.activePopover === "Power" ? window.theme.powerPanelWidth : 820 * window.theme.uiScale, window.width - 32)
            height: Math.min(window.height - 32, window.appState.activePopover === "Power" ? detail.preferredHeight + 2 * window.theme.major : Math.max(pinnedHeight, window.appState.activePopover === "Settings" ? window.theme.settingsPanelHeight : window.appState.activePopover === "Display" ? window.theme.displayPanelHeight : detail.networkConfiguring ? window.theme.networkPanelHeight : window.appState.activePopover === "Audio" ? window.theme.audioPanelHeight : window.theme.launcherMinimumHeight))
            clip: true
            radius: window.theme.windowRadius
            color: window.theme.window
            border.color: window.theme.border
            border.width: 1
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                onClicked: {
                    if (window.appState.activePopover) window.appState.activePopover = "";
                }
            }

            Column {
                id: contentColumn
                anchors.fill: parent
                anchors.margins: window.theme.major
                spacing: window.theme.section
                LauncherParts.MediaHeader {
                    id: header
                    visible: !window.detailView
                    width: parent.width
                    theme: window.theme
                    mediaService: window.mediaService
                    now: window.now
                }
                LauncherParts.SearchField {
                    id: searchField
                    visible: !window.detailView
                    width: parent.width
                    theme: window.theme
                    appState: window.appState
                    itemCount: window.currentItems.length
                    categories: window.selectedCategories
                    canComplete: window.categorySearchActive && itemCount > 0
                    onRemoveRequested: index => window.removeCategory(index)
                    onResultMenuRequested: { if (window.searching) searchResults.openSelectedMenu(); }
                    onActivate: window.launch(window.appState.selectedIndex)
                    onDismissRequested: window.handleEscape()
                    onFocusControlsRequested: status.focusFirstControl()
                    onFocusPinsRequested: appGrid.focusSelected()
                    onPinRequested: {
                        const entry = window.currentItems[window.appState.selectedIndex];
                        if (entry && !entry.kind) window.preferences.toggle(entry.id);
                    }
                    onMoveRequested: offset => {
                        const i = window.appState.selectedIndex;
                        if (!window.searching && window.favorites[i] && window.favorites[i + offset]) {
                            window.preferences.move(window.favorites[i].id, window.favorites[i + offset].id);
                            window.appState.selectedIndex = i + offset;
                        }
                    }
                }
                Item {
                    id: mainPage
                    visible: !window.detailView
                    width: parent.width
                    height: visible ? Math.max(0, contentColumn.height - header.height - searchField.height - status.height - 3 * contentColumn.spacing) : 0
                    Text {
                        font.family: window.theme.fontFamily
                        FontMetrics { id: headingMetrics; font: sectionTitle.font }
                        id: sectionTitle
                        visible: text.length > 0
                        height: visible ? headingMetrics.height : 0
                        text: window.preferences.error || ""
                        textFormat: Text.PlainText
                        color: window.theme.error
                        font.pixelSize: window.theme.headingText
                        font.weight: Font.DemiBold
                        width: parent.width; elide: Text.ElideRight
                    }
                    Text {
                        font.family: window.theme.fontFamily
                        anchors { top: sectionTitle.bottom; topMargin: sectionTitle.visible ? window.theme.normal : 0; left: parent.left; right: parent.right }
                        id: emptyState
                        visible: !window.currentItems.length
                        text: window.categorySearchActive ? "No matching categories." : window.searching ? "No matching results." : "Search for an app, then right-click or press Ctrl+P to pin it."
                        wrapMode: Text.Wrap; color: window.theme.secondaryText; font.pixelSize: window.theme.bodyText
                    }
                    LauncherParts.AppGrid {
                        id: appGrid
                        selectionEnabled: searchField.inputActiveFocus
                        anchors { top: sectionTitle.bottom; topMargin: sectionTitle.visible ? window.theme.normal : 0; left: parent.left; right: parent.right; bottom: parent.bottom }
                        visible: !window.searching
                        preferences: window.preferences
                        theme: window.theme; appState: window.appState; entries: window.favorites
                        onActivated: index => window.launch(index)
                        onModifyRequested: argv => window.launchCommand(argv)
                        onFocusSearchRequested: searchField.focusInput()
                        onFocusControlsRequested: status.focusFirstControl()
                    }
                    LauncherParts.SearchResults {
                        id: searchResults
                        selectionEnabled: searchField.inputActiveFocus
                        onFocusSearchRequested: searchField.focusInput()
                        anchors { top: sectionTitle.bottom; topMargin: sectionTitle.visible ? window.theme.normal : 0; left: parent.left; right: parent.right; bottom: parent.bottom }
                        visible: window.searching
                        filtersActive: window.selectedCategories.length > 0
                        preferences: window.preferences
                        theme: window.theme; appState: window.appState; entries: window.results
                        onActivated: index => window.launch(index)
                        onModifyRequested: argv => window.launchCommand(argv)
                    }
                }
                LauncherParts.DetailView {
                    wallpaperService: window.wallpaperService
                    powerService: window.powerService; sessionSettingsService: window.sessionSettingsService;
                    integrationService: window.integrationService; brightnessService: window.brightnessService; nightLightService: window.nightLightService
                    id: detail
                    settingsMemory: window.settingsMemory
                    onBackRequested: window.backPage()
                    onSettingsRequested: (destination, anchor, source) => { window.captureOrigin(source); window.openSettings(destination, anchor); }
                    onPageRequested: (page, source) => window.navigatePage(page, source)
                    applications: window.applications
                    preferences: window.preferences
                    visible: window.detailView
                    width: parent.width
                    height: visible ? contentColumn.height : 0
                    theme: window.theme
                    appState: window.appState
                    audioService: window.audioService
                    notificationCenter: window.notificationCenter
                    networkService: window.networkService
                    bluetoothService: window.bluetoothService
                    displayService: window.displayService
                    systemActions: window.systemActions
                }
                LauncherParts.StatusRow {
                    emailService: window.preferences.emailService || null
                    notificationCenter: window.notificationCenter
                    onNativeMenuRequested: (item, position) => {
                        // Wine and other application-owned menus sit below the launcher layer.
                        visibilityState.openingNativeMenu = true;
                        window.appState.launcherOpen = false;
                        visibilityState.openingNativeMenu = false;
                        window.trayService.openNativeMenu(item, position.x, position.y);
                    }
                    onPageRequested: (page, source) => {
                        window.captureOrigin(source);
                        if (page === "Settings") {
                            // The main Settings button starts a new visit even if the
                            // launcher stayed open after returning from a shortcut.
                            window.settingsMemory.resetNavigation = true;
                            window.settingsMemory.navigation = null;
                        }
                    }
                    onFocusAppsRequested: {
                        if (window.detailView) detail.focusBack();
                        else if (!window.searching && window.favorites.length) appGrid.focusSelected();
                        else searchField.focusInput();
                    }
                    id: status
                    objectName: "launcherStatusRow"

                    powerService: window.powerService
                    visible: !window.detailView
                    width: parent.width
                    theme: window.theme
                    appState: window.appState
                    trayService: window.trayService
                    audioService: window.audioService
                    networkService: window.networkService
                    bluetoothService: window.bluetoothService
                    displayService: window.displayService
                    vpnService: window.vpnService
                    systemActions: window.systemActions
                    onRefocus: {
                        if (window.detailView) detail.focusBack();
                        else searchField.focusInput();
                    }
                }
            }
        }
    }
}
