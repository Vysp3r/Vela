import Quickshell
import QtQuick
import Quickshell.Io

QtObject {
    id: root
    property string lastError: ""
    signal failed(string message)
    property string pendingAction: ""
    readonly property var commands: ({
        lock: ["hyprlock"],
        hibernate: [Quickshell.shellPath(".local/bin/vela-backend"), "sleep", "hibernate"],
        suspend: [Quickshell.shellPath(".local/bin/vela-backend"), "sleep", "suspend"],
        logout: ["uwsm", "stop"],
        restart: ["systemctl", "reboot"],
        shutdown: ["systemctl", "poweroff"],
        bluetoothSettings: [Quickshell.shellPath(".local/bin/vela-backend"), "terminal", "bluetoothctl"]
    })
    function openLocalDocument(path) {
        if (path !== "docs/privacy-and-comfort.md") return;
        openWithDefaultApp(Quickshell.shellPath(path));
    }
    function openLocalDirectory(path) {
        if (path.startsWith("/")) openWithDefaultApp(path);
    }
    function openUrl(url) {
        if (!url.startsWith("https://")) return;
        openWithDefaultApp(url);
    }
    function openWithDefaultApp(target) {
        Quickshell.execDetached(["uwsm", "app", "-t", "service", "--", "xdg-open", target]);
    }
    function run(name) {
        const argv = commands[name];
        if (!argv) return false;
        if (name.endsWith("Settings") || name === "lock") {
            Quickshell.execDetached(["uwsm", "app", "-t", "service", "--"].concat(argv));
            return true;
        }
        if (action.running) return false;
        lastError = "";
        pendingAction = name;
        action.command = argv;
        action.running = true;
        return true;
    }
    property Process action: Process {
        onExited: (code) => {
            if (code !== 0) { root.lastError = ["suspend", "hibernate"].includes(root.pendingAction) ? "Sleep cancelled: locking or the requested sleep action could not be confirmed." : "The requested system action failed."; root.failed(root.lastError); }
            root.pendingAction = "";
        }
    }
}
