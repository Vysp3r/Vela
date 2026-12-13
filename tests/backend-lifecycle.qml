import QtQuick
import Quickshell
import Quickshell.Io
import "services"
ShellRoot {
    Component.onCompleted: Quickshell.inhibitReloadPopup()
    QtObject {
        Component.onCompleted: { Backend.acquire("display"); Backend.acquire("display"); Backend.release("display"); }
        Component.onDestruction: Backend.release("display")
    }
    Connections {
        target: Backend
        function onReadyChanged() { if (Backend.ready) console.log("CHILD_PID", Backend.monitor.processId); }
    }
    IpcHandler { target: "test"; function reload(): void { Qt.callLater(() => Quickshell.reload(false)); } }
}
