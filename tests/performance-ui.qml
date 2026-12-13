//@ pragma UseQApplication
import QtQuick
import QtQuick.Controls
import Quickshell
import QtTest
import "launcher"
import "services"
import "."

ShellRoot {
    id: root
    Theme { id: theme; lightTheme: prefs.effectiveLightTheme; oledBlack: prefs.oledBlack; reducedMotion: prefs.reducedMotion }
    State { id: state; launcherOpen: true }
    Preferences { id: prefs }
    AudioService { id: disconnectedAudio }
    QtObject {
        id: vpnEvents
        property var vpn: ({profiles: [], devices: [], visible: false})
        property string error: ""
        function refresh() {}
    }
    VpnService { id: testVpn; events: vpnEvents }
    BluetoothService { id: disconnectedBluetooth }
    QtObject { id: streamAudioA; property real volume: .5; property bool muted: false }
    QtObject { id: streamAudioB; property real volume: .5; property bool muted: false }
    MediaService { id: testMedia; players: [testPlayer] }
    QtObject {
        id: testPlayer
        property string dbusName: "test.player"
        property string identity: "Test player"
        property string trackTitle: "A track title in the now-playing summary"
        property string trackArtist: "Test artist"
        property string trackAlbum: "Test album"
        property string trackArtUrl: ""
        property bool isPlaying: false
        property bool canTogglePlaying: true
        property bool canGoPrevious: true
        property bool canGoNext: true
        function togglePlaying() { isPlaying = !isPlaying; }
        function previous() {}
        function next() {}
    }
    QtObject {
        id: actionMock
        property bool busy: false
        property string actionErrorText: ""
        property string actionFeedbackKey: ""
    }
    StatusButton {
        id: actionButton
        theme: theme
        label: "Make visible"
        actionService: actionMock
        onActivated: { actionMock.actionErrorText = ""; actionMock.busy = true; }
    }
    StatusButton { id: otherActionButton; theme: theme; label: "Turn off"; actionService: actionMock }
    QtObject {
        id: nodeAudio
        property bool muted: false
        property real volume: 0.5
    }
    QtObject {
        id: output
        property string name: "Mock output"
        property string description: "Living room output"
        property bool ready: true
        property bool isStream: false
        property bool isSink: true
        property var audio: nodeAudio
    }
    QtObject {
        id: input
        property string name: "Mock microphone"
        property string description: "Microphone"
        property bool ready: true
        property bool isStream: false
        property bool isSink: false
        property var audio: nodeAudio
    }
    QtObject {
        id: mock
        property var items: []
        property var devices: []
        property var connected: []
        property bool available: false
        property bool visible: false
        property bool busy: false
        property string lastError: ""
        property string actionFeedbackKey: ""
        property string actionErrorText: ""
        property string feedback: ""
        signal actionFinished(string action, bool success)
        property var networkRequest: ({})
        function perform(action, data) { networkRequest = {action: action, data: data}; }
        property string summary: "Disconnected"
        property var status: ({devices: [], networks: [], profiles: [], wifi: null, wifiEnabled: false,
            available: false, powered: false, mode: "Desktop", tvConnected: false,
            desktopCaption: "Desktop monitors", desktopScaleLabel: "1.5", tvScale: 1.5,
            outputs: [0, 1, 2, 3].map(i => ({name: "DP-" + (i + 1), model: "Studio 27", description: "Studio 27 0xDEADBEEF", enabled: i !== 2, mode: "1920x1080@60.00", modes: ["1920x1080@120.00", "1920x1080@59.94", "1920x1080@60.00", "2560x1440@60.00"], x: (i % 2) * 1920 - 1920, y: Math.floor(i / 2) * 1080, scale: 1, transform: i === 3 ? 1 : 0, vrr: 2, cm: "srgb", bitdepth: 8, capabilities: {vrr: true, hdr: true, wideColor: true}, recommendations: {colorMode: "auto", vrr: 2, resolution: "1920x1080"}, supportedVrrModes: [-1, 0, 1, 2, 3], supportedColorModes: ["srgb", "auto", "hdr", "hdredid", "wide", "edid"]}))})
        property bool dnd: false
        property double dndUntil: 0
        property var outputs: [output]
        property var inputs: [input]
        property var cards: []
        function cardFor(node) { return node === output && cards.length ? cards[0] : null; }
        property var disabledCards: []
        function inactiveCards(isOutput) { return disabledCards; }
        function deviceName(node) { return prefs.audioNames[node.name] || node.description || node.name; }
        function rename(node, name) { prefs.setAudioName(node.name, name); }
        function setProfile(card, profile) { requestedActions = requestedActions.concat(["audio-profile:" + profile]); }
        property var streams: []
        function groupApplications(nodes) { return disconnectedAudio.groupApplications(nodes); }
        function nodesForTab(tab) { return []; }
        function streamName(node, index, peers) { return disconnectedAudio.streamName(node, index, peers); }
        property bool ready: true
        property var sink: output
        property var source: input
        property bool pairing: false
        property bool scanning: false
        property string pairingName: "Headphones"
        property var pairingPrompt: ({kind: "", value: ""})
        property string notice: ""
        function stopScan() { scanning = false; }
        function startScan() { scanning = true; }
        function cancelPairing() { pairing = false; pairingPrompt = {kind: "", value: ""}; }
        function setTrusted(address, enabled) { requestedActions = requestedActions.concat(["bluetooth-trust:" + address + ":" + enabled]); }
        function setBlocked(address, enabled) { requestedActions = requestedActions.concat(["bluetooth-block:" + address + ":" + enabled]); }
        function pairDevice(address) { pairing = true; }
        function respondPairing(accept, value) { requestedActions = requestedActions.concat(["bluetooth-pair:" + accept + ":" + value]); cancelPairing(); }
        function forget(address) { requestedActions = requestedActions.concat(["bluetooth-forget:" + address]); }
        function refresh() {}
        function applySettings(outputs) { requestedActions = requestedActions.concat(["display-apply"]); }
        function select(node) { if (node.isSink) sink = node; else source = node; }
        property var requestedActions: []
        function openUrl(url) { requestedActions = requestedActions.concat(["url:" + url]); }
        function run(name) { requestedActions = requestedActions.concat([name]); return false; }
        function actionsFor(id) { return []; }
    }
    LauncherWindow {
        id: launcher
        TestCase { id: keys; name: "LauncherInput"; when: false }
        theme: theme; appState: state; preferences: prefs; audioService: mock
        trayService: mock; mediaService: testMedia; notificationCenter: mock
        networkService: mock; bluetoothService: mock; displayService: mock
        vpnService: testVpn; systemActions: mock
    }
    Timer {
        id: shot; interval: 180
        onTriggered: {
            const card = launcher.contentItem.children.find(item => item.objectName === "launcherCard");
            if (!(card.width > 0 && card.height > 0)) throw Error("Invalid card dimensions");
            card.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-" + root.step + ".png")));
        }
    }
    function itemCount(item) { let count=1;for(const child of item.children || [])count+=itemCount(child);return count; }
    function findItem(item, name) {
        if (item.objectName === name) return item;
        for (const child of item.children || []) { const found = findItem(child, name); if (found) return found; }
        return null;
    }
    function checkDetailIcons(item) {
        if (item.hasIcon !== undefined && item.iconName !== undefined && item.appIconSource !== undefined) {
            if (!item.iconName && !item.appIconSource && item.hasIcon) throw Error("Empty detail icon reserves space");
            if (item.iconName && !item.appIconSource) {
                const icon = root.findItem(item, "detailCardIcon");
                if (!String(icon.iconSource).endsWith(item.iconName + ".svg") || icon.status !== Image.Ready)
                    throw Error("Built-in detail icon missing: " + item.iconName);
            }
        }
        if (item.visible && item.label !== undefined && item.iconName !== undefined) {
            const image = root.findItem(item, "statusButtonIcon");
            if (image) {
                if (item.iconName && (!image.visible || image.status !== Image.Ready))
                    throw Error("Shared button icon missing: " + item.iconName);
                if (!item.iconName && (image.visible || !root.findItem(item, "statusButtonLabel").visible))
                    throw Error("Text-only shared button lost its label: " + item.label);
            }
        }
        for (const child of item.children || []) checkDetailIcons(child);
    }
    Component {
        id: displayFitComponent
        DisplayPage { width: 952; viewportHeight: 740 }
    }
    property int step: 0
    property bool checking: false
    Timer {
        interval: 500; repeat: true; running: true
        onTriggered: {
            if (root.checking) return;
            root.checking = true;
            try {
                if (root.step === 0) {
                    const networkButton = root.findItem(launcher.contentItem, "statusNetworkButton");
                    const normalNetworkIcon = networkButton.iconName;
                    for (const type of ["vpn", "wireguard"]) {
                        for (const phase of ["connecting", "active", "disconnecting", "disconnected"]) {
                            vpnEvents.vpn = {profiles: [{name: "Test VPN", type: type, state: phase}], devices: [], visible: true};
                            keys.wait(1);
                            if (networkButton.iconName !== (phase === "active" ? "network-vpn-symbolic" : normalNetworkIcon))
                                throw Error("Incorrect Network VPN icon for " + type + ": " + phase);
                            if (networkButton.detail.includes("VPN connected") !== (phase === "active"))
                                throw Error("Incorrect VPN connection tooltip");
                        }
                    }
                    vpnEvents.vpn = {profiles: [], devices: [], visible: false};
                    keys.wait(1);
                    if (networkButton.iconName !== normalNetworkIcon) throw Error("Network icon did not recover after VPN removal");
                    actionButton.trigger();
                    if (actionButton.displayLabel !== "Applying…" || otherActionButton.displayLabel !== "Turn off") throw Error("Action feedback must stay on the clicked button");
                    actionMock.busy = false;
                    actionMock.actionErrorText = "Permission denied";
                    if (actionButton.displayLabel !== "Failed · Retry" || actionButton.actionError !== "Permission denied") throw Error("Action failure feedback missing");
                    actionButton.trigger();
                    if (actionButton.displayLabel !== "Applying…") throw Error("Action retry failed");
                    actionMock.busy = false;
                    if (actionButton.displayLabel !== "Make visible") throw Error("Completed action label not restored");
                    actionMock.busy = true;
                    if (actionButton.submitted) throw Error("Unrelated action retained old feedback");
                    actionMock.busy = false;
                    prefs.favorites = ["a", "b", "c"]; prefs.move("c", "a");
                    if (prefs.favorites.join() !== "c,a,b") throw Error("Reorder failed");
                    prefs.toggle("a"); if (prefs.favorites.join() !== "c,b") throw Error("Unpin failed");
                    prefs.save();
                    launcher.applications = [{id: "a", name: "Audio editor"}, {id: "b", name: "Audio"}, {id: "c", name: "Some audio"}];
                    const ranked = launcher.search("audio");
                    if (ranked.slice(0, 3).map(e => e.id).join() !== "b,a,c") throw Error("App ranking changed");
                    state.searchText = "Some audio";
                    keys.keyClick(Qt.Key_P, Qt.ControlModifier);
                    if (prefs.favorites.includes("c")) throw Error("Ctrl+P failed");
                    keys.keyClick(Qt.Key_P, Qt.ControlModifier);
                    if (prefs.favorites.join() !== "b,c") throw Error("Ctrl+P repin failed");
                    state.searchText = "";
                    keys.keyClick(Qt.Key_Right, Qt.ControlModifier);
                    if (prefs.favorites.join() !== "c,b") throw Error("Ctrl+Right failed");
                    state.searchText = "audio";
                    const cachedIndex = launcher.searchIndex;
                    launcher.search("some"); launcher.search("audio"); launcher.search("nonexistent");
                    if (launcher.searchIndex !== cachedIndex) throw Error("Typing rebuilt normalized application fields");
                    const previousApplications = launcher.applications;
                    launcher.applications = previousApplications.concat([{id: "new-entry", name: "New Entry", noDisplay: false}]);
                    if (!launcher.search("new entry").some(e => e.id === "new-entry")) throw Error("New desktop entry missing from index");
                    launcher.applications = previousApplications;
                    if (launcher.search("new entry").some(e => e.id === "new-entry")) throw Error("Removed desktop entry retained in index");
                    if (!launcher.results.some(r => r.page === "Audio")) throw Error("Action search failed");
                    if (!prefs.iconUrl("/tmp/icon #1.png").endsWith("icon%20%231.png")) throw Error("Icon path encoding failed");
                }
                if (root.step === 8) {
                    state.activePopover = ""; state.searchText = "";
                    keys.wait(50);
                    const first = root.findItem(launcher.contentItem, "pin-c");
                    const second = root.findItem(launcher.contentItem, "pin-b");
                    keys.mousePress(first, first.width / 2, first.height / 2);
                    keys.mouseMove(first, first.width / 2 + 20, first.height / 2, 30);
                    keys.mouseMove(second, second.width / 2, second.height / 2, 30);
                    keys.mouseRelease(second, second.width / 2, second.height / 2);
                    if (prefs.favorites.join() !== "b,c") throw Error("Drag reorder failed: " + prefs.favorites);
                    prefs.move("c", "b");
                    const card = root.findItem(launcher.contentItem, "launcherCard");
                    const search = root.findItem(launcher.contentItem, "launcherSearch");
                    prefs.favorites = ["c"];
                    keys.wait(20);
                    const oneRowHeight = card.pinnedHeight;
                    prefs.favorites = ["c", "b", "a", "d", "e"];
                    keys.wait(20);
                    const twoRowHeight = card.height;
                    const twoRowNaturalHeight = card.pinnedHeight;
                    if (!(card.pinnedHeight > oneRowHeight) || twoRowHeight !== Math.min(launcher.height - 32, Math.max(card.pinnedHeight, theme.launcherMinimumHeight))) throw Error("Pinned height does not respect row count and shared minimum");
                    state.selectedIndex = 0; search.forceActiveFocus();
                    keys.keyClick(Qt.Key_Down);
                    if (!root.findItem(launcher.contentItem, "pin-c").activeFocus) throw Error("Down skips first pin");
                    keys.keyClick(Qt.Key_Right); keys.keyClick(Qt.Key_Right);
                    keys.keyClick(Qt.Key_Right); keys.keyClick(Qt.Key_Right);
                    if (state.selectedIndex !== 3) throw Error("Right crosses row edge");
                    keys.keyClick(Qt.Key_Down);
                    if (state.selectedIndex !== 4) throw Error("Down skips partial last row");
                    keys.keyClick(Qt.Key_Down); keys.keyClick(Qt.Key_Up);
                    if (!root.findItem(launcher.contentItem, "pin-e").activeFocus) throw Error("Footer Up does not return to pin");
                    keys.keyClick(Qt.Key_Up); keys.keyClick(Qt.Key_Up);
                    if (!search.activeFocus) throw Error("Up does not return to search");
                    prefs.favorites = ["c", "b", "a", "d", "e", "f", "g", "h"];
                    for (const id of ["i", "j", "k", "l", "m"]) prefs.toggle(id);
                    keys.wait(20);
                    if (prefs.favorites.length !== 12 || !root.findItem(launcher.contentItem, "pin-l")
                        || root.findItem(launcher.contentItem, "pin-m")) throw Error("Twelve-pin limit failed");
                    if (!(card.pinnedHeight > twoRowNaturalHeight) || card.height !== Math.min(launcher.height - 32, Math.max(card.pinnedHeight, theme.launcherMinimumHeight))) throw Error("Third row does not respect shared minimum");
                    prefs.favorites = []; keys.wait(20);
                    if (!(card.pinnedHeight > 0 && card.pinnedHeight < oneRowHeight) || card.height !== Math.min(launcher.height - 32, Math.max(card.pinnedHeight, theme.launcherMinimumHeight))) throw Error("Empty launcher height invalid");
                    prefs.favorites = ["c", "b"]; prefs.save();
                }
                const pages = ["", "Audio", "Network", "Bluetooth", "Display", "Notifications", "Power", "Settings", ""];
                if (root.step === 8) {
                    state.searchText = "";
                    prefs.favorites = ["c", "b", "missing1", "missing2", "missing3", "missing4", "missing5", "missing6"];
                }
                theme.uiScale = root.step >= pages.length ? 1.25 : 1;
                prefs.setLightTheme(root.step >= pages.length);
                state.activePopover = "";
                state.searchText = "";
                keys.wait(20);
                const pageCard = root.findItem(launcher.contentItem, "launcherCard");
                const homeHeight = pageCard.height;
                state.searchText = "audio";
                keys.wait(20);
                if (pageCard.height !== homeHeight) throw Error("Search resized the launcher");
                state.searchText = "";
                if (pages[root.step % pages.length] === "Settings") {
                    const settingsButton = root.findItem(launcher.contentItem, "shellSettingsButton");
                    if (!settingsButton) throw Error("Missing launcher settings button");
                    settingsButton.trigger();
                    if (state.activePopover !== "Settings") throw Error("Settings button did not open page");
                } else state.activePopover = pages[root.step % pages.length];
                keys.wait(20);
                const expectedHeight = state.activePopover === "Display" ? Math.min(launcher.height - 32, Math.max(pageCard.pinnedHeight, theme.displayPanelHeight)) : state.activePopover === "Audio" ? Math.min(launcher.height - 32, Math.max(pageCard.pinnedHeight, theme.audioPanelHeight)) : homeHeight;
                if (state.activePopover !== "Power" && pageCard.height !== expectedHeight) throw Error("Unexpected page height: " + state.activePopover);
                if (root.findItem(launcher.contentItem, "launcherStatusRow").visible === launcher.detailView)
                    throw Error("Detail footer visibility failed");
                if (state.activePopover) {
                    const chosen = state.activePopover;
                    if (chosen === "Bluetooth") { mock.scanning = true; mock.pairing = true; }
                    state.launcherOpen = false;
                    keys.wait(10);
                    const loader = root.findItem(launcher.contentItem, "detailPageLoader");
                    if (loader.item) throw Error("Closed launcher retained detail page " + chosen);
                    if (chosen === "Bluetooth" && (mock.scanning || mock.pairing)) throw Error("Closing Bluetooth left discovery or pairing running");
                    state.launcherOpen = true;
                    state.activePopover = chosen;
                    keys.wait(10);
                    if (!loader.item) throw Error("Detail page did not reload " + chosen);
                }
                if (state.activePopover === "Notifications") console.log("PERF_NOTIFICATION_ITEMS",root.itemCount(launcher.contentItem));
                if (state.activePopover === "Settings") {
                    const settings=root.findItem(launcher.contentItem,"detailPageLoader").item;
                    settings.openDestination("appearance", ""); keys.wait(40);
                    if (root.findItem(settings,"settingsNavigation").labels.length !== 6) throw Error("Settings sections missing");
                    root.findItem(settings,"themeModeCombo").activated(root.step >= pages.length ? 1 : 2);
                }
                if (state.activePopover === "Display") {
                    const displayPage = root.findItem(launcher.contentItem, "displayPage");
                    if (theme.uiScale === 1) {
                        const fitPage = displayFitComponent.createObject(launcher.contentItem, {theme: theme, displayService: mock, opacity: 0});
                        keys.wait(20);
                        const fitList = root.findItem(fitPage, "displaySettingsList");
                        if (fitList.contentHeight > fitList.height + 1) throw Error("Normal Display panel requires unnecessary scrolling");
                        fitPage.viewportHeight = 400;
                        keys.wait(20);
                        if (fitList.contentHeight <= fitList.height) throw Error("Small Display panel lost scrolling fallback");
                        fitPage.destroy();
                    }
                    const selector = root.findItem(launcher.contentItem, "displaySelector");
                    const resolutionOptions = root.findItem(launcher.contentItem, "displayResolution");
                    const refreshOptions = root.findItem(launcher.contentItem, "displayRefreshRate");
                    if (resolutionOptions.model[resolutionOptions.recommendedIndex] !== "1920x1080") throw Error("Native resolution recommendation incorrect");
                    if (refreshOptions.model[refreshOptions.recommendedIndex] !== "120.00 Hz") throw Error("Maximum refresh recommendation incorrect");
                    resolutionOptions.activated(resolutionOptions.model.indexOf("2560x1440"));
                    if (refreshOptions.model[refreshOptions.recommendedIndex] !== "60.00 Hz") throw Error("Refresh recommendation did not follow selected resolution");
                    resolutionOptions.activated(resolutionOptions.model.indexOf("1920x1080"));
                    displayPage.update("mode", "1920x1080@60.00");
                    if (selector.count !== 4 || selector.model.some(label => label.includes("0x") || label.includes("DP-"))) throw Error("Display labels contain hardware details");
                    if (root.findItem(launcher.contentItem, "displayPreview2").visible || !selector.model[2].includes("Off")) throw Error("Disabled displays should appear only in the selector");
                    selector.activated(2); keys.wait(10);
                    if (displayPage.selected !== 2) throw Error("Disabled display selection failed");
                    const preview = root.findItem(launcher.contentItem, "displayPreview3");
                    preview.forceActiveFocus(); keys.keyClick(Qt.Key_Space); keys.wait(10);
                    if (displayPage.selected !== 3 || selector.currentIndex !== 3) throw Error("Preview selection failed");
                    const stableHeight = pageCard.height;
                    if (pageCard.width !== Math.min(launcher.width - 32, theme.displayPanelWidth)) throw Error("Display panel width incorrect");
                    if (Math.abs(pageCard.x + pageCard.width / 2 - launcher.contentItem.width / 2) > 1
                        || Math.abs(pageCard.y + pageCard.height / 2 - launcher.contentItem.height / 2) > 1) throw Error("Display expansion is not centered");

                    const originalX = displayPage.draft[3].x;
                    preview.forceActiveFocus(); keys.keyClick(Qt.Key_Right); keys.wait(10);
                    if (displayPage.draft[3].x !== originalX + 20 || displayPage.draft[0].x !== -1920) throw Error("Keyboard arrangement affected wrong display");
                    keys.keyClick(Qt.Key_Right, Qt.ShiftModifier); keys.wait(10);
                    if (displayPage.draft[3].x !== originalX + 21) throw Error("Fine positioning lost keyboard focus");
                    const overview = preview.parent;
                    const neighbor = overview.boxes[0];
                    const snapped = overview.snapPosition(3, neighbor.x + neighbor.w + 1, neighbor.y + 1);
                    if (snapped.x !== neighbor.x + neighbor.w || snapped.y !== neighbor.y) throw Error("Monitor edges did not snap");
                    const beforeDrag = displayPage.draft[3].x;
                    const dragPreview = root.findItem(launcher.contentItem, "displayPreview3");
                    const centerX = dragPreview.width / 2, centerY = dragPreview.height / 2;
                    keys.mousePress(dragPreview, centerX, centerY);
                    keys.mouseMove(dragPreview, centerX + 40, centerY, 30);
                    keys.mouseRelease(dragPreview, centerX, centerY);
                    keys.wait(10);
                    const arrangedX = displayPage.draft[3].x;
                    if (arrangedX === beforeDrag || displayPage.draft[0].x !== -1920) throw Error("Dragging did not stage the selected display position");
                    if (pageCard.height !== stableHeight) throw Error("Display selection resized panel");
                    pageCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-display-layout-" + root.step + ".png")));
                    keys.wait(30);

                    const color = root.findItem(launcher.contentItem, "displayColorMode");
                    const vrr = root.findItem(launcher.contentItem, "displayVrr");
                    const depth = root.findItem(launcher.contentItem, "displayColorDepth");
                    if (!color.visible || !vrr.visible || !depth.visible) throw Error("Color and refresh controls must always be exposed");
                    if (color.values[color.recommendedIndex] !== "auto" || vrr.values[vrr.recommendedIndex] !== 2) throw Error("Supported recommendations missing");
                    if (vrr.displayText.includes("Recommended") || depth.displayText.includes("Recommended")) throw Error("Closed dropdowns must not include recommendation labels");
                    color.forceActiveFocus(); keys.keyClick(Qt.Key_Space); keys.wait(10);
                    keys.keyClick(Qt.Key_Down); keys.wait(10);
                    const colorOption = color.popup.contentItem.itemAtIndex(color.highlightedIndex);
                    if (!colorOption || !colorOption.description.startsWith(color.optionDescriptions[color.highlightedIndex])) throw Error("Highlighted color option missing tooltip description");
                    keys.wait(550);
                    if (!(colorOption.tooltip || colorOption.ToolTip).visible || (colorOption.tooltip || colorOption.ToolTip).text !== colorOption.description) throw Error("Keyboard option tooltip not visible");
                    keys.keyClick(Qt.Key_Escape);
                    color.activated(color.values.indexOf("auto"));
                    depth.activated(0);
                    if (color.displayText !== "Automatic color (sRGB)") throw Error("Automatic 8-bit caption incorrect");
                    depth.activated(1);
                    if (color.displayText !== "Automatic color (Wide gamut)") throw Error("Automatic 10-bit caption incorrect");
                    if (color.model.some(label => label.includes("Automatic color ("))) throw Error("Resolved caption must not alter popup option labels");
                    color.activated(color.values.indexOf("hdr"));
                    if (displayPage.output.cm !== "hdr" || displayPage.output.bitdepth !== 10) throw Error("HDR must select 10-bit output");
                    if (depth.recommendedIndex !== 1) throw Error("HDR should recommend 10-bit color");
                    if (depth.enabled || depth.currentIndex !== 1) throw Error("HDR color depth must be locked to 10-bit");
                    if (depth.opacity !== theme.disabledOpacity || depth.background.border.color.toString() !== "#00000000") throw Error("Locked color depth lacks disabled styling");
                    depth.activated(0);
                    if (displayPage.output.bitdepth !== 10) throw Error("HDR color depth changed while locked");
                    color.activated(color.values.indexOf("hdredid"));
                    if (depth.enabled || depth.currentIndex !== 1) throw Error("EDID HDR must also lock 10-bit color");
                    const supportedOutputs = mock.status.outputs;
                    const selectedName = displayPage.output.name;
                    displayPage.update("cm", "srgb"); displayPage.update("vrr", 0);
                    if (!depth.enabled) throw Error("SDR must restore color-depth editing");
                    if (depth.opacity !== 1) throw Error("SDR color depth still appears disabled");
                    depth.activated(0);
                    if (displayPage.output.bitdepth !== 8) throw Error("SDR color depth did not change");
                    mock.status = Object.assign({}, mock.status, {outputs: supportedOutputs.map(m => m.name === selectedName ? Object.assign({}, m, {
                        capabilities: {vrr: false, hdr: false, wideColor: false}, recommendations: {colorMode: "auto", vrr: 0}, supportedVrrModes: [-1, 0], supportedColorModes: ["srgb"]
                    }) : m)});
                    keys.wait(10);
                    if (vrr.visible || color.values.includes("hdr") || color.values.includes("wide")) throw Error("Unsupported options should be hidden");
                    displayPage.update("cm", "hdr"); displayPage.update("vrr", 2);
                    keys.wait(10);
                    if (!color.values.includes("hdr") || !color.model.some(label => label.includes("current")) || displayPage.output.cm !== "hdr") throw Error("Existing color mode silently lost");
                    if (color.values[color.recommendedIndex] !== "srgb" || vrr.values[vrr.recommendedIndex] !== 0) throw Error("Recommendations did not fall back from unsupported current modes");
                    if (!vrr.visible || vrr.values.includes(1) || !vrr.values.includes(2)) throw Error("Existing VRR mode must remain visible without exposing unsupported choices");
                    mock.status = Object.assign({}, mock.status, {outputs: supportedOutputs});
                    keys.wait(10);
                    const rate = root.findItem(launcher.contentItem, "displayRefreshRate");
                    if (JSON.stringify(rate.model) !== JSON.stringify(["59.94 Hz", "60.00 Hz", "120.00 Hz"]) || rate.currentIndex !== 1) throw Error("Refresh rates must sort numerically and preserve current selection");
                    rate.activated(0);
                    if (displayPage.output.mode !== "1920x1080@59.94") throw Error("Refresh selection lost exact advertised mode");
                    const apply = root.findItem(launcher.contentItem, "applyDisplaySettings");
                    keys.wait(10);
                    if (!apply.enabled) throw Error("Display edits did not enable Apply");
                    apply.activated();
                    if (mock.requestedActions.slice(-1)[0] !== "display-apply") throw Error("Display Apply not forwarded");
                }
                if (state.activePopover === "Audio") {
                    keys.wait(20);
                    const navigation = root.findItem(launcher.contentItem, "audioNavigation");
                    const list = root.findItem(launcher.contentItem, "audioDeviceList");
                    if (!navigation || !list || list.height <= 0) throw Error("Missing audio sidebar layout");
                    const page = navigation.parent;
                    const buttons = navigation.labels.map((_, i) => navigation.itemAt(i));
                    if (buttons.length !== 3 || !buttons[0].checked) throw Error("Missing audio sections");
                    if (!page.wideNavigation || buttons[1].y <= buttons[0].y) throw Error("Audio sidebar is not vertical");
                    if (root.findItem(list, "audioNameEditor") || root.findItem(list, "audioHardwareProfile")) throw Error("Collapsed device controls were instantiated");
                    root.findItem(list, "audioDeviceSettings").activated();
                    const muteControl = root.findItem(list, "audioMute");
                    nodeAudio.volume = .1;
                    if (muteControl.iconName !== "audio-volume-low-symbolic") throw Error("Low volume icon missing");
                    nodeAudio.volume = .5;
                    if (muteControl.iconName !== "audio-volume-medium-symbolic") throw Error("Medium volume icon missing");
                    nodeAudio.volume = .9;
                    if (muteControl.iconName !== "audio-volume-high-symbolic") throw Error("High volume icon missing");
                    muteControl.activated();
                    if (muteControl.iconName !== "audio-volume-muted-symbolic" || muteControl.label !== "Unmute") throw Error("Muted volume icon missing");
                    muteControl.activated(); nodeAudio.volume = .5;
                    const nameField = root.findItem(list, "audioNameEditor");
                    nameField.text = "Desk speakers";
                    nameField.accepted();
                    keys.wait(10);
                    if (mock.deviceName(output) !== "Desk speakers") throw Error("Audio rename not saved");
                    nameField.forceActiveFocus();
                    nameField.text = "Discard this";
                    keys.keyClick(Qt.Key_Escape); keys.wait(10);
                    if (mock.deviceName(output) !== "Desk speakers") throw Error("Escape saved audio name unexpectedly");
                    nameField.text = ""; nameField.editingFinished();
                    mock.cards = [{name: "card", description: "Test hardware", activeProfile: "stereo",
                        profiles: [{name: "off", description: "Off"}, {name: "stereo", description: "Stereo"}]}];
                    keys.wait(10);
                    const profile = root.findItem(list, "audioHardwareProfile");
                    if (!profile || profile.currentIndex !== 1) throw Error("Active audio profile missing");
                    const audioCard = root.findItem(launcher.contentItem, "launcherCard");
                    audioCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-audio-settings-" + root.step + ".png")));
                    keys.wait(30);
                    profile.activated(0);
                    if (mock.requestedActions.slice(-1)[0] !== "audio-profile:off") throw Error("Disable not forwarded");
                    mock.cards = [Object.assign({}, mock.cards[0], {activeProfile: "off"})];
                    keys.wait(10);
                    if (profile.currentIndex !== 0 || !profile.enabled) throw Error("Disabled hardware cannot be enabled");
                    mock.disabledCards = mock.cards;
                    mock.outputs = [];
                    keys.wait(10);
                    if (root.findItem(list, "audioDeviceSettings")) throw Error("Disabled devices should start hidden");
                    root.findItem(list, "audioDisabledDevices").trigger(); keys.wait(10);
                    const disabledSettings = root.findItem(list, "audioDeviceSettings");
                    if (!disabledSettings || disabledSettings.parent.expanded) throw Error("Disabled device settings should start collapsed");
                    disabledSettings.trigger();
                    if (!disabledSettings.parent.expanded) throw Error("Disabled device settings cannot expand");
                    mock.disabledCards = [];
                    mock.outputs = [output];
                    mock.cards = [];
                    mock.outputs = Array(10).fill(output);
                    keys.wait(20);
                    if (list.contentHeight <= list.height) throw Error("Audio list does not scroll");
                    list.contentY = 80;
                    buttons[0].forceActiveFocus();
                    keys.keyClick(Qt.Key_Down);
                    keys.wait(20);
                    if (page.currentTab !== 1 || list.contentY !== 0) throw Error("Input section navigation failed");
                    const selection = root.findItem(list, "audioDeviceSelection");
                    if (!selection || selection.label !== "Selected" || selection.enabled)
                        throw Error("Default microphone is not marked selected");
                    keys.keyClick(Qt.Key_Down);
                    keys.wait(20);
                    if (page.currentTab !== 2) throw Error("Applications section navigation failed");
                    const genericPlayback = {isSink: true, properties: {"media.name": "AudioStream"}};
                    const genericRecording = {isSink: false, properties: {"media.name": "RecordStream"}};
                    if (disconnectedAudio.streamName(genericPlayback, 0) !== "Audio playback"
                        || disconnectedAudio.streamName(genericRecording, 0) !== "Audio recording"
                        || disconnectedAudio.streamName(genericPlayback, 1, [genericPlayback, genericPlayback]) !== "Audio playback 2"
                        || disconnectedAudio.streamName({isSink: true, properties: {"media.name": "My song"}}, 0) !== "My song") throw Error("Friendly audio stream labels failed");
                    mock.streams = [{name: "Test app", description: "Test application", isStream: true, isSink: true, ready: true, audio: nodeAudio, properties: {"object.serial": "100", "media.class": "Stream/Output/Audio", "media.name": "AudioStream"}}];
                    keys.wait(10);
                    if (root.findItem(list, "audioApplicationSettings") || root.findItem(list, "audioApplicationRoute-output"))
                        throw Error("Removed audio routing controls remain");
                    const appMute = root.findItem(list, "audioMute");
                    appMute.trigger();
                    if (!nodeAudio.muted) throw Error("Application mute stopped working");
                    appMute.trigger();
                    streamAudioA.muted = false; streamAudioB.muted = false;
                    const appStreams = [0, 1].map(i => ({name: "firefox-" + i, description: "Firefox", isStream: true,
                        isSink: true, ready: true, audio: i ? streamAudioB : streamAudioA,
                        properties: {"object.serial": String(300 + i), "application.id": "firefox", "application.name": "Firefox", "media.name": i ? "Music" : "Video"}}));
                    mock.streams = appStreams; keys.wait(10);
                    const chromiumInput = {isSink: false, properties: {"application.process.binary": "chromium", "application.name": "Chromium input"}};
                    const chromiumOutput = {isSink: true, properties: {"application.process.binary": "chromium", "application.name": "Chromium"}};
                    if (disconnectedAudio.groupApplications([chromiumInput, chromiumOutput])[0].name !== "Chromium"
                        || disconnectedAudio.groupApplications([chromiumOutput, chromiumInput])[0].name !== "Chromium") throw Error("Application name depends on stream order");
                    const groupCard = root.findItem(list, "audioApplicationCard");
                    if (page.applicationGroups.length !== 1 || groupCard.group.streams.length !== 2) throw Error("Firefox streams were not grouped");
                    root.findItem(groupCard, "audioMute").trigger();
                    if (!appStreams[0].audio.muted || appStreams[1].audio.muted) throw Error("Grouped stream mute changed another stream");
                    audioCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-audio-grouped-" + root.step + ".png")));
                    keys.wait(30);
                    mock.streams = [appStreams[1]]; keys.wait(10);
                    if (page.applicationGroups.length !== 1 || page.applicationGroups[0].streams.length !== 1) throw Error("Ended stream did not leave group");
                    if (disconnectedAudio.groupApplications([{id: 1, name: "Unknown"}, {id: 2, name: "Unknown"}]).length !== 2) throw Error("Unidentified applications must not be merged");
                    mock.streams = [];

                    mock.ready = false;
                    keys.wait(20);
                    if (list.contentHeight !== 0) throw Error("Disconnected audio shows controls");
                    mock.ready = true;
                    mock.outputs = [output];
                    navigation.availableWidth = theme.settingsSidebarBreakpoint - 1;
                    keys.wait(20);
                    if (page.wideNavigation || buttons[1].x <= buttons[0].x || buttons[1].y !== 0) throw Error("Narrow audio navigation is not horizontal");
                    buttons[0].forceActiveFocus();
                    keys.keyClick(Qt.Key_Right); keys.wait(10);
                    if (page.currentTab !== 1 || !buttons[1].checked) throw Error("Narrow audio keyboard navigation failed");
                    navigation.availableWidth = Qt.binding(() => page.width);
                    page.currentTab = 0;
                    keys.wait(20);
                }
                if (state.activePopover === "Power") {
                    const powerDetail = root.findItem(launcher.contentItem, "launcherDetailView");
                    if (pageCard.width !== Math.min(theme.powerPanelWidth, launcher.width - 32) || pageCard.height !== Math.min(launcher.height - 32, powerDetail.preferredHeight + 2 * theme.major)) throw Error("Power panel is not fitted to its content");
                    const previousCount = mock.requestedActions.length;
                    for (const action of ["logout", "restart", "shutdown"]) {
                        const button = root.findItem(launcher.contentItem, "power-" + action);
                        button.activated();
                        keys.wait(20);
                        const cancel = root.findItem(launcher.contentItem, "power-cancel");
                        if (!cancel.visible || !cancel.activeFocus) throw Error("Power confirmation must focus Cancel");
                        if (mock.requestedActions.length !== previousCount) throw Error("Power action ran without confirmation");
                        keys.keyClick(Qt.Key_Escape);
                        keys.wait(20);
                        if (state.activePopover !== "Power" || !button.visible) throw Error("Escape did not cancel confirmation");
                    }
                    root.findItem(launcher.contentItem, "power-restart").activated();
                    keys.wait(20);
                    root.findItem(launcher.contentItem, "power-confirm").activated();
                    if (mock.requestedActions.slice(-1)[0] !== "restart") throw Error("Confirmed action was not forwarded");
                    root.findItem(launcher.contentItem, "power-cancel").activated();
                }
                if (state.activePopover === "Network") {
                    const network = root.findItem(launcher.contentItem, "networkPage");
                    if (root.findItem(launcher.contentItem, "networkNavigation")) throw Error("Base network view must not have a sidebar");
                    const oldStatus = mock.status;
                    const wiredProfile = {uuid: "wired-uuid", name: "Wired connection 1", type: "802-3-ethernet", device: "eno1", autoconnect: true, metered: "unknown", personal: false, options: {}};
                    mock.status = Object.assign({}, oldStatus, {profiles: [wiredProfile], devices: [{name: "eno1", type: "ethernet", state: "connected", connection: "Wired connection 1", uuid: "wired-uuid"}], wifi: null, wifiEnabled: false, networks: []});
                    keys.wait(20);
                    keys.wait(160);
                    const wiredCard = root.findItem(launcher.contentItem, "networkWired-eno1");
                    if (!wiredCard || wiredCard.actionLabel !== "Disconnect" || !wiredCard.settingsLabel || network.savedProfiles.length || root.findItem(launcher.contentItem, "networkSaved-wired-uuid")) throw Error("Connected wired profile duplicated or missing settings");
                    pageCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-network-wired-" + (theme.uiScale > 1 ? "scaled" : "desktop") + ".png")));
                    keys.wait(80);
                    wiredCard.settingsActivated(); keys.wait(20);
                    const wiredEditor = root.findItem(launcher.contentItem, "networkEditor");
                    const wiredNav = root.findItem(launcher.contentItem, "networkNavigation");
                    if (wiredNav.labels.length !== 4 || wiredNav.labels.includes("Security")) throw Error("Wired navigation includes unavailable security page");
                    wiredNav.select(1); keys.wait(10);
                    if (wiredEditor.currentTab !== 2) throw Error("Wired IPv4 navigation");
                    network.cancelPending(); keys.wait(20);
                    if (network.selected) throw Error("Unchanged wired editor should close directly");
                    const profile = {uuid: "test-uuid", name: "Home Wi-Fi", type: "802-11-wireless", autoconnect: true, metered: "unknown", personal: true,
                        options: {"ipv4.method": "auto", "ipv4.dns": "", "ipv6.method": "auto"}};
                    mock.status = Object.assign({}, oldStatus, {profiles: [profile], wifiEnabled: true, wifi: {name: "wlan0", state: "disconnected"}, networks: [{ssid: "Nearby Wi-Fi", signal: 90, security: "WPA2", uuid: "", active: false}]});
                    keys.wait(20);
                    pageCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-network-base-" + (theme.uiScale > 1 ? "scaled" : "desktop") + ".png")));
                    keys.wait(80);
                    network.edit(profile); keys.wait(30);
                    const editor = root.findItem(launcher.contentItem, "networkEditor");
                    const nav = root.findItem(launcher.contentItem, "networkNavigation");
                    if (!nav || !nav.visible) throw Error("Editor sidebar missing");
                    if (pageCard.width !== Math.min(theme.networkPanelWidth, launcher.width - 32)) throw Error("Network editor panel width");
                    root.findItem(launcher.contentItem, "networkName").text = "Home renamed";
                    root.findItem(launcher.contentItem, "networkAutoconnect").checked = false;
                    root.findItem(launcher.contentItem, "networkMetered").currentIndex = 1;
                    nav.select(2); keys.wait(20);
                    const dns = root.findItem(launcher.contentItem, "networkOption-ipv4.dns");
                    dns.text = "1.1.1.1, 9.9.9.9"; dns.textEdited();
                    nav.select(3); keys.wait(10); nav.select(2); keys.wait(20);
                    if (root.findItem(launcher.contentItem, "networkOption-ipv4.dns").text !== "1.1.1.1, 9.9.9.9") throw Error("Sidebar lost DNS draft");
                    root.findItem(launcher.contentItem, "networkSave").activated();
                    if (mock.networkRequest.action !== "save" || mock.networkRequest.data.options["ipv4.dns"] !== "1.1.1.1, 9.9.9.9" || mock.networkRequest.data.name !== "Home renamed") throw Error("Network edit payload");
                    mock.actionFinished("save", false);
                    if (!network.selected) throw Error("Network error discarded draft");
                    pageCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-network-ipv4-" + (theme.uiScale > 1 ? "scaled" : "desktop") + ".png")));
                    keys.wait(80);
                    nav.select(0); keys.wait(20);
                    root.findItem(launcher.contentItem, "networkForget").activated(); keys.wait(20);
                    if (!root.findItem(launcher.contentItem, "networkForgetCancel").activeFocus) throw Error("Forget must focus Cancel");
                    network.cancelPending();
                    if (editor.confirmingForget || mock.networkRequest.action !== "save") throw Error("Forget cancel mutated connection");
                    const originalBreakpoint = nav.breakpoint;
                    nav.breakpoint = editor.width + 1; keys.wait(10);
                    nav.itemAt(0).forceActiveFocus(); keys.keyClick(Qt.Key_Right);
                    if (editor.currentTab !== 1) throw Error("Network editor narrow keyboard navigation");
                    nav.breakpoint = originalBreakpoint;
                    network.cancelPending(); keys.wait(10);
                    if (!editor.confirmingDiscard || !root.findItem(launcher.contentItem, "networkKeepEditing").activeFocus) throw Error("Unsaved exit needs confirmation");
                    root.findItem(launcher.contentItem, "networkDiscardConfirm").activated(); keys.wait(20);
                    if (network.selected || root.findItem(launcher.contentItem, "networkNavigation")) throw Error("Editor did not return to flat overview");
                    network.join(mock.status.networks[0]); keys.wait(10);
                    const password = root.findItem(launcher.contentItem, "networkPassword");
                    password.text = "test-password";
                    root.findItem(launcher.contentItem, "networkJoin").activated();
                    if (mock.networkRequest.action !== "join" || mock.networkRequest.data.password !== "test-password" || password.text !== "") throw Error("Network password submission");
                    mock.actionFinished("join", true);
                    if (network.joining) throw Error("Join did not return to list");
                    mock.status = oldStatus;
                }
                if (state.activePopover === "Bluetooth") {
                    const bluetooth = root.findItem(launcher.contentItem, "bluetoothPage");
                    keys.verify(!!bluetooth, "Bluetooth page loads");
                    const oldStatus = mock.status;
                    mock.status = Object.assign({}, oldStatus, {available: true, powered: true, devices: [
                        {address: "AA:BB:CC:DD:EE:01", name: "Everyday headphones", paired: true, connected: true, trusted: true, blocked: false, battery: "80%"},
                        {address: "AA:BB:CC:DD:EE:02", name: "Wireless keyboard", paired: false, connected: false, trusted: false, blocked: false, battery: ""}
                    ]});
                    keys.wait(20);
                    keys.compare(bluetooth.knownDevices.length, 1);
                    keys.compare(bluetooth.nearbyDevices.length, 1);
                    const adapterCard = root.findItem(bluetooth, "bluetoothAdapterCard");
                    const adapterHeight = adapterCard.height;
                    adapterCard.settingsActivated(); keys.wait(10);
                    keys.verify(adapterCard.expanded && adapterCard.height > adapterHeight, "Adapter settings expand their card");
                    adapterCard.settingsActivated();
                    const deviceCard = root.findItem(bluetooth, "bluetoothDeviceCard");
                    const deviceHeight = deviceCard.height;
                    deviceCard.settingsActivated(); keys.wait(10);
                    keys.verify(deviceCard.expanded && deviceCard.height > deviceHeight, "Device settings expand their card");
                    keys.wait(10);
                    const autoConnect = root.findItem(bluetooth, "bluetoothAutoConnect");
                    keys.verify(autoConnect.checked, "Trusted device has automatic connections enabled");
                    autoConnect.clicked();
                    keys.verify(mock.requestedActions.includes("bluetooth-trust:AA:BB:CC:DD:EE:01:false"));
                    const scan = root.findItem(bluetooth, "bluetoothScan");
                    scan.trigger(); keys.verify(mock.scanning);
                    scan.trigger(); keys.verify(!mock.scanning);
                    bluetooth.forgetAddress = "AA:BB:CC:DD:EE:01";
                    keys.verify(bluetooth.cancelPending());
                    keys.compare(bluetooth.forgetAddress, "");
                    keys.verify(!mock.requestedActions.includes("bluetooth-forget:AA:BB:CC:DD:EE:01"));
                    mock.pairing = true;
                    mock.pairingPrompt = {kind: "confirm", value: "012345"};
                    keys.wait(10);
                    root.findItem(bluetooth, "bluetoothConfirmPair").trigger();
                    keys.verify(mock.requestedActions.includes("bluetooth-pair:true:"));
                    mock.pairing = true;
                    mock.pairingPrompt = {kind: "passkey", value: ""};
                    keys.wait(10);
                    const code = root.findItem(bluetooth, "bluetoothPairingCode");
                    const confirm = root.findItem(bluetooth, "bluetoothConfirmPair");
                    code.text = "abc"; keys.verify(!confirm.enabled);
                    code.text = "012345"; keys.verify(confirm.enabled);
                    confirm.trigger();
                    keys.verify(mock.requestedActions.includes("bluetooth-pair:true:012345"));
                    root.findItem(launcher.contentItem, "launcherCard").grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-bluetooth-" + root.step + ".png")));
                    keys.wait(60);
                    mock.status = oldStatus;
                }
                if (root.step === pages.length * 2) { theme.reducedMotion = true; state.activePopover = "Settings"; }
                root.checkDetailIcons(launcher.contentItem);
                shot.restart();
                if (++root.step === pages.length * 2 + 2) { prefs.favorites = ["c", "b"]; prefs.save(); keys.wait(180); console.log("UI_PASS"); Qt.quit(); }
            } catch (e) { console.error("UI_FAIL", e, e.stack); Qt.quit(); }
            finally { root.checking = false; }
        }
    }
}
