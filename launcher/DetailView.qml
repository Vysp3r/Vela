pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import Quickshell
import "../services"

Item {
    id: root
    property var settingsMemory: ({pages: {}, navigation: null})
    function prepareUnload() {
        return !settingsLoader.item || (settingsLoader.item as SettingsPage).prepareUnload();
    }
    objectName: "launcherDetailView"
    required property var audioService
    required property var applications
    required property var preferences
    property var powerService: null
    property var sessionSettingsService: null
    property var integrationService: null
    property var brightnessService: null

    property var wallpaperService: null
    property var nightLightService: null
    required property var theme
    required property var appState
    required property var notificationCenter
    required property var networkService
    required property var bluetoothService
    required property var displayService
    required property var systemActions
    signal backRequested()
    signal pageRequested(string page, var source)
    signal settingsRequested(string destination, string anchor, var source)
    readonly property var currentPageItem: pageName === "Settings" ? settingsLoader.item : page.item
    readonly property real scrollPosition: scroller.contentY
    property string scrollPage: ""
    property var scrollPositions: ({})
    function scrollFor(name) { return scrollPositions[name] || 0; }
    function restoreScroll(value) { scroller.contentY = Math.max(0, Math.min(value, scroller.contentHeight - scroller.height)); }
    function openSettings(destination, anchor) {
        if (settingsLoader.item) (settingsLoader.item as SettingsPage).openExternalDestination(destination, anchor || "");
    }
    // A Loader may retain the previous item while the route binding changes.
    // Guard casts while the loader still retains the preceding route.
    readonly property NetworkPage loadedNetworkPage: root.currentPageItem as NetworkPage
    readonly property real preferredHeight: {
        // Only content-sized routes participate in panel sizing. During a route
        // change a viewport-sized predecessor must not feed height back into itself.
        const item = root.currentPageItem;
        let contentHeight = 0;
        if (root.pageName === "Power") {
            const power = item as PowerPage;
            if (power) contentHeight = power.implicitHeight;
        }
        return heading.height + root.theme.normal + capabilityNotice.height + root.theme.major + contentHeight;
    }
    readonly property bool networkConfiguring: pageName === "Network" && !!root.loadedNetworkPage && !!root.loadedNetworkPage.selected
    readonly property string pageName: appState.activePopover

    function cancelPending() {
        return root.currentPageItem && typeof root.currentPageItem.cancelPending === "function" ? root.currentPageItem.cancelPending() : false;
    }
    function closePage() {
        if (cancelPending()) return;
        if (pageName === "Settings" && settingsLoader.item && (settingsLoader.item as SettingsPage).goBack()) return;
        backRequested();
    }
    function runAction(name) {
        if (!systemActions.run(name)) return;
        appState.activePopover = "";
        appState.launcherOpen = false;
    }
    function focusBack() { backButton.forceActiveFocus() }
    Connections {
        target: root.appState
        function onActivePopoverChanged() { scroller.contentY = 0; root.scrollPage = root.pageName; }
    }

    // Blank space belongs to the page, not the launcher's dismiss handler.
    MouseArea { anchors.fill: parent }
    Item {
        id: heading
        width: parent.width
        implicitHeight: Math.max(backButton.height, headingText.implicitHeight)
        height: implicitHeight
        StatusButton {
            id: backButton
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(72, root.theme.bodyText * 4.5)
            theme: root.theme
            label: "‹  Back"
            onActivated: root.closePage()
        }
        Text {
            id: headingText
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: backButton.right
            anchors.leftMargin: root.theme.normal
            anchors.right: parent.right
            font.family: root.theme.fontFamily
            textFormat: Text.PlainText
            text: root.pageName === "Network" && root.loadedNetworkPage ? root.loadedNetworkPage.pageTitle
                : root.pageName
            color: root.theme.text
            font.pixelSize: root.theme.titleText
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            Accessible.role: Accessible.Heading
            Accessible.name: text
        }
    }
    CapabilityNotice {
        id: capabilityNotice
        anchors { top: heading.bottom; topMargin: root.pageName === "Settings" ? 0 : root.theme.normal; left: parent.left; right: parent.right }
        theme: root.theme; integrations: root.integrationService; appState: root.appState
        capability: ({Audio:"audio", Network:"network", Bluetooth:"bluetooth"})[root.pageName] || ""
        visible: !!root.integrationService && !!capability && needsAttention
        height: visible ? implicitHeight : 0
    }
    Flickable {
        id: scroller
        anchors { top: capabilityNotice.bottom; topMargin: root.pageName === "Settings" ? root.theme.normal : root.theme.major; bottom: parent.bottom; left: parent.left; right: parent.right }
        clip: true
        onContentYChanged: {
            if (root.scrollPage === root.pageName) {
                const positions = Object.assign({}, root.scrollPositions);
                positions[root.pageName] = contentY;
                root.scrollPositions = positions;
            }
        }
        contentHeight: root.currentPageItem ? (root.currentPageItem as Item).implicitHeight : 0
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ShellScrollBar { theme: root.theme }
        Loader {
            id: page
            objectName: root.pageName === "Settings" ? "transientDetailPageLoader" : "detailPageLoader"
            active: root.visible && !!root.Window.window && root.Window.window.visible && root.pageName !== "Settings"
            visible: root.pageName !== "Settings"
            onLoaded: pageFade.reveal()
            PageFade { id: pageFade; target: page; theme: root.theme }
            width: scroller.width - (scroller.contentHeight > scroller.height ? root.theme.normal : 0)
            // Compatibility fixtures can load the original editors directly.
            // Production navigation resolves their aliases through LauncherCatalog.
            sourceComponent: {
                switch (root.pageName) {
                case "Battery": return batteryPage;
                case "Wallpaper": return wallpaperPage;
                case "Notifications": return notificationsPage;
                case "Network": return networkPage;
                case "Bluetooth": return bluetoothPage;
                case "Display": return displayPage;
                case "Audio": return audioPage;
                case "Power": return powerPage;
                default: return null;
                }
            }
        }
        Loader {
            id: settingsLoader
            objectName: root.pageName === "Settings" ? "detailPageLoader" : "retainedSettingsLoader"
            property bool visited: false
            active: visited
            visible: root.pageName === "Settings"
            width: scroller.width
            sourceComponent: settingsPage
            Connections {
                target: root.appState
                function onActivePopoverChanged() { if (root.pageName === "Settings") settingsLoader.visited = true; }
            }
            Component.onCompleted: { if (root.pageName === "Settings") visited = true; }
        }
    }
    Component { id: batteryPage; BatteryPage { theme: root.theme; service: root.powerService } }
    Component { id: wallpaperPage; WallpaperPage { theme: root.theme; service: root.wallpaperService } }
    Component { id: settingsPage; SettingsPage { memoryStore: root.settingsMemory; audioService: root.audioService; powerService: root.powerService; networkService: root.networkService; bluetoothService: root.bluetoothService; wallpaperService: root.wallpaperService; sessionSettingsService: root.sessionSettingsService; displayService: root.displayService; integrationService: root.integrationService; brightnessService: root.brightnessService; nightLightService: root.nightLightService; notificationCenter: root.notificationCenter; theme: root.theme; systemActions: root.systemActions; preferences: root.preferences; appState: root.appState; viewportHeight: scroller.height } }
    Component {
        id: powerPage
        PowerPage { errorMessage: root.systemActions.lastError || ""; theme: root.theme; onActionRequested: action => root.runAction(action) }
    }
    Component { id: audioPage; AudioPage { theme: root.theme; audioService: root.audioService; viewportHeight: scroller.height } }
    component SectionLabel: Text {
        font.family: root.theme.fontFamily
        topPadding: 8
        bottomPadding: 2
        color: root.theme.secondaryText
        font.pixelSize: root.theme.smallText
        font.weight: Font.DemiBold
    }
    component EmptyState: DetailCard {
        width: parent.width
        theme: root.theme
        height: Math.max(112, implicitHeight)
    }
    Component { id: notificationsPage; NotificationsSettings { theme: root.theme; preferences: root.preferences; notificationCenter: root.notificationCenter } }

    Component {
        id: networkPage
        NetworkPage { theme: root.theme; networkService: root.networkService; viewportHeight: scroller.height }
    }
    Component {
        id: bluetoothPage
        BluetoothPage { theme: root.theme; bluetoothService: root.bluetoothService }
    }
    Component {
        id: displayPage
        DisplayPage { preferences: root.preferences; night: root.nightLightService; brightness: root.brightnessService; integrations: root.integrationService; appState: root.appState; theme: root.theme; displayService: root.displayService; viewportHeight: scroller.height }
    }
}
