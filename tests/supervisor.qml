import QtQuick
import Quickshell
import "../services"

ShellRoot {
    id: root
    property int starts: 0
    property int failures: 0
    property int lines: 0
    property int phase: 0
    property int stoppedStarts: 0
    property var delays: []
    function check(value, message) { if (!value) { console.error("SUPERVISOR_FAIL", message); Qt.exit(1); } }
    ProcessSupervisor {
        id: monitor
        initialDelay: 30
        maximumDelay: 120
        startupTimeout: 100
        stableTime: 200
        command: ["/vela-test-missing-executable"]
        onRecovered: root.starts++
        onUnavailable: { root.failures++; root.delays.push(nextDelay); }
        onLine: root.lines++
    }
    Component.onCompleted: {
        monitor.recordDiagnostic("INFO tray started SECRET");
        check(monitor.error === "", "normal logging became an error");
        for (let i = 0; i < 100; ++i) monitor.recordDiagnostic(i % 2 ? "ERROR secret" : "WARN private");
        check(monitor.diagnostics.length === 16, "unbounded diagnostics");
        check(JSON.stringify(monitor.diagnostics).indexOf("secret") < 0, "payload retained");
    }
    Timer {
        interval: 25; running: true; repeat: true
        onTriggered: {
            if (root.phase === 0 && root.failures >= 4) {
                root.check(JSON.stringify(root.delays.slice(0,4)) === "[30,60,120,120]", "bounded start failure backoff " + root.delays);
                monitor.enabled = false;
                monitor.command = ["sh", "-c", "echo ready; exec sleep .05"];
                monitor.enabled = true;
                root.starts = 0; root.lines = 0;
                root.phase = 1;
            } else if (root.phase === 1 && root.starts >= 3) {
                root.check(root.lines >= 2, "line parsing and recovery");
                monitor.enabled = false;
                root.stoppedStarts = root.starts;
                root.phase = 2;
                stopped.start();
            }
        }
    }
    Timer {
        id: stopped; interval: 350
        onTriggered: {
            root.check(root.starts === root.stoppedStarts && !monitor.running && !monitor.retry.running, "intentional stop reconnected");
            monitor.command = ["sh", "-c", "echo steady; exec sleep 60"];
            monitor.enabled = true;
            stable.start();
        }
    }
    Timer {
        id: stable; interval: 350
        onTriggered: { monitor.nextDelay = 120; monitor.child.signal(15); verifyStable.start(); }
    }
    Timer {
        id: verifyStable; interval: 20
        onTriggered: {
            root.check(monitor.retry.interval === 30, "stable lifetime resets backoff");
            monitor.enabled = false;
            console.log("SUPERVISOR_PASS"); Qt.quit();
        }
    }
    Timer { interval: 5000; running: true; onTriggered: { console.error("SUPERVISOR_FAIL timeout"); Qt.exit(1); } }
}
