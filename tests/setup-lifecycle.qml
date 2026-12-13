import QtQuick
import Quickshell
import "services"
ShellRoot {
    property bool prompted: false
    SetupService {
        id: setup
        onFirstRunRequested: {
            if (setup.busy || setup.rows.length) {
                console.log("SETUP_FAIL welcome emitted while busy or already checked");
                Qt.quit();
                return;
            }
            prompted = true;
        }
        onFinishedAction: action => {
            if (action === "first-run") {
                if (setup.error || prompted !== (Quickshell.env("EXPECT_PROMPT") === "yes")) {
                    console.log("SETUP_FAIL unexpected welcome state", setup.error);
                    Qt.quit();
                } else if (prompted) setup.refresh();
                else {
                    console.log("SETUP_LIFECYCLE_PASS");
                    Qt.quit();
                }
            }
            if (action === "status") {
                if (setup.error || !setup.rows.length) console.log("SETUP_FAIL missing setup steps", setup.error);
                else console.log("SETUP_LIFECYCLE_PASS");
                Qt.quit();
            }
        }
    }
    Timer { interval: 5000; running: true; onTriggered: { console.log("SETUP_FAIL timeout"); Qt.quit(); } }
}
