//@ pragma UseQApplication
import QtQuick
import Quickshell
import QtTest
import "../osd"
import "../services"
import ".."

ShellRoot {
    id: root
    Theme { id: theme; reducedMotion: true }
    WorkspaceFeedback { id: feedback; initialDelay: 20; duration: 80; current: "1"; hovered: strip.interacting }
    property int refreshes: 0
    property var nextGeometry: ({at: [0, 0], size: [960, 540]})
    property var nextWindows: [appWindow]
    QtObject {
        id: appWindow
        property var workspace: ({name: "1"})
        property var lastIpcObject: ({})
    }
    WindowService {
        id: previewService
        windows: []; monitors: []; workspaces: []
        refreshToplevels: () => {
            root.refreshes++;
            appWindow.lastIpcObject = root.nextGeometry;
            windows = root.nextWindows;
        }
    }
    QtObject {
        id: appearancePreferences
        property bool ready: false
        property bool effectiveLightTheme: false
    }
    QtObject {
        id: fakeBackend
        property bool ready: true
        property int subscriptions: 0
        property int activeOperations: 0
        property var sent: []
        signal response(double id, bool ok, string error, var data)
        signal unavailable(string name)
        function acquire(name) { subscriptions++; }
        function release(name) { subscriptions--; }
        function beginOperation() { activeOperations++; }
        function endOperation() { activeOperations--; }
        function send(method, params) { sent = sent.concat([{method: method, params: params}]); return sent.length; }
    }
    AppearanceService { id: appearance; preferences: appearancePreferences; backend: fakeBackend }
    QtObject {
        id: stylePreferences
        property bool ready: false
        property string fontFamily: ""
        property real fontPointSize: 10.5
        property string iconTheme: ""
        property int saves: 0
        function save() { saves++; }
    }
    QtObject {
        id: styleBackend
        property bool ready: true
        property int subscriptions: 0
        property int activeOperations: 0
        property var sent: []
        signal response(double id, bool ok, string error, var data)
        signal unavailable(string name)
        function acquire(name) { subscriptions++; }
        function release(name) { subscriptions--; }
        function beginOperation() { activeOperations++; }
        function endOperation() { activeOperations--; }
        function send(method, params) { sent = sent.concat([{method:method, params:params}]); return sent.length; }
    }
    DesktopAppearanceService { id: desktopStyle; preferences: stylePreferences; backend: styleBackend }
    Preferences { id: savedPreferences }
    WindowService {
        id: orderedService
        property var sent: []
        usingLua: false
        dispatch: request => { sent = sent.concat([request]); }
        windows: []; monitors: []
        workspaces: [1,2,3,4,5,6,7,8].map(n => ({name: String(n), id: n, monitor: {name: "DP-1"}}))
    }
    QtObject {
        id: previewBackend
        property bool ready: true
        property int reads: 0
        property int operations: 0
        property int serial: 0
        property string revision: ""
        signal response(double id, bool ok, string error, var data)
        signal unavailable(string name)
        signal event(string name, var data)
        function acquire(name) { if (name === "display_reads") reads++; }
        function release(name) { if (name === "display_reads") reads--; }
        function beginOperation() { operations++; }
        function endOperation() { operations--; }
        function send(method, params) { revision = params.revision; return ++serial; }
    }
    WindowService {
        id: cached
        workspaceBackend: previewBackend
        windows: []; monitors: []; workspaces: []
        refreshToplevels: () => {}
    }
    Component { id: reloadedPreferences; Preferences {} }
    Timer {
        interval: 200; running: true
        onTriggered: {
            try { workspaceTests.test_switcher(); }
            catch (error) { console.log("WORKSPACE_UI_FAIL", error, error.stack); Qt.quit(); }
        }
    }
    FloatingWindow {
        id: window
        visible: true
        implicitWidth: 800; implicitHeight: 300
        color: theme.window
        WorkspaceStrip {
            id: strip
            x: 50; y: 80; width: 700
            theme: theme; current: "1"
            windows: previewService.windows
            items: orderedService.workspacesForMonitor("DP-1")
            property string clicked: ""
            property int wheelDirection: 0
            onActivated: workspace => clicked = workspace.name
            onCycleRequested: direction => wheelDirection = direction
        }
        TestCase {
            id: workspaceTests
            name: "WorkspaceSwitcher"
            when: false
            function checkPreviewLifetime() {
                const snapshot = {workspaceSnapshot:{monitors:[],workspaces:[]}};
                const first = {revision:"one",windows:[{address:"one",workspace:{name:"1"},size:[2,3]}]};
                previewBackend.event("display",snapshot);
                for (let i=0;i<3;i++) {
                    cached.setWorkspacePreviewVisible("a",true);
                    cached.setWorkspacePreviewVisible("b",true);
                    tryCompare(previewBackend,"operations",1);
                    const old = previewBackend.serial;
                    cached.setWorkspacePreviewVisible("a",false);
                    compare(previewBackend.operations,1);
                    cached.setWorkspacePreviewVisible("b",false);
                    compare(previewBackend.operations,0);
                    compare(previewBackend.reads,0);
                    cached.setWorkspacePreviewVisible("a",true);
                    tryCompare(previewBackend,"operations",1);
                    previewBackend.response(old,true,"",{revision:"late",windows:[]});
                    verify(cached.previewRevision !== "late");
                    compare(previewBackend.revision,i ? "one" : "");
                    previewBackend.response(previewBackend.serial,true,"",first);
                    compare(cached.previewWindows.length,1);
                    cached.setWorkspacePreviewVisible("a",false);
                }
                cached.setWorkspacePreviewVisible("a",true);
                tryCompare(previewBackend,"operations",1);
                const pending = previewBackend.serial;
                previewBackend.unavailable("display");
                compare(previewBackend.operations,0);
                previewBackend.event("display",snapshot);
                tryCompare(previewBackend,"operations",1);
                previewBackend.response(pending,true,"",{revision:"late",windows:[]});
                compare(cached.previewRevision,"one");
                previewBackend.response(previewBackend.serial,true,"",{revision:"two",windows:[]});
                compare(cached.previewWindows.length,0);
                cached.setWorkspacePreviewVisible("a",false);
                compare(previewBackend.reads,0);
                const sent = previewBackend.serial;
                wait(250);
                compare(previewBackend.serial,sent);
            }
            function test_switcher() {
                checkPreviewLifetime();
                compare(styleBackend.sent.length, 0);
                stylePreferences.ready = true;
                compare(styleBackend.sent.length, 1);
                compare(styleBackend.sent[0].method, "appearance.style");
                compare(styleBackend.sent[0].params.action, "read");
                compare(styleBackend.sent[0].params.icons.length, 0, "Default startup must leave app icon resolution to Qt");
                const family = desktopStyle.fonts[0];
                const styleData = {family:family, size:11, theme:"Adwaita", themes:[{id:"Adwaita",name:"Adwaita"}], icons:{test:"file:///icon.svg"}};
                desktopStyle.refresh();
                desktopStyle.refresh(true);
                desktopStyle.refresh();
                compare(styleBackend.sent.length, 1, "Catalog changes must wait for the current style read");
                styleBackend.response(1, true, "", styleData);
                verify(desktopStyle.loaded);
                compare(stylePreferences.saves, 0, "Reading desktop choices must not apply or persist them");
                compare(Object.keys(desktopStyle.iconPaths).length, 0, "Default startup must not use custom icon paths");
                tryVerify(() => styleBackend.sent.length === 2, 500, "Queued refreshes must become one catalog read");
                styleBackend.response(2, true, "", styleData);
                compare(desktopStyle.iconPaths.test, "file:///icon.svg", "Ordinary reads must not downgrade the queued catalog read");
                desktopStyle.refresh();
                compare(styleBackend.sent[2].params.icons.length, 0);
                styleBackend.response(3, true, "", Object.assign({}, styleData, {icons: {}}));
                compare(desktopStyle.iconPaths.test, "file:///icon.svg", "A same-theme settings read must retain recovered icon paths");
                desktopStyle.apply(family, 12, "Adwaita");
                compare(styleBackend.sent[3].params.action, "apply");
                styleBackend.response(4, false, "Private failure", {});
                compare(stylePreferences.saves, 0);
                compare(desktopStyle.error, "Private failure");
                desktopStyle.apply(family, 12, "Adwaita");
                styleBackend.response(5, true, "", Object.assign({}, styleData, {size:12}));
                compare(stylePreferences.saves, 1);
                compare(stylePreferences.fontFamily, family);
                compare(stylePreferences.fontPointSize, 12);
                compare(stylePreferences.iconTheme, "Adwaita");
                compare(desktopStyle.iconPaths.test, "file:///icon.svg");
                compare(styleBackend.subscriptions, 0); compare(styleBackend.activeOperations, 0);
                compare(fakeBackend.sent.length, 0, "Do not publish before preferences load");
                appearancePreferences.ready = true;
                tryCompare(fakeBackend, "subscriptions", 1);
                compare(fakeBackend.sent[0].params.light, false);
                appearancePreferences.effectiveLightTheme = true;
                wait(10); compare(fakeBackend.sent.length, 1);
                fakeBackend.response(1, true, "", {});
                tryVerify(() => fakeBackend.sent.length === 2);
                compare(fakeBackend.sent[1].params.light, true);
                fakeBackend.response(2, true, "", {});
                compare(appearance.applied, "prefer-light");
                compare(fakeBackend.subscriptions, 0); compare(fakeBackend.activeOperations, 0);
                fakeBackend.ready = false;
                appearancePreferences.effectiveLightTheme = false;
                wait(10); compare(fakeBackend.sent.length, 2);
                fakeBackend.ready = true;
                tryVerify(() => fakeBackend.sent.length === 3);
                fakeBackend.response(3, false, "Settings unavailable", {});
                compare(appearance.error, "Settings unavailable");
                wait(50); compare(fakeBackend.sent.length, 3, "Do not loop on permanent errors");
                appearancePreferences.effectiveLightTheme = true;
                tryVerify(() => fakeBackend.sent.length === 4);
                fakeBackend.response(4, true, "", {});
                compare(appearance.error, "");
                tryCompare(feedback, "initialized", true);
                verify(!feedback.showing, "Do not flash on startup");
                feedback.current = "2";
                verify(feedback.showing, "Show on a workspace change");
                mousePress(strip, strip.cell / 2, strip.height / 2);
                verify(strip.interacting);
                wait(160);
                verify(feedback.showing, "Keep the switcher open during a held click");
                mouseRelease(strip, strip.cell / 2, strip.height / 2);
                compare(strip.clicked, "1");
                tryCompare(feedback, "showing", false, 500);
                mouseClick(strip, strip.cell * 1.5, strip.height / 2, Qt.LeftButton, Qt.MetaModifier);
                compare(strip.clicked, "2");
                mouseWheel(strip, strip.cell / 2, strip.height / 2, 0, -120, Qt.NoButton, Qt.MetaModifier);
                compare(strip.wheelDirection, 1);
                mouseWheel(strip, strip.cell / 2, strip.height / 2, 0, 120, Qt.NoButton, Qt.MetaModifier);
                compare(strip.wheelDirection, -1);
                mouseClick(strip, strip.width - strip.cell / 2, strip.height / 2);
                compare(strip.start, 3);
                compare(strip.clicked, "2", "Overflow pages without switching workspaces");
                strip.current = "8";
                verify(strip.visibleItems.some(w => w.name === "8"));
                theme.textScale = 1.3; theme.largeTargets = true; theme.lightTheme = true;
                verify(strip.height > 0);
                feedback.reveal(); feedback.dismiss(); verify(!feedback.showing);
                tryCompare(savedPreferences, "ready", true);
                // Legacy saved orders remain private data, but no longer affect navigation.
                savedPreferences.loadedFields = Object.assign({}, savedPreferences.loadedFields,
                    {workspaceOrder: {"DP-1": ["3", "1", "2"]}});
                strip.current = "1"; strip.pageStart = 0;
                strip.clicked = "";
                mousePress(strip, strip.cell / 2, strip.height / 2);
                mouseMove(strip, strip.cell * 2.8, strip.height / 2, 50);
                wait(160); verify(feedback.showing || strip.interacting);
                mouseRelease(strip, strip.cell * 2.8, strip.height / 2);
                compare(strip.clicked, "", "Dragging never activates a workspace");
                compare(strip.items.map(w => w.name).join(), "1,2,3,4,5,6,7,8", "Dragging cannot change workspace order");
                verify(!strip.interacting);
                verify(orderedService.cycleWorkspace("DP-1", "3", 1));
                compare(orderedService.sent[0], "workspace 4", "Wheel/keys follow compositor order");
                verify(orderedService.cycleWorkspace("DP-1", "3", -1));
                compare(orderedService.sent[1], "workspace 2");
                // Moving outside cancels; stationary clicks still activate.
                mousePress(strip, strip.cell / 2, strip.height / 2);
                mouseMove(strip, strip.cell * 2, -20, 50);
                mouseRelease(strip, strip.cell * 2, -20);
                compare(strip.clicked, "");
                mouseClick(strip, strip.cell / 2, strip.height / 2);
                compare(strip.clicked, "1");
                // A drag to the edge neither pages nor activates overflow.
                strip.clicked = "";
                mousePress(strip, strip.cell / 2, strip.height / 2);
                mouseMove(strip, strip.width - 5, strip.height / 2, 50);
                wait(450);
                compare(strip.start, 0);
                mouseRelease(strip, strip.width - 5, strip.height / 2);
                compare(strip.start, 0);
                compare(strip.clicked, "");
                // Returning to the pressed card after moving also cancels the click.
                mousePress(strip, strip.cell / 2, strip.height / 2);
                mouseMove(strip, strip.cell * 2, strip.height / 2, 50);
                mouseMove(strip, strip.cell / 2, strip.height / 2, 50);
                mouseRelease(strip, strip.cell / 2, strip.height / 2);
                compare(strip.clicked, "");
                const defaultBodySize = theme.bodyText;
                savedPreferences.fontFamily = family;
                savedPreferences.fontPointSize = 12;
                savedPreferences.iconTheme = "Adwaita";
                savedPreferences.iconOverrides = {test:"file:///selected-icon.svg"};
                compare(savedPreferences.iconUrl("test"), "file:///selected-icon.svg");
                compare(savedPreferences.iconUrl("/icon #1.svg"), "file:///icon%20%231.svg");
                theme.fontFamily = savedPreferences.fontFamily;
                theme.fontPointSize = savedPreferences.fontPointSize;
                verify(theme.bodyText > defaultBodySize, "Applied font size scales the shared typography tokens");
                savedPreferences.writePreferences();
                wait(200);
                const reloaded = createTemporaryObject(reloadedPreferences, root);
                verify(reloaded); tryCompare(reloaded, "ready", true);
                compare(reloaded.fontFamily, family);
                compare(reloaded.fontPointSize, 12);
                compare(reloaded.iconTheme, "Adwaita");
                compare(Object.keys(reloaded.iconOverrides).length, 0, "Resolved icon cache stays out of preferences");
                compare(reloaded.loadedFields.workspaceOrder["DP-1"].join(), "3,1,2", "Saving other preferences preserves the unused legacy order");
                compare(orderedService.workspacesForMonitor("DP-1").map(w => w.name).join(), "1,2,3,4,5,6,7,8");
                // Opening/closing/reflow can change geometry without a native
                // geometry event. Refresh only while at least one popup is visible.
                strip.items = [{name: "1", id: 1}]; strip.current = "1";
                wait(250); compare(root.refreshes, 0, "No hidden refreshes");
                previewService.setWorkspacePreviewVisible("first", true);
                tryVerify(() => root.refreshes > 0);
                const preview = findChild(strip, "workspaceWindowPreview");
                verify(preview && preview.width > 0, "New app acquires visible geometry");
                const width = preview.width;
                const before = root.refreshes;
                previewService.setWorkspacePreviewVisible("first", true);
                previewService.setWorkspacePreviewVisible("second", true);
                compare(root.refreshes, before, "Two monitors share one cadence");
                wait(440);
                verify(root.refreshes - before >= 1 && root.refreshes - before <= 3,
                    "Refresh stays bounded to a 200ms cadence across monitors");
                root.nextGeometry = {at: [240, 0], size: [480, 540]};
                tryCompare(preview, "width", width / 2, 500);
                compare(findChild(strip, "workspaceWindowPreview"), preview,
                    "Geometry changes preserve the existing delegate");
                previewService.setWorkspacePreviewVisible("first", false);
                const otherMonitor = root.refreshes;
                tryVerify(() => root.refreshes > otherMonitor, 500);
                root.nextWindows = [];
                tryVerify(() => findChild(strip, "workspaceWindowPreview") === null, 500);
                previewService.setWorkspacePreviewVisible("second", false);
                const stopped = root.refreshes;
                wait(300); compare(root.refreshes, stopped, "Stop when the last popup hides");
                strip.items = []; compare(strip.visibleItems.length, 0);
                console.log("WORKSPACE_UI_PASS");
                Qt.callLater(Qt.quit);
            }
        }
    }
}
