    property string updateProbeOriginal: ""
    property bool updateProbeRemoved: false
    property bool updateProbeRestored: false
    FileView { id: updateProbe; path: Quickshell.shellPath("osd/WorkspaceOsd.qml") }
    Timer {
        interval: 400; running: !Quickshell.watchFiles
        onTriggered: {
            root.updateProbeOriginal = updateProbe.text();
            if (!root.updateProbeOriginal.includes("Scope {")) {
                console.log("ROOT_SMOKE_FAIL: update probe did not read the component"); Qt.quit(); return;
            }
            root.updateProbeRemoved = true;
            updateProbe.setText("// Simulated package transaction: component temporarily absent\n");
        }
    }
    Timer {
        interval: 900; running: !Quickshell.watchFiles
        onTriggered: {
            updateProbe.setText(root.updateProbeOriginal);
            root.updateProbeRestored = true;
        }
    }
    Timer {
        interval: 1500; running: true
        onTriggered: {
            if (Quickshell.watchFiles !== EXPECTED_WATCHING
                || (!EXPECTED_WATCHING && (!root.updateProbeRemoved || !root.updateProbeRestored))) {
                console.log("ROOT_SMOKE_FAIL: source-watching policy or update simulation"); Qt.quit(); return;
            }
            if (!shellPreferences.ready || shellPreferences.error
                || !shellWallpaperService.ready || shellWallpaperService.imageErrorText
                || !shellWallpaperService.enabled || Quickshell.screens.length === 0
                || !setupWindow.visible || shellIntegrationService.setup.busy || globalState.launcherOpen) {
                console.log("ROOT_SMOKE_FAIL"); Qt.quit(); return;
            }
            root.openLauncher(null);
            root.openLauncher({destination: "power"});
            root.openLauncher({page: "Notifications"});
            if (globalState.launcherOpen || globalState.activePopover || !setupWindow.visible) {
                console.log("ROOT_SMOKE_FAIL: launcher opened during setup"); Qt.quit(); return;
            }
            setupWindow.visible = false;
            shellWindowService.windows = [
                {address:"steam-main", title:"Steam", lastIpcObject:{class:"steam"}},
                {address:"steam-helper-1", title:"steamwebhelper", lastIpcObject:{}},
                {address:"steam-helper-2", title:"steamwebhelper", lastIpcObject:{}}
            ];
            smokeLauncher.applications = [{id:"steam", name:"Steam"}];
            const steamResults = smokeLauncher.search("steam");
            if (steamResults.length !== 1 || steamResults[0].id !== "steam"
                || smokeLauncher.search("steamwebhelper").length) {
                console.log("ROOT_SMOKE_FAIL: window records leaked into app search"); Qt.quit(); return;
            }
            root.openLauncher(null);
            if (!globalState.launcherOpen) {
                console.log("ROOT_SMOKE_FAIL: launcher stayed blocked after setup"); Qt.quit(); return;
            }
            globalState.activePopover = "Capture";
            if (!screenshotToolbar.visible || globalState.launcherOpen || globalState.activePopover) {
                console.log("ROOT_SMOKE_FAIL: capture route did not open standalone dialog");
                Qt.quit(); return;
            }
            screenshotToolbar.close();
            shellNotificationCenter.showEmail("Synthetic sender","Synthetic subject",[]);
            if (shellNotificationCenter.notices[0]?.summary !== "Synthetic sender") { console.log("ROOT_SMOKE_FAIL: email notification"); Qt.quit(); return; }
            shellNotificationCenter.clearEmail(true);
            const history = shellNotificationCenter.history;
            if (!history.unseen || history.entries[0].live || history.serialize().includes("Synthetic")) { console.log("ROOT_SMOKE_FAIL: private history"); Qt.quit(); return; }
            shellNotificationCenter.clearHistory();
            if ("recordingState" in shellCaptureService) {
                console.log("ROOT_SMOKE_FAIL: recording remains"); Qt.quit(); return;
            }
            console.log("ROOT_SMOKE_PASS"); Qt.quit();
        }
    }
