import "Email.js" as Email
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    property var emailService: null
    property var email: Email.settings({})
    function setEmail(changes) { email = Email.settings(Object.assign({}, email, changes)); save(); }
    readonly property int pinLimit: 12
    property var trayOrder: []
    function setTrayOrder(order) { trayOrder = order; save(); }
    property var favorites: []
    property string fontFamily: ""
    property real fontPointSize: 10.5
    property string iconTheme: ""
    property var iconOverrides: ({})
    property var desktopAppearance: null
    property var audioNames: ({})
    function setAudioName(key, name) {
        if (!key) return;
        const next = Object.assign({}, audioNames);
        name = name.trim().slice(0, 120);
        if (name) next[key] = name;
        else delete next[key];
        audioNames = next;
        save();
    }
    function appName(entry) { return entry.name || entry.id; }
    function iconUrl(icon) {
        if (!icon) return "";
        if (icon.startsWith("/")) return "file://" + encodeURI(icon).replace(/#/g, "%23").replace(/\?/g, "%3F");
        if (icon.startsWith("file:///")) return icon;
        if (icon.includes("://")) return "";
        return iconOverrides[icon] || Quickshell.iconPath(icon, true);
    }
    function appIcon(entry) { return iconUrl(entry.icon || "application-x-executable"); }
    property var privacy: ({previews: true, apps: {}})
    property var nightLight: ({mode: "Off", temperature: 4000, start: 1200, end: 420})
    function setPrivacy(key, value) { privacy = Object.assign({}, privacy, {[key]: value}); save(); }
    function setAppPrivacy(app, key, value) {
        const apps = Object.assign({}, privacy.apps);
        apps[app] = Object.assign({}, apps[app] || {}, {[key]: value});
        setPrivacy("apps", apps);
    }
    function setNightLight(value) { nightLight = Object.assign({}, nightLight, value); save(); }
    property string colorSchemeError: ""
    property bool lightTheme: false
    function setLightTheme(enabled) { lightTheme = enabled; save(); }
    function setThemeMode(mode) {
        if (!["Automatic", "Light", "Dark", "OLED"].includes(mode)) return;
        automaticTheme = mode === "Automatic";
        lightTheme = mode === "Light";
        oledBlack = mode === "OLED";
        save();
    }
    property bool oledBlack: false
    property bool automaticTheme: false
    property int lightStartMinutes: 420
    property int darkStartMinutes: 1140
    readonly property bool effectiveLightTheme: automaticTheme
        ? isLightAt(clock.hours * 60 + clock.minutes, lightStartMinutes, darkStartMinutes) : lightTheme
    function isLightAt(now, start, end) {
        return start < end ? now >= start && now < end : now >= start || now < end;
    }
    function validMinute(value) { return Number.isInteger(value) && value >= 0 && value < 1440; }
    function setSchedule(light, dark) {
        if (!validMinute(light) || !validMinute(dark) || light === dark) return false;
        lightStartMinutes = light; darkStartMinutes = dark; save(); return true;
    }
    SystemClock { id: clock; enabled: root.automaticTheme; precision: SystemClock.Minutes }
    property real textScale: 1
    property bool highContrast: false
    property bool largeTargets: false
    property bool reducedMotion: false
    property string screenshotDirectory: ""
    function setScreenshotDirectory(path) { screenshotDirectory = path; save(); }
    property bool screenshotCopyToClipboard: false
    function setScreenshotCopyToClipboard(enabled) { screenshotCopyToClipboard = enabled === true; save(); }
    property string error: ""
    property bool ready: false
    property var loadedFields: ({})
    function save() { if (ready) saveTimer.restart(); }
    Timer { id: saveTimer; interval: 120; onTriggered: root.writePreferences() }
    property string storagePath: ""
    property string historyPath: ""
    Process {
        id: storage
        command: [Quickshell.shellPath(".local/bin/vela-backend"), "preferences", Quickshell.shellPath(".")]
        environment: Backend.loaderEnvironment
        running: true
        stderr: SplitParser { onRead: data => {
            const library = Backend.loaderLibrary(data);
            if (library) root.error = Backend.startupError(library);
        } }
        onRunningChanged: if (!running) Qt.callLater(() => {
            if (!root.storagePath && !root.error)
                root.error = Backend.startupError("");
        })
        stdout: StdioCollector { onStreamFinished: {
            try {
                const result = JSON.parse(text);
                root.historyPath = result.historyPath || "";
                if (result.path) root.storagePath = result.path;
                else root.error = result.error || "Preferences unavailable";
            } catch (e) { if (!root.error) root.error = Backend.startupError(""); }
        } }
    }
    function privateSettings() {
        return Object.assign({}, loadedFields, { email: Email.settings(email), trayOrder: trayOrder, privacy: privacy, nightLight: nightLight, audioNames: audioNames, favorites: favorites, reducedMotion: reducedMotion, textScale: textScale, highContrast: highContrast, largeTargets: largeTargets, lightTheme: lightTheme,
            screenshotDirectory: screenshotDirectory,
            screenshotCopyToClipboard: screenshotCopyToClipboard, oledBlack: oledBlack, automaticTheme: automaticTheme,
            lightStartMinutes: lightStartMinutes, darkStartMinutes: darkStartMinutes,
            fontFamily: fontFamily, fontPointSize: fontPointSize, iconTheme: iconTheme });
    }
    function writePreferences() {
        if (!ready) return;
        file.setText(JSON.stringify(privateSettings()));
    }
    function toggle(id) {
        if (favorites.includes(id)) favorites = favorites.filter(value => value !== id);
        else if (favorites.length < pinLimit) favorites = favorites.concat([id]);
        save();
    }
    function move(id, targetId) {
        const next = favorites.slice();
        const from = next.indexOf(id), to = next.indexOf(targetId);
        if (from < 0 || to < 0 || from === to) return;
        next.splice(from, 1); next.splice(to, 0, id); favorites = next; save();
    }
    FileView {
        id: file
        atomicWrites: true
        path: root.storagePath
        printErrors: false
        onLoaded: {
            try {
                const value = JSON.parse(text());
                root.loadedFields = Object.assign({}, value);
                root.email = Email.settings(value.email);
                delete root.loadedFields.email;
                delete root.loadedFields.interfaceStyle;
                delete root.loadedFields.captureOptionsExpanded;
                if (!Array.isArray(value.favorites) || value.favorites.some(id => typeof id !== "string")) throw Error("Invalid favorites");
                const names = value.audioNames || {};
                if (typeof names !== "object" || Array.isArray(names)
                    || Object.values(names).some(name => typeof name !== "string")) throw Error("Invalid audio names");
                if (value.privacy && typeof value.privacy === "object" && !Array.isArray(value.privacy)) {
                    const p = value.privacy;
                    root.privacy = Object.assign({}, p, {previews: p.previews !== false,
                        apps: p.apps && typeof p.apps === "object" && !Array.isArray(p.apps) ? p.apps : {}, hideMedia: p.hideMedia !== false});
                }
                const night = value.nightLight;
                if (night && ["Off", "Manual", "Scheduled"].includes(night.mode) && root.validMinute(night.start) && root.validMinute(night.end)
                    && Number.isInteger(night.temperature) && night.temperature >= 2500 && night.temperature <= 6500) root.nightLight = night;
                root.trayOrder = Array.isArray(value.trayOrder) ? [...new Set(value.trayOrder.filter(id => typeof id === "string" && id.length < 256))].slice(-256) : [];
                root.audioNames = names;
                root.favorites = [...new Set(value.favorites)].slice(0, root.pinLimit);
                root.reducedMotion = value.reducedMotion === true;
                root.textScale = [1, 1.15, 1.3].includes(value.textScale) ? value.textScale : 1;
                root.highContrast = value.highContrast === true;
                root.largeTargets = value.largeTargets === true;
                root.fontFamily = typeof value.fontFamily === "string" && value.fontFamily.length <= 200 ? value.fontFamily : "";
                root.fontPointSize = typeof value.fontPointSize === "number" && value.fontPointSize >= 8 && value.fontPointSize <= 20 ? value.fontPointSize : 10.5;
                root.iconTheme = typeof value.iconTheme === "string" && value.iconTheme.length <= 200 ? value.iconTheme : "";
                root.screenshotDirectory = typeof value.screenshotDirectory === "string" ? value.screenshotDirectory : "";
                root.screenshotCopyToClipboard = value.screenshotCopyToClipboard === true;
                root.lightTheme = value.lightTheme === true;
                root.oledBlack = value.oledBlack === true;
                root.automaticTheme = value.automaticTheme === true;
                if (root.validMinute(value.lightStartMinutes) && root.validMinute(value.darkStartMinutes)
                    && value.lightStartMinutes !== value.darkStartMinutes) {
                    root.lightStartMinutes = value.lightStartMinutes;
                    root.darkStartMinutes = value.darkStartMinutes;
                }
            } catch (e) { root.error = "Preferences could not be read; original data is preserved. Repair the file before saving."; root.ready = false; return; }
            root.ready = true;
        }
        onLoadFailed: error => {
            if (error !== FileViewError.FileNotFound) root.error = "Preferences unavailable. Check file permissions.";
            root.ready = false;
        }
        onSaveFailed: error => root.error = "Could not save preferences. Check file permissions."
        onSaved: root.error = ""
    }
}
