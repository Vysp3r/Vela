import QtQuick
import QtTest
import Quickshell
import "services"

ShellRoot {
    Component.onCompleted: Quickshell.inhibitReloadPopup()
    TestCase {
        id: checks
        when: false
        name: "BackendDiagnostics"
        QtObject {
            id: stylePreferences
            property bool ready: false
            property string fontFamily: ""
            property real fontPointSize: 11
            property string iconTheme: ""
            property int writes: 0
            function save() { writes++; }
        }
        QtObject {
            id: styleBackend
            property bool ready: true
            property int serial: 0
            property var request: ({})
            signal response(double id, bool ok, string error, var data)
            signal unavailable(string name)
            function beginOperation() {}
            function endOperation() {}
            function acquire(name) {}
            function release(name) {}
            function send(method, parameters) { request = parameters; return ++serial; }
        }
        Component {
            id: styleService
            DesktopAppearanceService { preferences: stylePreferences; backend: styleBackend }
        }
        function test_style_service_clears_finished_progress_and_stale_notice() {
            const service = styleService.createObject(this);
            verify(service);
            tryVerify(() => service.icons().includes("vela-test-style"));
            const writes = stylePreferences.writes;
            const family = service.fonts[0];
            const data = {family:family, size:11, theme:"Adwaita", themes:[{id:"Adwaita",name:"Adwaita"}],
                icons:{"vela-test-style": "file:///fixture.svg"}};
            service.notice = "Previously applied";
            service.refresh();
            verify(service.busy); verify(!service.applying);
            compare(service.notice, "");
            compare(styleBackend.request.action, "read");
            compare(styleBackend.request.icons.length, 0);
            styleBackend.response(styleBackend.serial, true, "", data);
            verify(!service.busy); verify(service.loaded);
            compare(Object.keys(service.iconPaths).length, 0);
            compare(stylePreferences.writes, writes);
            service.apply(family, 11, "Adwaita");
            verify(service.busy); verify(service.applying);
            verify(styleBackend.request.icons.includes("vela-test-style"));
            styleBackend.response(styleBackend.serial, false, "Could not save", {});
            verify(!service.busy); verify(!service.applying);
            compare(service.error, "Could not save");
            compare(stylePreferences.writes, writes);
            service.apply(family, 11, "Adwaita");
            const applySerial = styleBackend.serial;
            service.refresh();
            service.refresh();
            compare(styleBackend.serial, applySerial);
            styleBackend.response(styleBackend.serial, true, "", data);
            verify(!service.busy); verify(!service.applying);
            compare(stylePreferences.writes, writes + 1);
            compare(service.iconPaths["vela-test-style"], "file:///fixture.svg");
            verify(service.notice.length > 0);
            tryCompare(styleBackend, "serial", applySerial + 1);
            compare(styleBackend.request.action, "read");
            verify(!service.applying); compare(service.notice, "");
            verify(styleBackend.request.icons.includes("vela-test-style"));
            styleBackend.response(styleBackend.serial, true, "", data);
            compare(stylePreferences.writes, writes + 1);
            service.destroy();
        }
        Component { id: operationFactory; BackendOperation { subsystem: "brightness"; method: "brightness.request" } }
        function report() { return JSON.parse(Backend.diagnosticSummary); }
        function status(name) { return report().subsystems.find(row => row.name === name).status; }
        function initTestCase() { Backend.monitor.enabled = false; }
        function cleanup() {
            Backend.subscribers = ({});
            Backend.pending = ({});
            Backend.failed();
        }
        function frame(type, subsystem, extra) {
            Backend.receive(JSON.stringify(Object.assign({v:1, type:type, subsystem:subsystem}, extra || {})));
        }
        function test_healthAndRedaction() {
            Backend.monitor.recordDiagnostic("/SECRET/vela-backend: error while loading shared libraries: libexample.so.3: cannot open shared object file");
            verify(Backend.error.includes("libexample.so.3"));
            verify(Backend.error.includes(Backend.recoveryHint));
            verify(!Backend.diagnosticSummary.includes("SECRET"));
            compare(Backend.loaderLibrary("error: /SECRET/libexample.so.3"), "");
            compare(report().backend, "Inactive");
            compare(status("network"), "Inactive");
            Backend.acquire("network");
            compare(status("network"), "Reconnecting");
            frame("ready", "backend", {build:{version:"test", secret:"SECRET"}});
            compare(Backend.missingLibrary, "");
            compare(status("network"), "Starting");
            frame("ready", "network");
            compare(status("network"), "Available");
            frame("state", "network", {data:{ssid:"SECRET"}});
            frame("error", "network", {message:"SECRET"});
            frame("error", "SECRET", {message:"SECRET"});
            compare(status("network"), "Reconnecting");
            verify(!Backend.diagnosticSummary.includes("SECRET"));
            const before = report().reconnects;
            Backend.failed();
            frame("ready", "backend");
            compare(report().reconnects, before + 1);
            compare(status("network"), "Starting");
            Backend.release("network");
            compare(status("network"), "Inactive");
            const reconnects = report().reconnects;
            Backend.acquire("network");
            frame("ready", "backend");
            compare(report().reconnects, reconnects);
            Backend.reconnects = 1000000;
            Backend.failed();
            frame("ready", "backend");
            compare(report().reconnects, 1000000);
        }
        function test_operationLifetime() {
            const operation = operationFactory.createObject(this);
            verify(operation.start({secret:"SECRET"}));
            compare(report().activeOperations, 1);
            frame("ready", "backend");
            operation.dispatch();
            frame("response", "brightness", {id:operation.requestId, ok:true});
            compare(report().activeOperations, 0);
            verify(operation.start({}));
            operation.cancel();
            compare(report().activeOperations, 0);
            verify(operation.start({}));
            Backend.failed();
            compare(report().activeOperations, 0);
            verify(operation.start({}));
            operation.destroy();
            wait(0);
            compare(report().activeOperations, 0);
        }
        function test_callbacksAndRecovery() {
            Backend.acquire("audio");
            frame("ready", "backend");
            let completed = false;
            Backend.send("audio.cards", {}, () => { completed = true; });
            compare(report().pendingCallbacks, 1);
            Backend.failed();
            verify(completed);
            compare(report().pendingCallbacks, 0);
            verify(Backend.recoveryHint.length > 0);
        }
    }
    Timer {
        interval: 20; running: true
        onTriggered: {
            try {
                checks.initTestCase();
                checks.test_healthAndRedaction(); checks.cleanup();
                checks.test_operationLifetime(); checks.cleanup();
                checks.test_callbacksAndRecovery(); checks.cleanup();
                checks.test_style_service_clears_finished_progress_and_stale_notice(); checks.cleanup();
                console.log("DIAGNOSTICS_PASS");
            } catch (error) { console.error("DIAGNOSTICS_FAIL", error); }
            Qt.quit();
        }
    }
}
