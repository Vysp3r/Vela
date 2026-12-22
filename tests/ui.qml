//@ pragma UseQApplication
import QtQuick
import QtQuick.Controls
import Quickshell
import QtTest
import "launcher"
import "osd"
import "services"
import "."
import "services/PrivacyPolicy.js" as Privacy
import "services/Schedule.js" as Schedule
import "services/TrayOrder.js" as TrayOrder

ShellRoot {
    id: root
    Theme { id: theme; lightTheme: prefs.effectiveLightTheme; oledBlack: prefs.oledBlack; reducedMotion: prefs.reducedMotion; textScale: prefs.textScale; highContrast: prefs.highContrast; largeTargets: prefs.largeTargets }
    State { id: state; launcherOpen: true }
    Preferences { id: prefs; desktopAppearance: desktopStyle }
    QtObject {
        id: desktopStyle
        property bool loaded: true
        property bool busy: false
        property bool applying: false
        property string family: prefs.fontFamily || "Adwaita Sans"
        property real pointSize: prefs.fontPointSize
        property string iconTheme: prefs.iconTheme || "Adwaita"
        property var fonts: ["Adwaita Sans", "Sans Serif"]
        property var iconThemes: [{id:"Adwaita",name:"Adwaita"}, {id:"Papirus",name:"Papirus"}]
        property string error: ""
        property string notice: ""
        property int refreshes: 0
        function refresh() { refreshes++; }
        function apply(family, size, icons) { prefs.fontFamily = family; prefs.fontPointSize = size; prefs.iconTheme = icons; prefs.save(); }
    }
    CaptureService { id: captureTools }





    PowerService { id: powerTools }

    SessionSettingsService { id: sessionTools }
    WallpaperService { id: wallpaperTools }
    AudioService { id: disconnectedAudio }
    QtObject { id: nightPreferences; property bool ready: true; property var nightLight: ({mode:"Off",start:1200,end:420,temperature:4000}) }


    NightLightService { id: testNight; preferences: nightPreferences; backendEnabled: false }
    QtObject {
        id: brightnessBackend
        property bool ready: true
        property int serial: 0
        property var request: ({})
        signal response(double id, bool ok, string error, var data)
        signal state(string name, var data)
        signal unavailable(string name)
        function beginOperation() {}
        function endOperation() {}
        function acquire(name) {}
        function release(name) {}
        function send(method, params) { serial++; request = params; finish.restart(); return serial; }
        property Timer finish: Timer { interval: 50; onTriggered: brightnessBackend.response(brightnessBackend.serial, true, "", {name: brightnessBackend.request.name, percent: brightnessBackend.request.percent, current: brightnessBackend.request.percent, maximum: 100}) }
    }
    BrightnessService {
        id: testBrightness
        backend: brightnessBackend
        property int confirmations: 0
        onChanged: confirmations++
    }
    QtObject {
        id: vpnEvents
        property var vpn: ({profiles: [], devices: [], visible: false})
        property string error: ""
        function refresh() {}
    }
    VpnService { id: testVpn; events: vpnEvents }
    NetworkService {
        id: testNetwork
        events: QtObject {
            readonly property var network: mock.status
            readonly property string error: ""
        }
    }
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
        id: alternateOutput
        property string name: "Other output"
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
        property int trayActivations: 0
        property int nativeMenus: 0
        property point menuPosition
        function openNativeMenu(item,x,y) {
            if (!item.id || !Number.isFinite(x) || !Number.isFinite(y)) throw Error("Invalid native menu request");
            if (state.launcherOpen || launcher.visible) throw Error("Launcher still covers native tray menu");
            menuPosition = Qt.point(x, y);
            nativeMenus++;
        }
        function move(from,to) {const next=items.slice();const item=next.splice(from,1)[0];next.splice(to,0,item);items=next;}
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
        function perform(action, data, target) { networkRequest = {action: action, data: data, target: target}; }
        function setWifi(enabled) { perform("radio", {enabled: enabled}); }
        function disconnectWifi(target) { perform("disconnect", {device: status.wifi.name}, target); }
        property string summary: "Disconnected"
        readonly property bool wifiBlocked: testNetwork.wifiBlocked
        readonly property string connectivityLabel: testNetwork.connectivityLabel
        readonly property string actionStatusText: testNetwork.actionStatusText
        property var status: ({devices: [], networks: [], profiles: [], wifi: null, wifiEnabled: false,
            available: false, powered: false, mode: "Desktop", tvConnected: false,
            desktopCaption: "Desktop monitors", desktopScaleLabel: "1.5", tvScale: 1.5,
            outputs: [0, 1, 2, 3].map(i => ({name: "DP-" + (i + 1), model: "Studio 27", description: "Studio 27 0xDEADBEEF", enabled: i !== 2, mode: "1920x1080@60.00", modes: ["1920x1080@120.00", "1920x1080@59.94", "1920x1080@60.00", "2560x1440@60.00"], x: (i % 2) * 1920 - 1920, y: Math.floor(i / 2) * 1080, scale: 1, transform: i === 3 ? 1 : 0, vrr: 2, cm: "srgb", bitdepth: 8, capabilities: {vrr: true, hdr: true, wideColor: true}, recommendations: {colorMode: "auto", vrr: 2, resolution: "1920x1080"}, supportedVrrModes: [-1, 0, 1, 2, 3], supportedColorModes: ["srgb", "auto", "hdr", "hdredid", "wide", "edid"]}))})
        property string query:""
        property string appFilter:""
        property var knownApps: ["Test app"]
        function setDnd(minutes) { dnd = minutes !== 0; dndUntil = minutes === 0 ? 0 : minutes < 0 ? -1 : Date.now() + minutes * 60000; }
        property bool dnd: false
        property double dndUntil: 0
        property var outputs: [output]
        property var inputs: [input]
        property var microphoneTestNode: null
        property real microphoneLevel: 0.4
        function startMicrophoneTest(node) { microphoneTestNode = node; }
        function stopMicrophoneTest() { microphoneTestNode = null; }
        property var outputTestNode: null
        readonly property bool outputTesting: !!outputTestNode
        function startOutputTest(node) { outputTestNode = node; }
        function stopOutputTest() { outputTestNode = null; }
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
        function setName(name) { requestedActions = requestedActions.concat(["bluetooth-name:" + name]); }
        function setTrusted(address, enabled) { requestedActions = requestedActions.concat(["bluetooth-trust:" + address + ":" + enabled]); }
        function setBlocked(address, enabled) { requestedActions = requestedActions.concat(["bluetooth-block:" + address + ":" + enabled]); }
        function pairDevice(address) { pairing = true; }
        function respondPairing(accept, value) { requestedActions = requestedActions.concat(["bluetooth-pair:" + accept + ":" + value]); cancelPairing(); }
        function forget(address) { requestedActions = requestedActions.concat(["bluetooth-forget:" + address]); }
        property int refreshes: 0
        property bool refreshing: false
        property string discoveryError: ""
        function refresh() { refreshes++; }
        property bool identifying: false
        property var identifyOutputs: []
        function identify(outputs) { identifyOutputs = outputs; identifying = true; }
        function applySettings(outputs) { requestedActions = requestedActions.concat(["display-apply"]); }
        function select(node) { if (node.isSink) sink = node; else source = node; }
        property var requestedActions: []
        function openUrl(url) { requestedActions = requestedActions.concat(["url:" + url]); }
        function run(name) { requestedActions = requestedActions.concat([name]); return false; }
        function actionsFor(id) { return []; }
    }
    QtObject {
        id: featureMock
        property QtObject setup: QtObject {
            property var rows: [{key:"night",name:"Night Light",explanation:"Warmer colors",status:"Missing software",decision:"skipped",detail:"Hardware and software unavailable"}, {key:"brightness",name:"Brightness",explanation:"Hardware controls",status:"No hardware detected",decision:"pending",detail:"Enable DDC/CI in the monitor menu."}]
            property var preview: null
            property var recovery: []
            property bool busy: false
            property string error: ""
            property string message: ""
            signal finishedAction(string action)
            signal openRequested(string key)
            function open(key) { openRequested(key || ""); }
            property var lastRequest: ({})
            function refresh() { preview = null; }
            function run(request) {
                lastRequest = request;
                error = "";
                if (["apply", "skip"].includes(request.action)) {
                    const key = request.key || preview.key;
                    rows = rows.map(r => r.key === key ? Object.assign({}, r, {decision: request.action === "skip" ? "skipped" : "applied"}) : r);
                    preview = null;
                }
                if (request.action === "preview") preview = {key:request.key,token:"fixture",seal:"fixture",actionable:true,consequence:"A selected file would change. Review before applying.",diff:"--- /temporary/config/current\n+++ /temporary/config/proposed\n+ Vela-owned include\n" + "Long configuration explanation. ".repeat(40),commands:[]};
                finishedAction(request.action);
            }
        }
        property var rows:[{key:"night",name:"Night Light",status:"Missing software",requirements:"Hyprsunset",detail:"Install and configure manually."}]
        property var lock:({delay:300,awaitLock:true})
        property string selected:""
        property bool busy:false
        property string error:""
        property bool applied:false
        property bool requested:false
        property var apps:[]
        property var current:({categories:[],decisions:[]})
        property var outputs:[{name:"DP-1",label:"A long external monitor name",available:false,detail:"Hardware brightness unavailable"}]
        function entry(key){return {status:"Not checked",detail:"Open Integrations."};}
        function refresh(){}
        function run(value){}
        function setValue(output,percent){}
    }

    QtObject {
        id: statusPowerMock
        property var devices: []
        readonly property var batteryDevices: devices.filter(device => !device.ups)
        readonly property var upsDevices: devices.filter(device => device.ups)
        property bool onBattery: false
        property bool busy: false
        property string actionFeedbackKey: ""
        property string actionErrorText: ""
        property string actionBusyText: ""
        property var capabilities: ({profiles: ["balanced", "performance"], activeProfile: "balanced",
            profileDetail: "", batteries: [], chargeDetail: ""})
        property int refreshes: 0
        function refresh() { refreshes++; }
        function percent(device) { return device.percentage; }
        function deviceStatus(device) { return "Discharging"; }
        function summary(device) { return device.percentage + "% · Discharging"; }
    }
    LauncherWindow {
        id: launcher
        captureService: captureTools; wallpaperService: wallpaperTools
        powerService: powerTools; sessionSettingsService: sessionTools
        TestCase {
            id: keys; name: "LauncherInput"; when: false
            Component {
                id: autoService
                SessionSettingsService {
                    property var sent: []
                    // Replace only process dispatch; queueing and completion use the
                    // production service, without writing to the real session.
                    function run(value) {
                        if (busy) return;
                        request = value; busy = true; actionErrorText = "";
                        sent = sent.concat([value]);
                    }
                }
            }
            Component { id: autoPage; ScreenLockPage { x: -5000; width: 600; theme: launcher.theme } }
            function newService() {
                return createTemporaryObject(autoService, root, {
                    state: {revision: "initial", exists: true, policy: {lockSeconds: 300, suspendSeconds: 0}}
                });
            }
            function reply(target, policy, revision) {
                target.completeRequest(0, JSON.stringify({policy: policy, revision: revision, exists: true}));
            }
            function test_screen_lock_automatically_applies_saved_policy_without_an_edit() {
                const target = newService();
                compare(target.sent.length, 1, "Reconcile at service startup before opening settings");
                compare(target.request.action, "reconcile");
                target.completeRequest(0, JSON.stringify({policy:{lockSeconds:0,suspendSeconds:0},
                    revision:"saved-never",exists:true,activation:{state:"active"},integration:"Timings are active"}));
                const editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                verify(!findChild(editor, "screenLockConnect"));
                compare(target.policy.lockSeconds, 0);
                wait(300); compare(target.sent.length, 1, "Rendering the section does not reconcile again");
                editor.destroy(); target.destroy();
            }
            function test_screen_lock_activation_failure_allows_retry_without_a_save() {
                const target = newService();
                target.completeRequest(0, JSON.stringify({policy:{lockSeconds:0,suspendSeconds:0},
                    revision:"saved-never",exists:true,activation:{state:"not-applied"},integration:"The idle service did not restart"}));
                compare(target.actionErrorText, "The idle service did not restart");
                const editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                verify(!findChild(editor, "screenLockIntegration").visible, "Do not duplicate the activation error");
                verify(findChild(editor, "screenLockError").visible);
                verify(findChild(editor, "screenLockRetry").visible);
                wait(300); compare(target.sent.length, 1);
                target.retryPolicy();
                compare(target.request.action, "reconcile");
                target.completeRequest(0, JSON.stringify({policy:{lockSeconds:0,suspendSeconds:0},
                    revision:"connected",exists:true,activation:{state:"active"},integration:"Timings are active"}));
                compare(target.actionErrorText, "");
                compare(target.policy.lockSeconds, 0);
                verify(findChild(editor, "screenLockIntegration").visible);
                verify(!findChild(editor, "screenLockError").visible);
                editor.destroy(); target.destroy();
            }
            function test_screen_lock_custom_startup_shows_status_without_retry() {
                const target = newService();
                const notice = "Hypridle uses a custom startup configuration. Review it before applying timings from Vela.";
                target.completeRequest(0, JSON.stringify({policy:{lockSeconds:300,suspendSeconds:0},
                    revision:"custom-startup",exists:true,activation:{state:"manual-review"},integration:notice}));
                const editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                compare(findChild(editor, "screenLockIntegration").text, notice);
                verify(findChild(editor, "screenLockIntegration").visible);
                verify(!findChild(editor, "screenLockError").visible);
                verify(!findChild(editor, "screenLockRetry").visible);
                editor.destroy(); target.destroy();
            }
            function test_screen_lock_autosave_survives_navigation_and_queues_changes() {
                const target = newService();
                const editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                compare(target.sent.length, 1);
                compare(target.request.action, "reconcile");
                reply(target, {lockSeconds: 300, suspendSeconds: 0}, "initial");
                for (const removed of ["existingLockDisclosure", "sessionSavePolicy", "sessionDiscardPolicy", "sessionPolicyDetails"])
                    verify(!findChild(editor, removed));
                findChild(editor, "sessionLockDelay").activated(editor.lockOptions.indexOf(600));
                findChild(editor, "sessionSleepDelay").activated(editor.sleepOptions.indexOf(1800));
                tryCompare(target, "busy", true);
                compare(target.sent.length, 2);
                compare(target.request.policy.lockSeconds, 600);
                compare(target.request.policy.suspendSeconds, 1800);
                target.setPolicy({lockSeconds: 900, suspendSeconds: 1800});
                editor.destroy();
                reply(target, {lockSeconds: 600, suspendSeconds: 1800}, "saved-first");
                compare(target.policy.lockSeconds, 900);
                tryCompare(target, "busy", true);
                compare(target.request.revision, "saved-first");
                compare(target.request.policy.lockSeconds, 900);
                reply(target, {lockSeconds: 900, suspendSeconds: 1800}, "saved-last");
                compare(target.pendingPolicy, null);
                const reopened = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                compare(reopened.policy.lockSeconds, 900);
                verify(!reopened.lockOptions.includes(0));
                verify(!reopened.sleepOptions.includes(600));
                reopened.destroy(); target.destroy();
            }
            function test_screen_lock_no_initial_or_unchanged_save() {
                const target = newService();
                const editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                reply(target, {lockSeconds: 300, suspendSeconds: 0}, "initial");
                wait(300);
                compare(target.sent.length, 1);
                target.setPolicy({lockSeconds: 600, suspendSeconds: 0});
                target.setPolicy({lockSeconds: 300, suspendSeconds: 0});
                wait(300);
                compare(target.sent.length, 1);
                compare(target.pendingPolicy, null);
                target.setPolicy({lockSeconds: 0, suspendSeconds: 0});
                verify(!findChild(editor, "sessionSleepDelay").enabled);
                compare(editor.sleepOptions.join(), "0");
                editor.destroy(); target.destroy();
            }
            function test_screen_lock_failed_save_requires_retry() {
                const target = newService();
                let editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                reply(target, {lockSeconds: 300, suspendSeconds: 0}, "initial");
                target.setPolicy({lockSeconds: 600, suspendSeconds: 0});
                tryCompare(target, "busy", true);
                target.completeRequest(1, JSON.stringify({error: "External edits detected"}));
                compare(target.policy.lockSeconds, 600);
                compare(target.state.policy.lockSeconds, 300);
                verify(findChild(editor, "screenLockError").visible);
                verify(findChild(editor, "screenLockRetry").visible);
                const count = target.sent.length;
                wait(350);
                compare(target.sent.length, count);
                editor.destroy();
                editor = createTemporaryObject(autoPage, launcher.contentItem, {service: target});
                compare(target.sent.length, count);
                verify(findChild(editor, "screenLockError").visible);
                findChild(editor, "screenLockRetry").trigger();
                compare(target.sent.length, count + 1);
                compare(target.request.revision, "initial");
                reply(target, {lockSeconds: 600, suspendSeconds: 0}, "saved");
                compare(target.pendingPolicy, null);
                verify(!findChild(editor, "screenLockError").visible);
                editor.destroy(); target.destroy();
            }
        }
        integrationService: featureMock; brightnessService: featureMock; nightLightService: featureMock
        theme: theme; appState: state; preferences: prefs; audioService: mock
        trayService: mock; mediaService: testMedia; notificationCenter: mock
        networkService: mock; bluetoothService: mock; displayService: mock
        vpnService: testVpn; systemActions: mock
    }
    Timer {
        id: shot; interval: 180
        onTriggered: {
            const card = root.findItem(launcher.contentItem, "launcherCard");
            if (!(card.width > 0 && card.height > 0)) throw Error("Invalid card dimensions");
            card.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-" + root.step + ".png")));
        }
    }
    function policyTests() {
        if(Privacy.previews({previews:false,apps:{}},"app") || Privacy.previews({previews:true,apps:{app:{previews:false}}},"app")) throw Error("Preview policy failed");
        if(Privacy.visible(false,true,false) || Privacy.visible(false,false,true) || !Privacy.visible(true,true,true))throw Error("Critical/DND semantics failed");
        if(!Schedule.active(1200,1200,420) || Schedule.active(420,1200,420) || Schedule.active(200,200,200))throw Error("Night schedule boundaries failed");
        const items=[{id:"a"},{id:"b"},{id:"c"}];const order=TrayOrder.move(["missing","a","b","c"],items,0,2);
        if(order.join(",")!=="missing,b,c,a" || TrayOrder.ordered([items[0],items[2]],order)[0].id!=="c")throw Error("Stable tray ordering failed");
        if(TrayOrder.move(order,items,0,99)!==order)throw Error("Tray accepted system-area destination");
    }
    Component.onCompleted: policyTests()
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
                    prefs.reducedMotion=false;
                    const hardware={name:"mock",token:"mock-token",available:true,percent:10};testBrightness.outputs=[hardware];
                    for(let i=20;i<=70;i+=10)testBrightness.setValue(hardware,i);
                    keys.wait(400);
                    if(testBrightness.confirmations!==1 || testBrightness.outputs[0].percent!==70)throw Error("Brightness writes were not coalesced/confirmed");
                    const minuteNow=new Date().getHours()*60+new Date().getMinutes();
                    nightPreferences.nightLight={mode:"Scheduled",start:minuteNow,end:(minuteNow+60)%1440,temperature:4000};testNight.reconcile();
                    if(!testNight.requested)throw Error("Night Light startup schedule reconciliation failed");
                    nightPreferences.nightLight={mode:"Off",start:1200,end:420,temperature:4000};
                    mock.items=["a","b","c"].map(id=>({id:id,title:id,tooltipTitle:id,icon:"",status:0,hasMenu:false,onlyMenu:false,menu:null,activate:()=>mock.trayActivations++,secondaryActivate:()=>mock.trayActivations++}));keys.wait(30);
                    let tray=root.findItem(launcher.contentItem,"trayItem0");
                    keys.mouseClick(tray,tray.width/2,tray.height/2,Qt.LeftButton);if(mock.trayActivations!==1)throw Error("Tray click broken");
                    keys.mousePress(tray,10,10,Qt.LeftButton);keys.mouseMove(tray,2*(theme.controlHeight+theme.tight)+10,10,30);keys.mouseRelease(tray,2*(theme.controlHeight+theme.tight)+10,10,Qt.LeftButton);keys.wait(20);
                    if(mock.trayActivations!==1 || mock.items[2].id!=="a")throw Error("Tray drag reordered incorrectly or activated");
                    tray=root.findItem(launcher.contentItem,"trayItem0");const fixed=root.findItem(launcher.contentItem,"fixedSystemButtons"),point=fixed.mapToItem(tray,10,10),before=mock.items.map(i=>i.id).join(",");
                    keys.mousePress(tray,10,10,Qt.LeftButton);keys.mouseMove(tray,point.x,point.y,30);keys.mouseRelease(tray,point.x,point.y,Qt.LeftButton);keys.wait(20);
                    if(mock.items.map(i=>i.id).join(",")!==before || mock.trayActivations!==1)throw Error("Tray dropped into fixed system buttons");
                    const clickPosition = tray.mapToGlobal(9, 13);
                    keys.mouseClick(tray,9,13,Qt.RightButton);
                    if(mock.nativeMenus!==1)throw Error("Native tray menu fallback broken");
                    if (Math.hypot(mock.menuPosition.x - clickPosition.x, mock.menuPosition.y - clickPosition.y) > 1)
                        throw Error("Native menu detached from pointer");
                    state.launcherOpen = true;
                    keys.wait(theme.pageDuration + 30);
                    tray = root.findItem(launcher.contentItem, "trayItem0");
                    tray.forceActiveFocus();
                    const keyboardAnchor = tray.mapToGlobal(tray.width / 2, tray.height);
                    keys.keyClick(Qt.Key_Menu);
                    if (mock.nativeMenus !== 2 || mock.menuPosition !== keyboardAnchor)
                        throw Error("Keyboard menu lost its icon anchor");
                    state.launcherOpen = true;
                    keys.wait(theme.pageDuration + 30);
                    mock.items=[];root.findItem(launcher.contentItem,"launcherSearch").forceActiveFocus();

                    const networkButton = root.findItem(launcher.contentItem, "statusNetworkButton");
                    const bluetoothButton = root.findItem(launcher.contentItem, "statusBluetoothButton");
                    const savedConnections = mock.connected;
                    const savedConnectivityStatus = mock.status;
                    mock.connected = [];
                    mock.status = Object.assign({}, mock.status, {available: true, powered: false, devices: [{type:"ethernet", state:"disconnected"}]});
                    keys.wait(1);
                    if (!networkButton.visible || !bluetoothButton.visible || !networkButton.activeFocusOnTab || !bluetoothButton.activeFocusOnTab)
                        throw Error("Offline connectivity controls must stay available");
                    mock.status = Object.assign({}, mock.status, {radioBlocked: true});
                    keys.verify(bluetoothButton.visible && bluetoothButton.detail.includes("Blocked by the system"));
                    mock.connected = [{type: "ethernet", state: "connected", connection: "Test network"}];
                    mock.status = Object.assign({}, mock.status, {powered: true, radioBlocked: false});
                    keys.wait(1);
                    if (!networkButton.visible || !bluetoothButton.visible) throw Error("Active connectivity buttons hidden");
                    networkButton.forceActiveFocus();
                    mock.connected = [];
                    keys.wait(1);
                    if (!networkButton.activeFocus) throw Error("Disconnect moved keyboard focus");
                    mock.status = Object.assign({}, mock.status, {devices: [], available: false});
                    keys.wait(1);
                    if (networkButton.visible || bluetoothButton.visible || networkButton.activeFocus) throw Error("Removed hardware retained a control or focus");
                    mock.connected = savedConnections;
                    mock.status = savedConnectivityStatus;
                    root.findItem(launcher.contentItem, "launcherSearch").forceActiveFocus();
                    keys.wait(1);
                    const statusRow = root.findItem(launcher.contentItem, "launcherStatusRow");
                    const audioStatus = root.findItem(statusRow, "statusAudioButton");
                    const oldOutputs = mock.outputs, oldInputs = mock.inputs, oldSink = mock.sink, oldSource = mock.source;
                    mock.outputs = []; mock.inputs = []; mock.sink = null; mock.source = null;
                    keys.wait(1);
                    if (audioStatus.visible) throw Error("Audio visible without devices");
                    mock.outputs = oldOutputs; mock.inputs = oldInputs; mock.sink = oldSink; mock.source = oldSource;
                    keys.wait(1);
                    if (!audioStatus.visible) throw Error("Audio not restored with devices");
                    const oldMute = nodeAudio.muted;
                    nodeAudio.muted = true; keys.wait(1);
                    if (!audioStatus.visible || audioStatus.iconName !== "audio-volume-muted-symbolic") throw Error("Muted audio status missing");
                    nodeAudio.muted = oldMute;
                    if (root.findItem(statusRow, "statusRecordingActivity")) throw Error("Removed recording indicator remains");
                    statusRow.powerService = statusPowerMock;
                    const batteryIndicator = root.findItem(statusRow, "statusBatteryButton");
                    if (batteryIndicator.visible) throw Error("Battery visible without hardware");
                    statusPowerMock.devices = [{model: "Test UPS", percentage: 99, ups: true}]; keys.wait(1);
                    if (batteryIndicator.visible) throw Error("UPS appeared in launcher status");
                    statusPowerMock.devices = statusPowerMock.devices.concat([{model: "Test Battery", percentage: 72}]); keys.wait(1);
                    const fill = root.findItem(batteryIndicator, "statusBatteryFill");
                    if (!batteryIndicator.visible || batteryIndicator.showLabel || batteryIndicator.label !== "72%" ||
                            Math.abs(fill.width / fill.parent.width - 0.72) > 0.01)
                        throw Error("Battery icon did not reflect its charge");
                    mock.connected = [{type: "ethernet", state: "connected"}];
                    mock.status = Object.assign({}, mock.status, {available: true, powered: true});
                    keys.wait(30);
                    const orderedControls = ["statusNotificationsButton", "statusNetworkButton", "statusBluetoothButton", "statusAudioButton",
                        "statusBatteryButton", "shellSettingsButton", "statusPowerButton"];
                    let previousRight = -1;
                    for (const name of orderedControls) {
                        const item = root.findItem(statusRow, name);
                        if (!item.visible || item.x < previousRight) throw Error("Contextual footer order/overlap: " + name);
                        previousRight = item.x + item.width;
                    }
                    for (const tv of [false, true]) {
                        theme.uiScale = tv ? 1.25 : 1;
                        keys.wait(180);
                        root.findItem(launcher.contentItem, "launcherCard").grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-contextual-footer-" + (tv ? "tv" : "desktop") + ".png")));
                        keys.wait(50);
                    }
                    theme.uiScale = 1; keys.wait(20);
                    mock.connected = savedConnections; mock.status = savedConnectivityStatus;
                    statusPowerMock.devices = []; statusRow.powerService = Qt.binding(() => powerTools);
                    if (root.findItem(launcher.contentItem, "launcherToolClock")) throw Error("Redundant home clock shortcut remains");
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
                    const audioApp = launcher.applications.find(entry => entry.id === "c");
                    if (!audioApp) throw Error("Staged desktop entry missing");
                    launcher.applications = [{id: "a", name: "Audio editor"}, {id: "b", name: "Audio"}, audioApp,
                        {id: "player", name: "Player", categories: ["Audio", "GTK"]},
                        {id: "hidden", name: "Hidden", noDisplay: true, categories: ["Game"]}];
                    state.searchText = "category:audio";
                    if (launcher.currentItems.map(e => e.id).join() !== "audio,audiovideo" ||
                            !launcher.currentItems.every(e => e.kind === "category"))
                        throw Error("An exact category must remain in the picker");
                    state.searchText = "multimedia";
                    if (launcher.currentItems[0]?.id !== "c") throw Error("Application category alias missing");
                    const ranked = launcher.search("audio");
                    if (ranked.filter(e => !e.kind).slice(0, 3).map(e => e.id).join() !== "b,a,c") throw Error("App ranking changed");
                    // The earlier desktop/TV screenshot pass changes geometry in
                    // a test FloatingWindow. Establish this keyboard case's focus
                    // explicitly instead of relying on focus from the footer case.
                    const shortcutSearch = root.findItem(launcher.contentItem, "launcherSearch");
                    shortcutSearch.forceActiveFocus();
                    keys.tryCompare(shortcutSearch, "activeFocus", true, 1000);
                    state.searchText = "category:";
                    if (launcher.currentItems.map(e => e.id).join() !== "audio,audiovideo,other categories")
                        throw Error("Picker did not list the desktop entry categories");
                    state.selectedIndex = 2;
                    keys.keyClick(Qt.Key_Return);
                    if (launcher.currentItems[3]?.id !== "gtk") throw Error("Technical categories did not expand");
                    keys.keyClick(Qt.Key_Return);
                    if (launcher.currentItems.length !== 3) throw Error("Technical categories did not collapse");
                    keys.keyClick(Qt.Key_M);
                    if (launcher.currentItems.length !== 1 || launcher.currentItems[0].id !== "audiovideo" ||
                            launcher.currentItems[0].kind !== "category")
                        throw Error("Typing a category alias did not narrow the picker");
                    keys.keyClick(Qt.Key_Backspace);
                    if (launcher.currentItems.length !== 3) throw Error("Backspace did not restore the category list");
                    keys.keyClick(Qt.Key_Down);
                    keys.keyClick(Qt.Key_Return);
                    if (shortcutSearch.text || !shortcutSearch.activeFocus || shortcutSearch.categories[0]?.id !== "audiovideo" ||
                            state.selectedIndex !== 0 || launcher.currentItems[0]?.id !== "c")
                        throw Error("Keyboard category selection did not filter apps");
                    keys.keyClick(Qt.Key_S);
                    if (state.searchText !== "s" || launcher.currentItems[0]?.id !== "c")
                        throw Error("Cannot refine the chosen category");
                    keys.keyClick(Qt.Key_Escape);
                    if (shortcutSearch.categories.length || state.searchText !== "category:" || launcher.currentItems[0]?.kind !== "category")
                        throw Error("Escape did not return to the category picker");
                    state.searchText = "#multimedia";
                    keys.keyClick(Qt.Key_Space);
                    if (launcher.currentItems[0]?.kind !== "category") throw Error("Typing a space must not select a category");
                    keys.keyClick(Qt.Key_Tab);
                    if (launcher.currentItems.map(e => e.id).join() !== "c" || !shortcutSearch.activeFocus)
                        throw Error("Tab did not select the shorthand category");
                    state.searchText = "category:audio";
                    if (launcher.currentItems.map(e => e.id).join() !== "audio")
                        throw Error("Additional categories must only include compatible, unselected tags");
                    const picker = root.findItem(launcher.contentItem, "launcherSearchResults");
                    picker.forceLayout();
                    const categoryRow = picker.itemAtIndex(0);
                    keys.mouseClick(categoryRow, categoryRow.width / 2, categoryRow.height / 2);
                    if (shortcutSearch.text || !shortcutSearch.activeFocus || shortcutSearch.categories.length !== 2 ||
                            launcher.currentItems.map(e => e.id).join() !== "c" || !state.launcherOpen)
                        throw Error("Clicking a category did not filter apps");
                    const chip = root.findItem(shortcutSearch, "removeCategory-audiovideo");
                    chip.parent.forceLayout();
                    keys.mouseClick(chip, chip.width / 2, chip.height / 2);
                    if (shortcutSearch.categories.length !== 1 || launcher.currentItems.map(e => e.id).join() !== "player,c")
                        throw Error("Removing one category did not preserve the other");
                    keys.keyClick(Qt.Key_Backspace);
                    if (shortcutSearch.categories.length || launcher.searchIndexActive) throw Error("Backspace did not clear the last chip");
                    state.searchText = "Some audio";
                    if (state.selectedIndex !== 0 || !launcher.currentItems[0] || launcher.currentItems[0].id !== "c")
                        throw Error("Shortcut case selected the wrong result");
                    keys.keyClick(Qt.Key_P, Qt.ControlModifier);
                    if (prefs.favorites.includes("c")) throw Error("Ctrl+P failed");
                    keys.keyClick(Qt.Key_P, Qt.ControlModifier);
                    if (prefs.favorites.join() !== "b,c") throw Error("Ctrl+P repin failed");
                    state.searchText = "";
                    keys.keyClick(Qt.Key_Right, Qt.ControlModifier);
                    if (prefs.favorites.join() !== "c,b") throw Error("Ctrl+Right failed");
                    const appsBeforeRefresh = launcher.applications;
                    const refreshEntries = ["Alpha", "Bravo", "Charlie", "Delta"].map(name =>
                        ({id: "refresh-" + name, name: "Refresh fixture " + name}));
                    launcher.applications = appsBeforeRefresh.concat(refreshEntries);
                    state.searchText = "refresh fixture";
                    state.selectedIndex = 3;
                    launcher.applications = appsBeforeRefresh.concat([refreshEntries[1], refreshEntries[3]]);
                    const selectedAfterRefresh = launcher.currentItems[state.selectedIndex];
                    if (!selectedAfterRefresh || selectedAfterRefresh.id !== "refresh-Delta")
                        throw Error("App catalogue refresh changed the selected search result");
                    launcher.applications = appsBeforeRefresh;
                    state.searchText = "audio";
                    if (theme.uiScale === 1) {
                        keys.test_screen_lock_automatically_applies_saved_policy_without_an_edit();
                        keys.test_screen_lock_activation_failure_allows_retry_without_a_save();
                        keys.test_screen_lock_autosave_survives_navigation_and_queues_changes();
                        keys.test_screen_lock_no_initial_or_unchanged_save();
                        keys.test_screen_lock_failed_save_requires_retry();
                    }
                    const cachedIndex = launcher.searchIndex;
                    launcher.search("some"); launcher.search("audio"); launcher.search("nonexistent");
                    if (launcher.searchIndex !== cachedIndex) throw Error("Typing rebuilt normalized application fields");
                    const previousApplications = launcher.applications;
                    launcher.applications = previousApplications.concat([{id: "new-entry", name: "New Entry", noDisplay: false}]);
                    if (!launcher.search("new entry").some(e => e.id === "new-entry")) throw Error("New desktop entry missing from index");
                    launcher.applications = previousApplications;
                    if (launcher.search("new entry").some(e => e.id === "new-entry")) throw Error("Removed desktop entry retained in index");
                    for (const query of ["2+3*4", "10 km to mi", "emoji heart", "symbol degree"])
                        if (launcher.search(query).some(r => r.kind === "calculation")) throw Error("Removed search result remains");
                    if (!launcher.results.some(r => r.destination === "sound")) throw Error("Action search failed");
                    if (!launcher.search("screen lock").some(r => r.destination === "privacy.lock")) throw Error("Settings search missing");
                    if (!launcher.search("wallpaper").some(r => r.destination === "appearance.wallpaper" || r.page === "Wallpaper")) throw Error("Wallpaper discovery missing");
                    const summary = root.findItem(launcher.contentItem, "nowPlayingTitle");
                    if (!summary || summary.text !== testPlayer.trackTitle) throw Error("Now-playing summary missing");
                    testMedia.toggle(); if (!testPlayer.isPlaying) throw Error("Playback shortcut failed");
                    testMedia.toggle(); if (testPlayer.isPlaying) throw Error("Pause shortcut failed");
                    testMedia.players = []; testMedia.next(); testMedia.previous(); testMedia.toggle();
                    testMedia.players = [testPlayer];
                    if (launcher.search("media").some(r => r.page === "Media") || root.findItem(launcher.contentItem, "mediaInfoButton")) throw Error("Removed media interface remains");
                    if (launcher.search("calendar").some(r => r.page === "Clock")) throw Error("Removed calendar remains");
                    if (!launcher.search("shortcuts").some(r => r.destination === "keyboard.help")) throw Error("Shortcuts missing from Settings");
                    for (const query of ["arrangement", "keyboard help"])
                        if (launcher.search(query).some(r => r.destination)) throw Error("Old settings name remains searchable: " + query);
                    if (launcher.search("windows").some(r => r.page === "Windows")) throw Error("Removed Windows page remains");
                    for (const query of ["presentation", "keep awake", "clipboard", "setup", "default apps", "autostart", "system information", "settings backup", "storage"])
                        if (launcher.search(query).some(r => r.kind === "action")) throw Error("Removed shell action remains: " + query);
                    const notificationResults = launcher.search("notifications").filter(r => r.kind === "action");
                    if (notificationResults.length !== 1 || notificationResults[0].destination !== "notifications") throw Error("Duplicate Notifications action remains");
                    if (root.findItem(launcher.contentItem, "clockInfoButton")) throw Error("Clock remains interactive");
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
                    keys.keyClick(Qt.Key_Down);
                    if (root.findItem(launcher.contentItem, "pin-e").selected) throw Error("Pin stays selected with footer focus");
                    keys.keyClick(Qt.Key_Up);
                    if (!root.findItem(launcher.contentItem, "pin-e").activeFocus) throw Error("Footer Up does not return to pin");
                    keys.keyClick(Qt.Key_Up); keys.keyClick(Qt.Key_Up);
                    if (!search.activeFocus) throw Error("Up does not return to search");
                    const pinC = root.findItem(launcher.contentItem, "pin-c");
                    const pinB = root.findItem(launcher.contentItem, "pin-b");
                    keys.mouseMove(pinB, pinB.width / 2, pinB.height / 2);
                    if (!pinB.selected || pinC.selected || !pinB.activeFocus) throw Error("Hover does not replace pin selection");
                    keys.keyClick(Qt.Key_Left);
                    if (!pinC.selected || pinB.selected) throw Error("Keyboard leaves hovered pin selected");
                    keys.mouseMove(pinB, pinB.width / 2 + 2, pinB.height / 2);
                    if (!pinB.selected || pinC.selected) throw Error("Pointer movement does not reclaim pin selection");
                    state.searchText = "a";
                    search.forceActiveFocus();
                    keys.wait(50);
                    const results = root.findItem(launcher.contentItem, "launcherSearchResults");
                    if (results.count < 2) throw Error("Selection fixture needs two search results");
                    const result0 = results.itemAtIndex(0);
                    const result1 = results.itemAtIndex(1);
                    state.selectedIndex = 0;
                    keys.mouseMove(result1, result1.width / 2, result1.height / 2);
                    if (!result1.selected || result0.selected || !search.activeFocus) throw Error("Hover does not replace search selection");
                    keys.keyClick(Qt.Key_Up);
                    if (!result0.selected || result1.selected) throw Error("Keyboard leaves hovered search result selected");
                    card.forceActiveFocus();
                    if (result0.selected || result1.selected) throw Error("Search selection survives leaving search");
                    state.searchText = "";
                    search.forceActiveFocus();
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
                const pages = ["", "Audio", "Network", "Bluetooth", "Display", "Notifications", "Power", "Settings", "Wallpaper", "Battery", ""];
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
                const expectedHeight = state.activePopover === "Settings" ? Math.min(launcher.height - 32, Math.max(pageCard.pinnedHeight, theme.settingsPanelHeight)) : state.activePopover === "Display" ? Math.min(launcher.height - 32, Math.max(pageCard.pinnedHeight, theme.displayPanelHeight)) : state.activePopover === "Audio" ? Math.min(launcher.height - 32, Math.max(pageCard.pinnedHeight, theme.audioPanelHeight)) : homeHeight;
                if (state.activePopover !== "Power" && pageCard.height !== expectedHeight) throw Error("Unexpected page height: " + state.activePopover);
                if (root.findItem(launcher.contentItem, "launcherStatusRow").visible === launcher.detailView)
                    throw Error("Detail footer visibility failed");
                if (state.activePopover) {
                    const chosen = state.activePopover;
                    if (chosen === "Bluetooth") { mock.scanning = true; mock.pairing = true; }
                    state.launcherOpen = false;
                    keys.wait(theme.pageDuration + 30);
                    const loader = root.findItem(launcher.contentItem, "detailPageLoader");
                    if (chosen !== "Settings" && loader.item) throw Error("Closed launcher retained detail page " + chosen);
                    if (chosen === "Bluetooth" && (mock.scanning || mock.pairing)) throw Error("Closing Bluetooth left discovery or pairing running");
                    state.launcherOpen = true;
                    state.activePopover = chosen;
                    keys.wait(10);
                    if (!loader.item) throw Error("Detail page did not reload " + chosen);
                }



                if (state.activePopover === "Settings") {
                    const settings = root.findItem(launcher.contentItem, "detailPageLoader").item;
                    function visit(route) { settings.openDestination(route, ""); keys.wait(80); }
                    function item(name) { return root.findItem(settings, name); }
                    visit("appearance");
                    const navigation = item("settingsNavigation");
                    if (!navigation || navigation.labels.join("|") !== "Connectivity|Sound|Displays|Power & Lock|Appearance|Notifications|Shortcuts|About") throw Error("Top-level settings layout missing");
                    if (item("workspaceFeedback") || item("reducedMotionSwitch") || item("presentationMode")) throw Error("Removed settings controls remain");
                    const combo = item("themeModeCombo");
                    for (let i=0; i<4; i++) {
                        combo.activated(i); keys.wait(10);
                        if (prefs.automaticTheme !== (i === 0) || prefs.oledBlack !== (i === 3)) throw Error("Theme selection failed");
                    }
                    combo.activated(0);
                    item("lightStartTime").text = "08:45"; item("lightStartTime").textEdited();
                    visit("sound"); visit("appearance");
                    if (item("lightStartTime").text !== "08:45") throw Error("Appearance draft lost on navigation");
                    item("themeModeCombo").activated(root.step >= pages.length ? 1 : 2);
                    visit("notifications");
                    if (item("rememberNotifications").checked || item("historyRetention").visible) throw Error("History must default to session only");
                    if (!item("notificationDnd") || !item("notificationPreviews") || item("notificationApp-Test app") || item("notificationAppPreviews")) throw Error("Notifications includes removed app settings");
                    visit("privacy.lock");
                    keys.tryVerify(() => sessionTools.ready && !sessionTools.busy, 6500);
                    if (!item("sessionLockDelay") || !item("sessionSleepDelay")) throw Error("Screen Lock timing controls missing");
                    for (const removed of ["existingLockDisclosure", "sessionSavePolicy", "sessionDiscardPolicy", "sessionPolicyDetails", "sessionPreviewPolicy", "presentationMode"])
                        if (item(removed)) throw Error("Screen Lock includes removed controls: " + removed);
                    item("sessionLockDelay").activated(3);
                    visit("system.about");
                    const aboutApp = item("aboutAppCard");
                    const aboutIcon = root.findItem(aboutApp, "detailCardIcon");
                    if (!aboutApp.appIconSource.endsWith("/vela-logo.svg") || aboutIcon.status !== Image.Ready)
                        throw Error("About logo did not load");
                    keys.tryVerify(() => !sessionTools.busy && !sessionTools.pendingPolicy, 6500);
                    if (sessionTools.state.policy.lockSeconds !== 600) throw Error("Lock delay did not save after navigation");
                    for (const [name, url] of [
                        ["aboutProjectLink", "https://github.com/Vysp3r/Vela"],
                        ["aboutGithubLink", "https://github.com/Vysp3r"]
                    ]) {
                        root.findItem(aboutApp, name).trigger();
                        if (!mock.requestedActions.includes("url:" + url)) throw Error("About link failed: " + name);
                    }
                    visit("appearance");
                    item("interfaceFontCombo").activated(item("interfaceFontCombo").model.indexOf("Sans Serif"));
                    if (prefs.fontFamily !== "Sans Serif") throw Error("Font selection did not apply");
                    item("iconThemeCombo").activated(1);
                    if (prefs.iconTheme !== "Papirus") throw Error("Icon theme selection did not apply");
                    const refreshes = desktopStyle.refreshes;
                    visit("sound"); visit("appearance");
                    if (desktopStyle.refreshes !== refreshes + 1) throw Error("Returning to Appearance did not refresh");
                    if (item("interfaceFontCombo").currentText !== "Sans Serif" || item("iconThemeCombo").currentText !== "Papirus") throw Error("Saved appearance choices were lost on navigation");
                    pageCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-settings-" + root.step + ".png"))); keys.wait(80);
                }
                if (state.activePopover === "Display") {
                    const displayPage = root.findItem(launcher.contentItem, "displayPage");
                    if (theme.uiScale === 1) {
                        const fitState = {settingsSection: 0, activePopover: "Display"};
                        const fitPage = displayFitComponent.createObject(launcher.contentItem, {theme: theme, displayService: mock, session: featureMock, appState: fitState, opacity: 0});
                        keys.wait(20);
                        const fitList = root.findItem(fitPage, "displaySettingsList");
                        if (fitList.contentHeight > fitList.height + 1) throw Error("Normal Display panel requires unnecessary scrolling");
                        if (root.findItem(fitPage, "applyDisplaySettings").visible ||
                                root.findItem(fitPage, "discardDisplayEdits").visible ||
                                root.findItem(fitPage, "retryDisplayDiscovery").visible)
                            throw Error("Clean display page showed extra footer actions");
                        const comfort = root.findItem(fitPage, "displayComfortShortcut");
                        if (!comfort.visible || comfort.mapToItem(fitPage, 0, 0).y < fitList.y + fitList.height) throw Error("Display comfort shortcut must stay in the footer");
                        comfort.trigger();
                        if (fitPage.appState.settingsSection !== 7 || fitPage.appState.activePopover !== "Settings") throw Error("Display comfort shortcut opened the wrong settings section");
                        fitPage.update("scale", 1.5);
                        keys.wait(20);
                        if (fitList.contentHeight > fitList.height + 1) {
                            // Font metrics can require scrolling even at this size.
                            // It is unnecessary only if the preview can still shrink.
                            const overview = root.findItem(fitPage, "displayOverview");
                            if (overview.height > theme.displayOverviewMinimumHeight + 1 || !fitList.interactive)
                                throw Error("Display edits cause unnecessary scrolling");
                            fitList.contentY = fitList.contentHeight - fitList.height;
                            keys.wait(20);
                            if (Math.abs(fitList.contentY + fitList.height - fitList.contentHeight) > 1)
                                throw Error("Display edits cannot scroll to the last setting");
                            const lastControl = root.findItem(fitPage, "displayColorDepth");
                            const lastControlY = lastControl.mapToItem(fitList, 0, 0).y;
                            if (lastControlY < 0 || lastControlY + lastControl.height > fitList.height + 1)
                                throw Error("Last display setting remains clipped after scrolling");
                        }
                        const fitApply = root.findItem(fitPage, "applyDisplaySettings");
                        const fitApplyY = fitApply.mapToItem(fitPage, 0, 0).y;
                        if (!fitApply.visible || !fitApply.enabled || fitApplyY < 0 || fitApplyY + fitApply.height > fitPage.height + 1)
                            throw Error("Display Apply action is unreachable after edits");
                        fitPage.viewportHeight = 400;
                        keys.wait(20);
                        if (fitList.contentHeight <= fitList.height) throw Error("Small Display panel lost scrolling fallback");
                        fitPage.destroy();
                    }
                    const selector = root.findItem(launcher.contentItem, "displaySelector");
                    const identify = root.findItem(launcher.contentItem, "identifyDisplays");
                    const wasDirty = displayPage.dirty;
                    identify.trigger(); keys.wait(10);
                    if (!mock.identifying || mock.identifyOutputs.length !== displayPage.draft.length || displayPage.dirty !== wasDirty)
                        throw Error("Identify must label draft identities without changing layout");
                    if (!root.findItem(launcher.contentItem, "displayPreviewName0").text) throw Error("Display preview name missing");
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
                    if (!color.visible || !vrr.visible || !depth.visible) throw Error("Supported display controls must be visible directly");
                    if (color.values[color.recommendedIndex] !== "auto" || vrr.values[vrr.recommendedIndex] !== 2) throw Error("Supported recommendations missing");
                    if (vrr.displayText.includes("Recommended") || depth.displayText.includes("Recommended")) throw Error("Closed dropdowns must not include recommendation labels");
                    color.forceActiveFocus(); keys.keyClick(Qt.Key_Space); keys.wait(10);
                    keys.keyClick(Qt.Key_Down); keys.wait(10);
                    const colorOption = color.popup.contentItem.itemAtIndex(color.highlightedIndex);
                    if (!colorOption || !colorOption.description.startsWith(color.optionDescriptions[color.highlightedIndex])) throw Error("Highlighted color option missing tooltip description");
                    keys.wait(550);
                    if (!colorOption.tooltip.visible || colorOption.tooltip.text !== colorOption.description) throw Error("Keyboard option tooltip not visible");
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
                    mock.outputs = [alternateOutput, output]; keys.wait(10);
                    const outputTest = root.findItem(list, "audioOutputTest");
                    outputTest.trigger();
                    if (mock.outputTestNode !== alternateOutput || mock.sink !== output || outputTest.label !== "Stop test sound")
                        throw Error("Test sound did not target the non-default output (" + outputTest.detail + ", target " + (mock.outputTestNode?.name || "missing") + ", default " + mock.sink?.name + ")");
                    outputTest.trigger();
                    if (mock.outputTesting) throw Error("Stop test sound did not cancel playback");
                    outputTest.trigger();
                    page.currentTab = 1;
                    if (mock.outputTesting) throw Error("Leaving Output did not stop test playback");
                    mock.outputs = [output]; page.currentTab = 0; keys.wait(10);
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
                    const scrollBar = list.ScrollBar.vertical;
                    list.contentY = 0;
                    keys.mouseClick(scrollBar, scrollBar.width / 2, scrollBar.height * 0.8);
                    keys.wait(20);
                    if (list.contentY <= 0) throw Error("Scrollbar track click did not scroll");
                    list.contentY = 0;
                    keys.wait(20);
                    const thumbY = scrollBar.topPadding + scrollBar.visualSize * scrollBar.availableHeight / 2;
                    keys.mousePress(scrollBar, scrollBar.width / 2, thumbY);
                    keys.mouseMove(scrollBar, scrollBar.width / 2, scrollBar.height * 0.7, 30);
                    keys.mouseRelease(scrollBar, scrollBar.width / 2, scrollBar.height * 0.7);
                    keys.wait(20);
                    if (list.contentY <= 0 || scrollBar.pressed) throw Error("Scrollbar thumb drag did not scroll or release");
                    list.contentY = 80;
                    buttons[0].forceActiveFocus();
                    keys.keyClick(Qt.Key_Down);
                    keys.wait(20);
                    if (page.currentTab !== 1 || list.contentY !== 0) throw Error("Input section navigation failed");
                    const selection = root.findItem(list, "audioDeviceSelection");
                    if (!selection || selection.label !== "Selected" || selection.enabled)
                        throw Error("Default microphone is not marked selected");
                    const micTest = root.findItem(list, "audioMicrophoneTest");
                    micTest.trigger();
                    if (mock.microphoneTestNode !== input) throw Error("Microphone test did not start explicitly");
                    buttons[1].forceActiveFocus();
                    keys.keyClick(Qt.Key_Down);
                    keys.wait(20);
                    if (mock.microphoneTestNode) throw Error("Leaving Input did not stop microphone test");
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
                    page.currentTab = 0;
                    if (page.applicationGroups.length) throw Error("Leaving Applications retained grouped streams");
                    page.currentTab = 2;
                    if (page.applicationGroups.length !== 1) throw Error("Returning to Applications did not regroup live streams");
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
                    mock.status = Object.assign({}, oldStatus, {profiles: [wiredProfile], devices: [{name: "eno1", type: "ethernet", state: "connected", connection: "Wired connection 1", uuid: "wired-uuid"}], wifi: null, wifiEnabled: true, networks: []});
                    keys.wait(20);
                    keys.wait(160);
                    const wiredCard = root.findItem(launcher.contentItem, "networkWired-eno1");
                    if (!wiredCard || wiredCard.actionLabel !== "Disconnect" || !wiredCard.settingsLabel || network.savedProfiles.length || root.findItem(launcher.contentItem, "networkSaved-wired-uuid")) throw Error("Connected wired profile duplicated or missing settings");
                    if (wiredCard.title !== wiredProfile.name || !wiredCard.subtitle.includes("eno1")
                        || wiredCard.badge !== "Connected" || !wiredCard.highlighted)
                        throw Error("The Ethernet card must show the connection, interface and highlighted Connected badge");
                    const adapterCard = root.findItem(network, "networkAdapterCard");
                    const wifiSwitch = root.findItem(network, "networkWifiSwitch");
                    const scanButton = root.findItem(adapterCard, "networkScan");
                    const wifiSectionHeading = root.findItem(network, "networkWifiSectionHeading");
                    const wifiEmpty = root.findItem(network, "networkWifiEmpty");
                    const ethernetHeading = root.findItem(network, "networkEthernetHeading");
                    if (!ethernetHeading.visible || ethernetHeading.text !== "Ethernet" || wifiEmpty.visible
                        || scanButton?.visible || wifiSwitch.visible || wifiSwitch.enabled || adapterCard.subtitle !== "No Wi-Fi adapter available")
                        throw Error("An Ethernet-only session should omit Wi-Fi actions and discovery");
                    const savedWiredProfile = {uuid: "saved-wired-uuid", name: "Office Ethernet", type: "802-3-ethernet", autoconnect: false, metered: "unknown", personal: false, options: {}};
                    const profile = {uuid: "test-uuid", name: "Home Wi-Fi", type: "802-11-wireless", autoconnect: true, metered: "unknown", personal: true,
                        options: {"ipv4.method": "auto", "ipv4.dns": "", "ipv6.method": "auto"}};
                    mock.status = Object.assign({}, mock.status, {
                        profiles: [wiredProfile, savedWiredProfile, profile], wifi: {name: "wlan0", state: "disconnected"}
                    });
                    keys.wait(10);
                    if (!wifiEmpty.visible || adapterCard.title !== "Wireless adapter" || !wifiSwitch.visible || !wifiSwitch.checked)
                        throw Error("An available Wi-Fi adapter with no networks needs a Wi-Fi section and empty state");
                    const savedEthernet = root.findItem(network, "networkSaved-saved-wired-uuid");
                    const savedWifi = root.findItem(network, "networkSaved-test-uuid");
                    if ([wiredCard, adapterCard, savedEthernet, savedWifi].some(card => card?.radius !== theme.cardRadius))
                        throw Error("Network connections and the Wi-Fi adapter must use the standard rounded cards");
                    const top = item => item.mapToItem(network, 0, 0).y;
                    const right = item => item.mapToItem(network, item.width, 0).x;
                    const centerY = item => item.mapToItem(network, 0, item.height / 2).y;
                    if (!wifiSectionHeading?.visible || wifiSectionHeading.text !== "Wi-Fi" || top(wifiSectionHeading) >= top(adapterCard)
                        || Math.abs(wifiSectionHeading.mapToItem(network, 0, 0).x - ethernetHeading.mapToItem(network, 0, 0).x) > 1
                        || Math.abs((top(adapterCard) - top(wifiSectionHeading) - wifiSectionHeading.height)
                            - (top(wiredCard) - top(ethernetHeading) - ethernetHeading.height)) > 1)
                        throw Error("Ethernet and Wi-Fi must have matching headings above their first cards");
                    if (!savedEthernet?.visible || !savedWifi?.visible || top(ethernetHeading) >= top(wiredCard)
                        || top(wiredCard) >= top(savedEthernet) || top(savedEthernet) >= top(wifiSectionHeading)
                        || top(adapterCard) >= top(wifiEmpty) || top(wifiEmpty) >= top(savedWifi))
                        throw Error("Ethernet, including its saved profiles, must precede Wi-Fi and its saved networks");
                    if (!scanButton?.visible || !scanButton.activeFocusOnTab || scanButton.iconName !== "view-refresh-symbolic"
                        || scanButton.label !== "Scan for nearby Wi-Fi networks"
                        || Math.abs(wifiSwitch.mapToItem(network, 0, 0).x - right(scanButton) - theme.tight) > 1
                        || Math.abs(centerY(scanButton) - centerY(wifiSwitch)) > 1)
                        throw Error("The accessible Scan icon must sit immediately before the Wi-Fi switch");
                    scanButton.forceActiveFocus(); keys.keyClick(Qt.Key_Return);
                    if (mock.networkRequest.action !== "scan" || mock.networkRequest.data.device !== "wlan0")
                        throw Error("Enter on the Scan icon did not use the Wi-Fi adapter");
                    keys.keyClick(Qt.Key_Tab);
                    if (!wifiSwitch.activeFocus) throw Error("Tab from Scan must move right to the Wi-Fi switch");
                    keys.keyClick(Qt.Key_Space);
                    if (mock.networkRequest.action !== "radio" || mock.networkRequest.data.enabled !== false)
                        throw Error("Space on the Wi-Fi switch did not request disabling the radio");
                    mock.status = Object.assign({}, mock.status, {wifi: null}); keys.wait(10);
                    const connectivity = root.findItem(network, "networkConnectivity");
                    const reachability = [[0, ""], [2, "Sign-in required"], [3, "Limited internet access"], [4, ""]];
                    for (const [value, label] of reachability) {
                        mock.status = Object.assign({}, mock.status, {connectivity: value}); keys.wait(10);
                        const summary = wiredProfile.name + (label ? " · " + label : "");
                        if (connectivity.text !== label || connectivity.visible !== !!label || testNetwork.summary !== summary) throw Error("Network reachability did not update for state " + value);
                    }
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
                    const securedNearby = {key: "secured", ssid: "Nearby Wi-Fi", signal: 90, security: "WPA2 Personal", joinSecurity: "wpa-psk", uuid: "", active: false};
                    const openNearby = {key: "open", ssid: securedNearby.ssid, signal: 75, security: "Open network", joinSecurity: "open", bssid: "12:34:56:78:9a:bc", uuid: "", active: false};
                    mock.status = Object.assign({}, oldStatus, {profiles: [profile], wifiEnabled: true, wifi: {name: "wlan0", state: "disconnected"}, networks: [securedNearby, openNearby]});
                    keys.wait(20);
                    if (!adapterCard.actionToggle || !wifiSwitch.checked || adapterCard.iconName !== "network-wireless-symbolic") throw Error("Wi-Fi adapter must use the shared icon and checked switch");
                    mock.status = Object.assign({}, mock.status, {wifiEnabled:false}); keys.wait(10);
                    if (wifiSwitch.checked || scanButton.visible || adapterCard.iconName !== "network-wireless-disabled-symbolic") throw Error("Wi-Fi off state missing");
                    mock.status = Object.assign({}, mock.status, {wifiHardwareEnabled:false}); keys.wait(10);
                    const savedCard = root.findItem(network, "networkSaved-test-uuid");
                    if (wifiSwitch.enabled || !wifiSwitch.visible || !adapterCard.subtitle.includes("Blocked by the system") || scanButton.visible || savedCard.actionEnabled || !savedCard.settingsLabel) throw Error("Wi-Fi hardware block controls");
                    mock.status = Object.assign({}, mock.status, {wifiEnabled:true, wifiHardwareEnabled:true}); keys.wait(10);
                    if (!wifiSwitch.enabled || !wifiSwitch.checked || !scanButton.visible || wifiEmpty.visible || !root.findItem(network, "networkSaved-test-uuid").actionEnabled) throw Error("Wi-Fi controls did not recover after hardware block");
                    keys.wait(theme.fastDuration);
                    pageCard.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-network-base-" + (theme.uiScale > 1 ? "scaled" : "desktop") + ".png")));
                    keys.wait(80);
                    const securedCard = root.findItem(network, "networkNearby-secured");
                    const openCard = root.findItem(network, "networkNearby-open");
                    if (!securedCard || !openCard || securedCard.title !== openCard.title || securedCard.subtitle === openCard.subtitle || securedCard.actionKey === openCard.actionKey) throw Error("Same-name networks need distinct security and action feedback");
                    const savedHeading = root.findItem(network, "networkSavedWifiHeading");
                    const savedProfileCard = root.findItem(network, "networkSaved-test-uuid");
                    if (Math.abs(top(securedCard) - top(adapterCard) - adapterCard.height - theme.normal) > 1
                        || !savedHeading?.visible || !savedProfileCard?.visible || savedHeading.text !== "Saved networks"
                        || top(openCard) >= top(savedHeading) || top(savedHeading) >= top(savedProfileCard))
                        throw Error("Nearby networks must directly follow the adapter and precede the saved networks heading");
                    openCard.activated(); keys.wait(10);
                    const joinButton = root.findItem(launcher.contentItem, "networkJoin");
                    if (!joinButton.activeFocus) throw Error("Open network must focus Connect, not hidden password");
                    const overview = mock.status;
                    mock.status = Object.assign({}, overview, {networks: [securedNearby]}); keys.wait(10);
                    if (joinButton.enabled || !root.findItem(network, "networkJoinAvailability").visible) throw Error("Missing access point did not explain disabled Connect");
                    const newAccessPoint = Object.assign({}, openNearby, {bssid: "12:34:56:78:9a:bd"});
                    mock.status = Object.assign({}, overview, {networks: [securedNearby, newAccessPoint]}); keys.wait(10);
                    joinButton.activated();
                    if (mock.networkRequest.action !== "join" || mock.networkRequest.data.security !== "open" || mock.networkRequest.data.bssid !== newAccessPoint.bssid || mock.networkRequest.data.device !== "wlan0") throw Error("Join lost the current access point");
                    network.cancelPending();
                    const active = Object.assign({}, securedNearby, {active: true});
                    const feedback = root.findItem(network, "networkActionFeedback");
                    const networkList = root.findItem(network, "networkList");
                    const deviceStates = [["connecting", "Connecting…"], ["connected", "Connected"], ["disconnecting", "Disconnecting…"]];
                    for (const [deviceState, badge] of deviceStates) {
                        mock.status = Object.assign({}, overview, {wifi: {name: "wlan0", state: deviceState}, networks: [active]}); keys.wait(10);
                        const card = root.findItem(network, "networkNearby-secured");
                        if (card.badge !== badge || card.actionEnabled !== (deviceState === "connected")) throw Error("Incorrect Wi-Fi action during " + deviceState);
                        if (deviceState === "connected") {
                            card.activated();
                            if (mock.networkRequest.action !== "disconnect" || mock.networkRequest.target !== active.ssid) throw Error("Disconnect lost the selected network name");
                        }
                    }
                    testNetwork.currentAction = "disconnect"; testNetwork.actionTarget = active.ssid;
                    mock.busy = true; keys.wait(10);
                    if (feedback.text !== "Disconnecting from “" + active.ssid + "”…" || feedback.parent !== network || networkList.y < feedback.height) throw Error("Disconnect progress is not pinned above the list");
                    mock.busy = false; mock.lastError = "Disconnecting took too long. Check the connection status and try again."; keys.wait(10);
                    if (!feedback.visible || feedback.text !== mock.lastError || networkList.y < feedback.height) throw Error("Disconnect failure is not pinned above the list");
                    mock.lastError = "";
                    mock.status = overview; keys.wait(10);
                    network.join({ssid: "Secured network", security: "WPA2"}); keys.wait(10);
                    const joinPassword = root.findItem(launcher.contentItem, "networkPassword");
                    if (!joinPassword.activeFocus) throw Error("Secured network must focus password");
                    joinPassword.text = "test-password";
                    keys.keyClick(Qt.Key_Return); keys.wait(10);
                    if (mock.networkRequest.action !== "join" || mock.networkRequest.data.password !== "test-password" || joinPassword.text !== "") throw Error("Password Enter did not submit join");
                    network.cancelPending();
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
                        {address: "AA:BB:CC:DD:EE:02", name: "Wireless keyboard", paired: false, connected: false, trusted: false, blocked: false, battery: ""},
                        {address: "AA:BB:CC:DD:EE:03", name: "Blocked accessory", paired: false, connected: false, trusted: false, blocked: true, battery: ""}
                    ]});
                    keys.wait(20);
                    keys.compare(bluetooth.knownDevices.length, 2);
                    keys.compare(bluetooth.nearbyDevices.length, 1);
                    const adapterCard = root.findItem(bluetooth, "bluetoothAdapterCard");
                    const adapterHeight = adapterCard.height;
                    adapterCard.settingsActivated(); keys.wait(10);
                    keys.verify(adapterCard.expanded && adapterCard.height > adapterHeight, "Adapter settings expand their card");
                    const name = root.findItem(bluetooth, "bluetoothComputerName");
                    name.text = "Living room"; name.textEdited(); name.editingFinished();
                    keys.verify(mock.requestedActions.includes("bluetooth-name:Living room"));
                    const renameCount = mock.requestedActions.length;
                    name.editingFinished();
                    keys.compare(mock.requestedActions.length, renameCount);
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
                    mock.status = Object.assign({}, mock.status, {powered: false});
                    keys.verify(!scan.visible, "Discovery is hidden while Bluetooth is off");
                    keys.verify(adapterCard.actionEnabled, "An unblocked radio can be turned on");
                    keys.verify(bluetooth.knownDevices.some(d => d.blocked), "Blocked devices remain manageable with the radio off");
                    mock.status = Object.assign({}, mock.status, {radioBlocked: true});
                    keys.verify(adapterCard.subtitle.includes("Blocked by the system") && !adapterCard.actionEnabled);
                    mock.status = Object.assign({}, mock.status, {radioBlocked: false});
                    keys.verify(adapterCard.actionEnabled, "Power is available after clearing the block");
                    mock.status = Object.assign({}, mock.status, {powered: true});
                    keys.verify(scan.visible);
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
                if (state.activePopover === "Wallpaper") {
                    keys.verify(wallpaperTools.ready);
                    keys.verify(wallpaperTools.enabled);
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
