import QtQuick
import Quickshell
import Quickshell.Io
import "services"
ShellRoot {
    Component.onCompleted: Quickshell.inhibitReloadPopup()
    ProcessSupervisor {
        command: ["sh", "-c", 'echo "$$"; exec sleep 60']
        onLine: data => console.log("CHILD_PID", data)
    }
    IpcHandler { target: "test"; function reload(): void { Qt.callLater(() => Quickshell.reload(false)); } }
}
