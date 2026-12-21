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
            property int operations: 0
            property int subscriptions: 0
            function beginOperation() { operations++; }
            function endOperation() { operations--; }
            function acquire(name) { subscriptions++; }
            function release(name) { subscriptions--; }
            property bool disconnectOnSend: false
            function send(method, parameters) {
                if (disconnectOnSend) {
                    disconnectOnSend = false;
                    ready = false;
                    unavailable("brightness");
                    return -1;
                }
                request = parameters;
                return ++serial;
            }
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
        function report() { return JSON.parse(Backend.diagnosticSummary()); }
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
        function test_iconBatches() {
            const service = styleService.createObject(this);
            const entries = Array.from({length:4100}, (_,i) => ({icon:"界".repeat(62) + '"' + i}));
            const names = service.icons([{icon:"界".repeat(67)}, {icon:" "}, {icon:"../bad"}, entries[0]].concat(entries));
            compare(names.length,4096);
            compare(names[0],entries[0].icon);
            const original = service.iconPaths;
            const writes = stylePreferences.writes;
            const data = {family:"Sans",size:11,theme:"A",themes:[{id:"A"}]};
            service.begin({action:"apply",family:"Sans",size:11,theme:"A"},names,true);
            let offset = 0, requests = 0;
            while (service.busy && requests < 30) {
                const params = styleBackend.request;
                compare(params.action,requests ? "icons" : "apply");
                verify(Backend.utf8Bytes(JSON.stringify(params)) <= 65536);
                compare(params.icons[0],names[offset]);
                compare(styleBackend.operations,1);
                verify(service.iconPaths === original);
                const count = requests ? params.icons.length : 17;
                // Return a partial first page and leave every other icon missing.
                const paths = {};
                for (let j=0;j<count;j++) if ((offset+j)%2 === 0) paths[params.icons[j]] = "file:///"+(offset+j);
                styleBackend.response(styleBackend.serial,true,"",Object.assign({icons:paths,processed:count},data));
                offset += count;
                requests++;
            }
            verify(requests > 1 && !service.busy);
            compare(offset,names.length);
            compare(Object.keys(service.iconPaths).length,2048);
            compare(service.iconPaths[names[4094]],"file:///4094");
            compare(stylePreferences.writes,writes+1);
            const committed = service.iconPaths;
            function partial() {
                service.begin({action:"read"},names,true);
                styleBackend.response(styleBackend.serial,true,"",Object.assign({icons:{partial:"bad"}},data));
                verify(service.busy);
            }
            partial();
            styleBackend.response(styleBackend.serial,false,"Failed",{});
            verify(service.iconPaths === committed);
            partial();
            styleBackend.response(styleBackend.serial,true,"",{theme:"B",icons:{wrong:"bad"}});
            verify(!service.busy && service.iconPaths === committed);
            partial();
            service.refresh(true);
            service.refresh(true);
            const stale = styleBackend.serial;
            styleBackend.response(stale,true,"",data);
            tryCompare(styleBackend,"serial",stale+1);
            styleBackend.response(stale,true,"",data);
            verify(service.busy && service.iconPaths === committed);
            styleBackend.response(styleBackend.serial,true,"",Object.assign({icons:{fresh:"url"}},data));
            compare(service.iconPaths.fresh,"url");
            partial();
            styleBackend.ready = false;
            styleBackend.unavailable("desktop_style");
            verify(!service.busy && service.retryRead);
            compare(styleBackend.subscriptions,0);
            styleBackend.ready = true;
            tryCompare(service,"busy",true);
            compare(styleBackend.request.action,"read");
            styleBackend.response(styleBackend.serial,true,"",Object.assign({icons:{}},data));
            compare(styleBackend.operations,0);
            compare(styleBackend.subscriptions,0);
            partial();
            service.destroy();
            wait(0);
            compare(styleBackend.operations,0);
            compare(styleBackend.subscriptions,0);
        }
        function test_healthAndRedaction() {
            Backend.monitor.recordDiagnostic("/SECRET/vela-backend: error while loading shared libraries: libexample.so.3: cannot open shared object file");
            verify(Backend.error.includes("libexample.so.3"));
            verify(Backend.error.includes(Backend.recoveryHint));
            verify(!Backend.diagnosticSummary().includes("SECRET"));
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
            verify(!Backend.diagnosticSummary().includes("SECRET"));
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
        function test_admission() {
            let rejected = 0;
            function reject(ok,error) { if (!ok && error && !error.includes("SECRET")) rejected++; }
            verify(Backend.send("ping",{},reject) < 0);
            compare(rejected,1);
            Backend.acquire("audio");
            frame("ready","backend");
            for (const [token,width] of [["x",1],["é",2],["界",3],["💡",4],["\n",2],["\"",2],["\0",6]]) {
                const n = 65536 - JSON.stringify({value:""}).length;
                const exact = token.repeat(Math.floor(n/width)) + "x".repeat(n%width);
                verify(Backend.send("ping",{value:exact}) > 0);
                verify(Backend.send("ping",{value:exact+"x"},reject) < 0);
            }
            compare(rejected,8);
            const circular = {};
            circular.secret = circular;
            verify(Backend.send("ping",circular,reject) < 0);
            compare(rejected,9);
            verify(Backend.send("m".repeat(1048576),{},reject) < 0);
            compare(rejected,10);
            let completed = 0;
            const ids = [];
            for (let i=0;i<8;i++) ids.push(Backend.send("ping",{},()=>completed++));
            verify(Backend.send("ping",{},reject) < 0);
            compare(rejected,11);
            compare(report().pendingCallbacks,8);
            frame("response","audio",{id:ids[0],ok:true});
            frame("response","audio",{id:ids[0],ok:true});
            compare(completed,1);
            Backend.pending[ids[1]].deadline = 0;
            Backend.deadlines.triggered();
            compare(completed,2);
            Backend.failed();
            compare(completed,8);
            compare(report().pendingCallbacks,0);
            verify(!Backend.deadlines.running);
            frame("ready","backend");
            const ok = Backend.send("ping",{},()=>{ completed++; Backend.failed(); });
            frame("response","audio",{id:ok,ok:true});
            compare(completed,9);
        }
        function test_disconnectDuringDispatch() {
            const operation = operationFactory.createObject(this,{backend:styleBackend});
            let finishes = 0;
            const params = {action:"read"};
            operation.finished.connect(()=>{
                if (++finishes === 1) operation.start(params);
            });
            styleBackend.disconnectOnSend = true;
            operation.start(params);
            compare(finishes,1);
            verify(operation.busy);
            compare(styleBackend.operations,1);
            styleBackend.ready = true;
            tryVerify(()=>operation.requestId > 0);
            compare(styleBackend.request.action,"read");
            styleBackend.response(styleBackend.serial,true,"",{});
            compare(finishes,2);
            compare(styleBackend.operations,0);
            compare(styleBackend.subscriptions,0);
            operation.destroy();
            wait(0);
        }
        function test_reentrantRejection() {
            Backend.acquire("audio");
            frame("ready","backend");
            const operation = operationFactory.createObject(this,{timeout:30});
            const errors = [];
            operation.finished.connect((ok,error)=>{
                errors.push(error);
                if (errors.length === 1) operation.start({value:"retry"});
            });
            const huge = {value:"SECRET"+"界".repeat(23000)};
            verify(operation.start(huge));
            compare(errors.length,1);
            verify(errors[0].includes("large"));
            verify(operation.busy && operation.requestId > 0);
            const id = operation.requestId;
            operation.cancel();
            frame("response","brightness",{id,ok:true});
            compare(errors.length,2);
            for (let i=0;i<20;i++) {
                verify(operation.start(huge));
                verify(!operation.busy && !operation.deadline.running);
                compare(operation.requestId,-1);
                verify(!Backend.subscribers.brightness);
                compare(report().activeOperations,0);
                compare(Object.keys(operation.parameters).length,0);
            }
            compare(errors.length,22);
            operation.start({});
            tryCompare(operation,"busy",false,500);
            verify(errors[22].includes("timed out"));
            operation.start({});
            Backend.failed();
            compare(errors.length,24);
            compare(report().activeOperations,0);
            verify(!Backend.diagnosticSummary().includes("SECRET"));
            operation.destroy();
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
                checks.test_admission(); checks.cleanup();
                checks.test_disconnectDuringDispatch(); checks.cleanup();
                checks.test_reentrantRejection(); checks.cleanup();
                checks.test_callbacksAndRecovery(); checks.cleanup();
                checks.test_style_service_clears_finished_progress_and_stale_notice(); checks.cleanup();
                checks.test_iconBatches(); checks.cleanup();
                console.log("DIAGNOSTICS_PASS");
            } catch (error) { console.error("DIAGNOSTICS_FAIL", error); }
            Qt.quit();
        }
    }
}
