    property string sampleLabel: ""
    property var memorySamples: ({})
    Process {
        id: memorySample
        command: ["sh", "-c", "exec awk '$1==\"Rss:\" {rss=$2} $1==\"Pss:\" {pss=$2} $1==\"Private_Dirty:\" {dirty=$2} END {printf \"{\\\"Rss\\\":%d,\\\"Pss\\\":%d,\\\"Private_Dirty\\\":%d}\\n\",rss,pss,dirty}' \"/proc/$PPID/smaps_rollup\""]
        stdout: StdioCollector { onStreamFinished: {
            const value = JSON.parse(text.trim());
            root.memorySamples[root.sampleLabel] = value;
            console.log("MEMORY_SAMPLE", root.sampleLabel, text.trim());
        } }
    }
    function sample(label) { sampleLabel=label; memorySample.running=true; keys.tryVerify(() => memorySamples[label] !== undefined, 3000); }
    Timer {
        interval: 800; running: true
        onTriggered: {
            try {
                keys.tryVerify(()=>prefs.ready,3000);
                const routes=["appearance","displays","sound","network","bluetooth","privacy.lock","appearance.wallpaper","notifications","system.about"];
                root.sample("initial-open");
                function find(name) { return root.findItem(launcher.contentItem,name); }
                function settings() { return find("detailPageLoader").item; }
                function visit(route) { state.openSettings(route, ""); keys.wait(120); }
                function loadedPages() {
                    let count=0;
                    function walk(item) {
                        if(item.modelData && item.modelData.id && item.sourceComponent !== undefined && item.active) count++;
                        for(const child of item.children || []) walk(child);
                    }
                    walk(settings()); return count;
                }
                visit("appearance");
                find("themeModeCombo").activated(0);
                find("lightStartTime").text="08:45"; find("lightStartTime").textEdited();
                function editor(key) {
                    function walk(item) {
                        if(item.uiStateKey===key)return item;
                        for(const child of item.children || []) {const found=walk(child);if(found)return found;}
                        return null;
                    }
                    return walk(settings());
                }
                visit("displays");
                editor("DisplayPage").update("scale",1.25);
                visit("appearance.wallpaper");
                keys.tryVerify(() => wallpaperTools.ready, 5000);
                editor("WallpaperPage").pathDraft=Quickshell.env("VELA_MEMORY_IMAGE");
                editor("WallpaperPage").saveCurrent();
                keys.tryVerify(() => !wallpaperTools.busy && !wallpaperTools.hasPending, 5000);
                visit("network");
                const network=find("networkPage");
                network.join({ssid:"Fixture",security:"WPA2"}); keys.wait(50);
                find("networkPassword").text="fixture-only-secret";
                visit("system.about");
                if(!find("networkPage")) throw Error("Credential page was destroyed");
                state.launcherOpen=false; keys.wait(5500);
                if(!launcher.contentLoaded) throw Error("Credential form did not defer unloading");
                if(JSON.stringify(launcher.settingsMemory).indexOf("fixture-only-secret")>=0) throw Error("Credential entered draft records");
                find("networkPassword").text=""; keys.wait(5500);
                if(launcher.contentLoaded) throw Error("Cleared credential form prevented unloading");
                state.launcherOpen=true; keys.wait(100); visit("appearance");
                if(find("lightStartTime").text!=="08:45") throw Error("Draft lost across launcher destruction");
                visit("displays");
                if(editor("DisplayPage").draft[0].scale!==1.25) throw Error("Display draft lost");
                visit("appearance.wallpaper");
                if(editor("WallpaperPage").pathDraft!==Quickshell.env("VELA_MEMORY_IMAGE")) throw Error("Saved wallpaper lost across launcher destruction");
                visit("appearance");
                if(loadedPages()!==1) throw Error("Inactive Settings pages remained loaded");
                // A reopen within the grace period keeps the same visual tree.
                const originalCard=find("launcherCard");
                state.launcherOpen=false; keys.wait(100); state.launcherOpen=true; keys.wait(100);
                if(find("launcherCard")!==originalCard) throw Error("Quick reopen rebuilt the launcher");
                for(let cycle=0;cycle<5;cycle++) {
                    state.launcherOpen=true; keys.wait(100);
                    state.openSettings("appearance",""); keys.wait(100);
                    for(const route of routes) { state.openSettings(route,""); keys.wait(100); }
                    visit("appearance.wallpaper");
                    const wallpaper = editor("WallpaperPage");
                    wallpaper.inheritDraft = false; wallpaper.typeDraft = "image";
                    wallpaper.pathDraft = Quickshell.env("VELA_MEMORY_IMAGE");
                    keys.tryCompare(find("wallpaperImagePreview"), "status", Image.Ready, 5000);
                    wallpaper.typeDraft = "particles"; wallpaper.densityDraft = "dense";
                    keys.wait(100);
                    root.sample("visited-"+cycle);
                    if(cycle===0) {
                        root.findItem(launcher.contentItem,"launcherCard").grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-memory.png")));
                        keys.wait(100);
                    }
                    const previousApplications = launcher.applications;
                    launcher.applications = [{id:"search-test",name:"Idle search probe"}];
                    state.searchText = "Idle search probe";
                    keys.verify(launcher.results.some(row => row.id === "search-test"));
                    state.launcherOpen=false;
                    keys.compare(launcher.results.length, 0);
                    keys.compare(launcher.searchIndex.length, 0);
                    keys.wait(5500);
                    launcher.applications = [{id:"search-test",name:"Idle search probe changed"}];
                    keys.compare(launcher.results.length, 0);
                    keys.compare(launcher.searchIndex.length, 0);
                    launcher.applications = previousApplications;
                    root.sample("closed-"+cycle);
                    if(launcher.contentLoaded || find("launcherCard")) throw Error("Closed launcher retained its visual tree");
                    if(JSON.stringify(launcher.settingsMemory).length>100000) throw Error("Draft records grew beyond fixture bounds");
                }
                const closed = [1,2,3,4].map(i => root.memorySamples["closed-" + i]);
                const growth = Math.max(...closed.map(v => v.Pss)) - closed[0].Pss;
                const privateGrowth = Math.max(...closed.map(v => v.Private_Dirty)) - closed[0].Private_Dirty;
                console.log("MEMORY_METRIC closed_pss_growth_kib", growth);
                console.log("MEMORY_METRIC closed_private_growth_kib", privateGrowth);
                keys.verify(growth <= 16384 && privateGrowth <= 16384, "Closed UI memory exceeded the 16 MiB post-warmup growth budget");
                console.log("UI_PASS memory cycles"); Qt.quit();
            } catch(error) { console.log("UI_FAIL",error.message); Qt.quit(); }
        }
    }
}
