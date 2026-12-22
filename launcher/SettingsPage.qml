pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "UiState.js" as UiState
import "../services/SettingsDestinations.js" as Destinations
Item {
    id: root
    property var displayService: null
    property var sessionSettingsService: null
    property var integrationService: null
    property var brightnessService: null
    property var nightLightService: null
    property var audioService: null
    property var powerService: null
    property var networkService: null
    property var bluetoothService: null
    property var wallpaperService: null

    property var notificationCenter: null
    required property var theme
    required property var preferences
    required property var systemActions
    required property var appState
    required property real viewportHeight
    implicitHeight: viewportHeight
    enabled: preferences.ready
    property string destination: "connectivity"
    // Owned by LauncherWindow, survives destruction of the visual tree only.
    property var memoryStore: ({pages: {}, navigation: null})
    readonly property bool uiActive: visible && (root.Window.window ? root.Window.window.visible : appState.launcherOpen)
    function trimPages() {
        for (let i=0;i<pages.count;i++) {
            const loader=pages.itemAt(i);
            if (!loader) continue;
            const selected=loader.modelData.id===pageId;
            const needed=uiActive && selected;
            if (!needed && loader.item && !loader.pinned) {
                memoryStore.pages[loader.modelData.id]=UiState.capture(loader.item);
                loader.active=false;
            } else if (needed) loader.active=true;
        }
    }
    function prepareUnload() {
        for (let i=0;i<pages.count;i++) {
            const loader=pages.itemAt(i);
            if (loader && loader.pinned) return false;
        }
        for (let i=0;i<pages.count;i++) {
            const loader=pages.itemAt(i);
            if (loader && loader.item) memoryStore.pages[loader.modelData.id]=UiState.capture(loader.item);
        }
        if (uiActive) saveNavigation();
        return true;
    }
    function saveNavigation() {
        memoryStore.navigation=Object.assign(snapshot(), {history:history});
    }
    onUiActiveChanged: {
        if (!uiActive) saveNavigation();
        Qt.callLater(function() {
            if (root.uiActive && root.memoryStore.resetNavigation) root.resetNavigation();
            root.trimPages();
        });
    }
    onDestinationChanged: Qt.callLater(trimPages)
    property var history: []
    property bool categoryListVisible: false
    readonly property bool narrow: width < theme.settingsSidebarBreakpoint
    readonly property var currentCategory: Destinations.categoryFor(destination)
    readonly property string pageId: Destinations.pageFor(destination)
    readonly property bool subpage: pageId !== currentCategory.id
    readonly property string pageTitle: currentCategory.children.find(child => child.id === pageId)?.title || currentCategory.title
    readonly property var currentPage: currentLoader() ? currentLoader().item : null
    readonly property var searchResults: Destinations.search(searchField.text)
    readonly property string visibleSection: uiActive && list.visible && !searchField.text ? destination : ""
    readonly property string visiblePage: visibleSection ? pageId : ""
    onVisiblePageChanged: {
        if (visiblePage === "appearance") preferences.desktopAppearance?.refresh();
        else if (visiblePage === "displays") displayService?.refresh();
        if (!pageFade) return;
        if (visiblePage) pageFade.reveal();
        else if (pageFade.running) pageFade.complete();
    }
    onVisibleSectionChanged: {
        if (visibleSection === "privacy.lock" && sessionSettingsService && !sessionSettingsService.pendingPolicy)
            sessionSettingsService.run({action: "reconcile"});
    }
    function focusSearchResult(index) {
        const row = searchRows.itemAt(index);
        if (row) row.forceActiveFocus(Qt.TabFocusReason);
    }
    function focusPage() {
        if (!list.visible) return;
        if (searchField.text) focusSearchResult(0);
        else if (pageHeading.visible) pageHeading.forceActiveFocus(Qt.TabFocusReason);
        else list.forceActiveFocus(Qt.TabFocusReason);
    }
    Keys.onPressed: event => {
        if (event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
            searchField.forceActiveFocus(Qt.ShortcutFocusReason);
            searchField.selectAll();
            event.accepted = true;
        }
    }
    function currentLoader() {
        for (let i=0;i<pages.count;i++) { const l=pages.itemAt(i); if(l && l.modelData.id===pageId) return l; }
        return null;
    }
    function snapshot() { return {destination:destination,scroll:list.contentY,focusName:root.Window.window && root.Window.window.activeFocusItem ? root.Window.window.activeFocusItem.objectName : "",query:searchField.text,categories:categoryListVisible}; }
    function showDestination(value, anchor, keepSidebarFocus) {
        const route=Destinations.resolve(value, anchor);
        destination=route.id;
        const page = Destinations.pageFor(route.id);
        const refreshService = page === "network" ? networkService
            : page === "bluetooth" ? bluetoothService : null;
        if (refreshService && typeof refreshService.refresh === "function") refreshService.refresh();
        trimPages();
        if(appState.settingsDestination !== undefined) appState.settingsDestination=destination;
        categoryListVisible=false;
        searchField.text="";
        list.contentY=0;
        Qt.callLater(function() {
            if (!keepSidebarFocus && root.destination === route.id && !searchField.text && !root.categoryListVisible)
                root.revealAnchor(anchor || route.anchor || route.inlineAnchor || "");
        });
    }
    function resetNavigation() {
        memoryStore.resetNavigation=false;
        memoryStore.navigation=null;
        // Capture current controls before changing pages; keep page drafts in memoryStore.pages.
        if(currentPage) memoryStore.pages[currentLoader().modelData.id]=UiState.capture(currentPage);
        if(appState.settingsAnchor !== undefined) appState.settingsAnchor="";
        showDestination("connectivity", "");
        showAllCategories();
    }
    function openExternalDestination(value, anchor) { memoryStore.resetNavigation=false; history=[]; showDestination(value,anchor); }
    function selectCategory(value, keepSidebarFocus) {
        // Sidebar selections start at the top of the selected page.
        if(destination === Destinations.resolve(value).id && !searchField.text && !categoryListVisible)return;
        history=[];
        showDestination(value, "", keepSidebarFocus);
    }
    function showAllCategories() {
        const previous = destination;
        history=[];
        searchField.text="";
        if(narrow) categoryListVisible=true;
        Qt.callLater(function(){navigation.focusDestination(previous);});
    }
    function openDestination(value, anchor) {
        const route=Destinations.resolve(value, anchor);
        if(route.id !== destination || searchField.text || categoryListVisible) history=history.concat([snapshot()]);
        showDestination(value,anchor);
    }
    function cancelIn(item) {
        if(!item || !item.visible)return false;
        // Pages with a handler own the cancellation order of their nested editors.
        if(typeof item.cancelPending === "function")return item.cancelPending();
        const children=item.children || [];
        for(let i=children.length-1;i>=0;i--)if(cancelIn(children[i]))return true;
        return false;
    }
    function cancelPending() { return cancelIn(currentPage); }
    function goBack() {
        if(cancelPending())return true;
        if(searchField.text) { searchField.text=""; searchField.forceActiveFocus(); return true; }
        if(history.length) {
            const previous=history[history.length-1]; history=history.slice(0,-1);
            showDestination(previous.destination, ""); categoryListVisible=previous.categories; searchField.text=previous.query;
            Qt.callLater(function() {
                list.contentY=previous.scroll;
                const focus=findItem(root,previous.focusName);
                if(focus && focus.visible) focus.forceActiveFocus();
                else if(searchField.text) searchField.forceActiveFocus();
                else if(navigation.visible) navigation.focusDestination(previous.destination);
                else root.focusPage();
            });
            return true;
        }
        if(narrow && !categoryListVisible) { categoryListVisible=true; Qt.callLater(function(){navigation.focusDestination(destination);}); return true; }
        return false;
    }
    function findItem(item, name) {
        if(!item || !name)return null;
        if(item.objectName===name)return item;
        const children=item.children || [];
        for(let i=0;i<children.length;i++) {const found=findItem(children[i],name);if(found)return found;}
        return null;
    }
    function revealAnchor(anchor) {
        if(!currentPage)return;
        if(typeof currentPage.revealAnchor === "function")anchor=currentPage.revealAnchor(anchor) || anchor;
        const target=anchor ? findItem(currentPage,anchor) : null;
        if(target && target.visible) { const point=target.mapToItem(pageContent,0,0); list.contentY=Math.max(0,Math.min(point.y,list.contentHeight-list.height));target.forceActiveFocus(); }
        else root.focusPage();
    }
    Component.onCompleted: {
        if(memoryStore.resetNavigation) { resetNavigation(); return; }
        const saved=memoryStore.navigation;
        showDestination(appState.settingsDestination !== undefined ? appState.settingsDestination : appState.settingsSection || 0, appState.settingsAnchor || "");
        categoryListVisible=narrow && destination === "connectivity" && !(appState.settingsAnchor || "");
        if(saved && Destinations.resolve(saved.destination).id===destination && !(appState.settingsAnchor || "")) {
            history=saved.history; searchField.text=saved.query; categoryListVisible=saved.categories;
            Qt.callLater(function(){list.contentY=saved.scroll;});
        }
    }
    Connections {
        target: root.appState
        ignoreUnknownSignals: true
        function onSettingsRequestChanged() { root.openExternalDestination(root.appState.settingsDestination,root.appState.settingsAnchor); }
        function onSettingsSectionChanged() { root.openDestination(root.appState.settingsSection, ""); }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = root.Window.window.activeFocusItem;
            let ancestor = item;
            while (ancestor && ancestor !== pageContent) ancestor = ancestor.parent;
            if (!ancestor || !list.visible) return;
            const y = item.mapToItem(pageContent, 0, 0).y;
            if (y < list.contentY) list.contentY = Math.max(0, y);
            else if (y + item.height > list.contentY + list.height)
                list.contentY = Math.max(0, Math.min(y + item.height - list.height, list.contentHeight - list.height));
        }
    }
    SettingsTextField {
        id: searchField
        objectName: "settingsSearch"
        anchors { top:parent.top; left:parent.left; right:parent.right }
        theme: root.theme
        placeholderText: "Search settings"
        Accessible.name: "Search settings"
        Keys.onDownPressed: event => {
            if (text && root.searchResults.length) root.focusSearchResult(0);
            else if (navigation.visible) navigation.focusDestination(root.destination);
            else root.focusPage();
            event.accepted = true;
        }
        onAccepted: if(root.searchResults.length)root.openDestination(root.searchResults[0].destination,root.searchResults[0].anchor)
    }
    SettingsCategoryList {
        id: navigation
        objectName: "settingsNavigation"
        theme: root.theme
        narrow: root.narrow
        destination: root.destination
        visible: !searchField.text && (!root.narrow || root.categoryListVisible)
        anchors { top:searchField.bottom; topMargin:root.theme.normal; left:parent.left; bottom:parent.bottom }
        width: root.narrow ? root.width : Math.min(root.width*0.32, Math.max(180*root.theme.uiScale,root.theme.bodyText*13))
        onActivated: destination => root.selectCategory(destination, !root.narrow)
        onContentFocusRequested: root.focusPage()
    }
    Flickable {
        id: list
        objectName: "settingsList"
        visible: !!searchField.text || !root.narrow || !root.categoryListVisible
        anchors { top:searchField.bottom; topMargin:root.theme.normal; left:parent.left; leftMargin: navigation.visible && !root.narrow ? navigation.width + root.theme.normal : 0; right:parent.right; bottom:parent.bottom }
        clip:true
        contentHeight: pageContent.implicitHeight
        boundsBehavior:Flickable.StopAtBounds
        ScrollBar.vertical:ShellScrollBar {theme:root.theme}
        Column {
            id:pageContent
            PageFade { id: pageFade; target: pageContent; theme: root.theme }
            width: Math.max(0,list.width-root.theme.normal)
            spacing:root.theme.normal
            Text {
                id: pageHeading
                objectName: "settingsSectionHeading"
                visible: !!searchField.text || ((!navigation.visible || root.subpage) && root.pageId !== "appearance.wallpaper" &&
                    !["connectivity", "sound", "displays"].includes(root.currentCategory.id))
                width: parent.width
                text: searchField.text ? "Search results" : root.pageTitle
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: root.theme.text
                font.family: root.theme.fontFamily
                font.pixelSize: root.theme.headingText
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
                Accessible.name: text
                Accessible.ignored: !visible
            }
            Repeater {
                id: searchRows
                model:searchField.text ? root.searchResults : []
                SettingsLinkRow {
                    required property var modelData
                    required property int index
                    theme:root.theme; title:modelData.name; summary:modelData.genericName
                    destination:modelData.destination; anchor:modelData.anchor
                    onActivated:root.openDestination(destination,anchor)
                    Keys.onDownPressed: root.focusSearchResult(Math.min(index + 1, searchRows.count - 1))
                    Keys.onUpPressed: {
                        if (index === 0) searchField.forceActiveFocus(Qt.BacktabFocusReason);
                        else root.focusSearchResult(index - 1);
                    }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                            root.focusSearchResult(event.key === Qt.Key_Home ? 0 : searchRows.count - 1);
                            event.accepted = true;
                        }
                    }
                }
            }
            SettingsDescription {theme:root.theme; visible:!!searchField.text && !root.searchResults.length; text:"No matching settings. Try a category or a common name, such as wallpaper."}
            Repeater {
                id:pages
                model:Destinations.pages
                Loader {
                    required property var modelData
                    width:pageContent.width
                    active:false
                    readonly property bool pinned: UiState.pinned(item)
                    onPinnedChanged: Qt.callLater(root.trimPages)
                    visible:!searchField.text && root.pageId===modelData.id
                    height:visible && item ? item.implicitHeight : 0
                    sourceComponent:root.componentFor(modelData.id)
                    onLoaded: UiState.restore(item,root.memoryStore.pages[modelData.id])
                }
            }
            SettingsDescription {theme:root.theme; visible:!!root.preferences.error; text:root.preferences.error || ""}
        }
    }

    function componentFor(id) {
        if(id === "network") return networkPage;
        if(id === "bluetooth") return bluetoothPage;
        if(id === "sound" || id.startsWith("sound.")) return audioPage;
        if(id === "power") return powerPage;
        if(id === "displays") return displayPage;
        if(id === "displays.brightness" || id === "displays.night-light") return comfortPage;
        if(id === "appearance.wallpaper") return wallpaperPage;
        if(id.indexOf("appearance") === 0) return appearancePage;
        if(id === "notifications.email") return emailPage;
        if(id.indexOf("notifications") === 0) return notificationsPage;
        if(id === "keyboard.help") return keyboardHelpPage;
        if(id === "system.about") return aboutPage;
        return aboutPage;
    }
    Component { id:networkPage; Column { Loader {width:parent.width; active:!!root.networkService; sourceComponent:NetworkPage {theme:root.theme;networkService:root.networkService;viewportHeight:Math.max(240,list.height-(pageHeading.visible ? pageHeading.height+root.theme.normal : 0))}} SettingsDescription {theme:root.theme; visible:!root.networkService; text:"This service is unavailable in this session."} } }
    Component { id:bluetoothPage; Column { Loader {width:parent.width; active:!!root.bluetoothService; sourceComponent:BluetoothPage {theme:root.theme;bluetoothService:root.bluetoothService}} SettingsDescription {theme:root.theme; visible:!root.bluetoothService; text:"This service is unavailable in this session."} } }
    Component {
        id: audioPage
        Column {
            id: audioPanel
            readonly property string route: parent.modelData.id
            function revealAnchor(anchor) {
                return ["audioViewSelector", "audioInput", "audioApplications"].includes(anchor) ? "audioViewHint" : anchor;
            }
            Loader {
                width: parent.width
                active: !!root.audioService
                sourceComponent: AudioPage {
                    theme: root.theme
                    audioService: root.audioService
                    embedded: true
                    viewportHeight: Math.max(240, list.height)
                    currentTab: audioPanel.route === "sound.input" ? AudioPage.Input
                        : audioPanel.route === "sound.applications" ? AudioPage.Applications : AudioPage.Output
                }
            }
            SettingsDescription {
                theme: root.theme
                visible: !root.audioService
                text: "This service is unavailable in this session."
            }
        }
    }
    Component {
        id: displayPage
        Column {
            spacing: root.theme.normal
            function revealAnchor(anchor) {
                if (!anchor && monitorEditor.item?.pending) return "displayConfirmation";
                return anchor;
            }
            Loader {
                id: monitorEditor
                width: parent.width
                active: !!root.displayService
                sourceComponent: DisplayPage {
                    theme: root.theme
                    displayService: root.displayService
                    embedded: true
                    viewportHeight: Math.max(240, list.height - (pageHeading.visible ? pageHeading.height + root.theme.normal : 0))
                    onPendingChanged: if (pending) Qt.callLater(() => {
                        if (root.visiblePage === "displays" && pending)
                            root.revealAnchor("displayConfirmation");
                    })
                }
            }
            SettingsDescription {
                theme: root.theme
                visible: !root.displayService
                text: "Display settings are unavailable in this session."
            }
        }
    }
    Component {
        id: comfortPage
        ComfortPage {
            nightLightPage: parent.modelData.id === "displays.night-light"
            theme: root.theme
            preferences: root.preferences
            night: root.nightLightService
            brightness: root.brightnessService
        }
    }
    Component {
        id: powerPage
        Column {
            spacing: root.theme.major
            Loader {
                width: parent.width
                active: !!root.powerService
                sourceComponent: BatteryPage {
                    theme: root.theme
                    service: root.powerService
                    pageOpen: root.visiblePage === "power"
                }
            }
            SettingsDescription {
                theme: root.theme
                visible: !root.powerService
                text: "Power settings are unavailable in this session."
            }
            ScreenLockPage {
                width: parent.width
                theme: root.theme
                service: root.sessionSettingsService
            }
        }
    }
    Component { id:keyboardHelpPage; KeyboardHelpPage { theme:root.theme } }

    Component {
        id: appearancePage
        AppearanceSettings {
            theme: root.theme
            preferences: root.preferences
        }
    }

    Component { id:emailPage; EmailSettings { theme:root.theme; service:root.preferences.emailService || null } }
    Component { id:notificationsPage; NotificationsSettings {theme:root.theme;preferences:root.preferences;notificationCenter:root.notificationCenter} }

    Component {
        id: aboutPage
        AboutPage {
            theme: root.theme
            setupAvailable: !!root.integrationService?.setup
            onLinkRequested: url => root.systemActions.openUrl(url)
            onSetupRequested: root.integrationService.setup.open("")
        }
    }
    Component { id:wallpaperPage; Column { function revealAnchor(anchor) { return wallpaperLoader.item ? wallpaperLoader.item.revealAnchor(anchor) : anchor; } Loader { id:wallpaperLoader; width:parent.width;active:!!root.wallpaperService;sourceComponent:WallpaperPage {theme:root.theme;service:root.wallpaperService} } SettingsDescription {theme:root.theme;visible:!root.wallpaperService;text:"This service is unavailable in this session."} } }

}
