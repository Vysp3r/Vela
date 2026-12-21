import QtQuick
import Quickshell
import Quickshell.Io
import "services"
ShellRoot {
    id: root
    QtObject {
        id: prefs
        property bool ready: true
        property bool effectiveLightTheme: false
        property var nightLight: ({mode:"Off",start:1200,end:420,temperature:4000})
        property string fontFamily: ""
        property real fontPointSize: 10.5
        property string iconTheme: ""
        property int styleSaves: 0
        function save() { styleSaves++; }
    }
    AppearanceService { id: appearance; preferences: prefs }
    DesktopAppearanceService { id: desktop; preferences: prefs }
    NightLightService { id: night; preferences: prefs }
    BrightnessService { id: brightness }
    DisplayService { id: displays }
    readonly property string lateIconName: "vela-test-late-icon"
    property bool publishingLateIcon: false
    FileView {
        id: lateIconFile
        path: Quickshell.shellPath("data/icons/hicolor/48/apps/" + root.lateIconName + ".svg")
        printErrors: false
    }
    FileView {
        id: lateEntryFile
        path: Quickshell.shellPath("data/applications/vela-late-icon.desktop")
        printErrors: false
        onSaved: lateIconDelay.start()
    }
    Timer {
        id: lateIconDelay
        interval: 200
        onTriggered: lateIconFile.setText('<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48"><rect width="48" height="48" fill="blue"/></svg>')
    }
    Image {
        id: lateIcon
        source: desktop.iconPaths[root.lateIconName] || ""
    }
    property int step: 0
    property int ticks: 0
    function require(value, message) { if (!value) throw Error(message); }
    Component.onCompleted: { Quickshell.inhibitReloadPopup(); brightness.refresh(); }
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            try {
                ticks++;
                if (ticks > 150) {
                    const entryFound = DesktopEntries.applications.values.some(entry => entry.id === "vela-late-icon");
                    throw Error("service deadline at step " + step + ", late entry found: " + entryFound
                        + ", late icon: " + lateIcon.source + ", appearance error: " + desktop.error);
                }
                if (step === 0 && displays.status.outputs.length && brightness.outputs.length && desktop.loaded) {
                    if (!publishingLateIcon) {
                        require(!Object.keys(desktop.iconPaths).length, "Default startup resolved custom app icons");
                        require(!Quickshell.iconPath(lateIconName, true), "The late icon must miss in the live Qt loader before installation");
                        publishingLateIcon = true;
                        lateEntryFile.setText("[Desktop Entry]\nType=Application\nName=Late Icon Fixture\nExec=/bin/true\nIcon=" + lateIconName + "\n");
                        return;
                    }
                    if (lateIcon.status !== Image.Ready) return;
                    require(DesktopEntries.applications.values.some(entry => entry.id === "vela-late-icon"), "Late desktop entry not discovered");
                    require(String(lateIcon.source).endsWith("/hicolor/48/apps/" + lateIconName + ".svg"), "New icon must use the private hicolor file");
                    require(prefs.styleSaves === 0 && prefs.fontFamily === "" && prefs.iconTheme === "", "Resolving the late icon changed default appearance choices");
                    require(!brightness.outputs[0].available, "unmapped brightness was enabled");
                    prefs.nightLight = {mode:"Manual", start:1200, end:420, temperature:4000}; step++;
                } else if (step === 1 && night.applied) {
                    prefs.nightLight = {mode:"Manual", start:1200, end:420, temperature:5000}; step++;
                } else if (step === 2 && night.requestTemperature === 5000 && night.requestId < 0 && night.applied) {
                    prefs.nightLight = {mode:"Off", start:1200, end:420, temperature:5000};step++;
                } else if (step === 3 && !night.applied && !night.owningHeld && appearance.applied === "prefer-dark") {
                    require(appearance.applied === "prefer-dark" && !appearance.error, "dark preference was not reported");
                    prefs.effectiveLightTheme = true; step++;
                } else if (step === 4 && appearance.applied === "prefer-light") {
                    prefs.effectiveLightTheme = false;
                    Backend.invalidProtocol(); step++;
                } else if (step === 5 && Backend.ready) {
                    brightness.refresh();step++;
                } else if (step === 6 && !brightness.busy && !desktop.busy && appearance.applied === "prefer-dark") {
                    require(!Backend.subscribers.night_light && !Backend.subscribers.brightness, "optional subscription leaked");
                    desktop.apply(desktop.fonts.includes("Adwaita Sans") ? "Adwaita Sans" : desktop.fonts[0], 12, "VelaTest");
                    require(desktop.busy, "Desktop style request did not start: " + JSON.stringify({fonts:desktop.fonts.length, themes:desktop.iconThemes}));
                    step++;
                } else if (step === 7 && !desktop.busy) {
                    require(!desktop.error && prefs.styleSaves === 1, "Desktop font/icon application failed: " + desktop.error);
                    require(prefs.fontPointSize === 12 && prefs.iconTheme === "VelaTest", "Desktop choices not retained");
                    require(String(desktop.iconPaths["vela-test-style"]).endsWith("/VelaTest/48/apps/vela-test-style.svg"), "Selected theme icon not resolved");
                    const names = Array.from({length:4096}, (_,i) => "vela-test-style-" + "界".repeat(55) + i);
                    desktop.begin({action:"read"}, names, true);
                    step++;
                } else if (step === 8 && !desktop.busy) {
                    require(!desktop.error && Object.keys(desktop.iconPaths).length === 4096,
                        "Batched icon lookup failed: " + desktop.error);
                    const last = "vela-test-style-" + "界".repeat(55) + "4095";
                    require(desktop.iconPaths[last].endsWith("/VelaTest/48/apps/vela-test-style.svg"),
                        "Last page lost its hyphenated fallback");
                    require(prefs.styleSaves === 1 && !Backend.subscribers.desktop_style,
                        "An icon continuation saved settings or retained a subscription");
                    console.log("RUNTIME_QML_PASS"); Qt.quit();
                }
            } catch (error) { console.log("RUNTIME_QML_FAIL",error); Qt.quit(); }
        }
    }
}
