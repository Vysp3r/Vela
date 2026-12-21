import QtQuick
import QtTest
import Quickshell
import "services"

// Measure the model lifetime independently of compositor and renderer costs.
ShellRoot {
    WindowService {
        id: service
        windows: []
        monitors: []
        workspaces: []
        refreshToplevels: () => {}
    }
    TestCase {
        id: probe
        when: false
        function memory() {
            const xhr = new XMLHttpRequest();
            xhr.open("GET", "file:///proc/self/smaps_rollup", false);
            xhr.send();
            const text = xhr.responseText;
            return [Number(/^Pss:\s+(\d+)/m.exec(text)[1]), Number(/^Private_Dirty:\s+(\d+)/m.exec(text)[1])];
        }
        function populate(count) {
            const windows = Array.from({length:count}, (_,i) => ({
                address:"0x"+i, workspace:{name:"1"}, class:"app"+i,
                at:[100,100], size:[640,480], floating:false, focusIndex:i
            }));
            const start = Date.now();
            service.updatePreviews(windows);
            return Date.now()-start;
        }
        function measure(count) {
            const before = memory(), times = [];
            for (let cycle=0; cycle<25; cycle++) {
                const elapsed = populate(count);
                if (cycle >= 5) times.push(elapsed);
                wait(10);
                const sample = cycle === 0 || cycle === 24;
                const held = sample ? memory() : null;
                service.updatePreviews([]);
                wait(10);
                if (sample) console.log("PREVIEW_KIB",count,cycle,"before",before,"held",held,"discarded",memory());
            }
            times.sort((a,b) => a-b);
            console.log("PREVIEW_REBUILD_MS",count,times[10],times[18]);
        }
    }
    Timer {
        running: true
        interval: 100
        onTriggered: {
            try {
                probe.measure(Number(Quickshell.env("VELA_PREVIEW_COUNT")));
                Qt.quit();
            } catch (error) { console.error(error); Qt.exit(1); }
        }
    }
}
