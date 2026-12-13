    Timer {
        interval: 800; running: true
        onTriggered: {
            try {
                keys.tryVerify(() => prefs.ready, 3000);
                function find(name) { return root.findItem(launcher.contentItem, name); }
                function openSample(label, pause) {
                    state.launcherOpen = false; keys.wait(pause);
                    const start = Date.now();
                    state.launcherOpen = true;
                    keys.tryVerify(() => launcher.card !== null, 3000);
                    keys.tryCompare(find("launcherContentLoader"), "opacity", 1);
                    let rendered = false;
                    launcher.card.grabToImage(result => { result.saveToFile(Quickshell.shellPath("ui-polish-" + label + ".png")); rendered = true; });
                    keys.tryVerify(() => rendered, 3000);
                    console.log("POLISH_METRIC", label + "_render_ms", Date.now() - start);
                }
                openSample("cold", 5300);
                openSample("warm", 200);
                // A page can temporarily have no Window during unload/reparenting.
                const detachedComponent = Qt.createComponent(Quickshell.shellPath("launcher/DetailView.qml"));
                const detached = detachedComponent.createObject(null, {
                    theme: theme, appState: state, audioService: null,
                    applications: [], preferences: prefs, notificationCenter: mock,
                    networkService: null, bluetoothService: null, displayService: null, systemActions: null
                });
                keys.verify(detached !== null, detachedComponent.errorString());
                keys.verify(!root.findItem(detached, "detailPageLoader").active);
                detached.destroy(); keys.wait(1);
                find("launcherSearch").forceActiveFocus();
                keys.keyClick(Qt.Key_F1); keys.wait(180);
                keys.compare(state.activePopover, "Settings");
                const helpSettings = find("detailPageLoader").item;
                keys.verify(helpSettings !== null);
                keys.compare(helpSettings.destination, "keyboard.help");
                const shortcutsSection = find("settingsCategory-keyboard.help");
                shortcutsSection.forceActiveFocus();
                keys.keyClick(Qt.Key_F6);
                keys.verify(shortcutsSection.activeFocus, "F6 should leave Settings focus in place");
                keys.keyClick(Qt.Key_F, Qt.ControlModifier);
                keys.verify(find("settingsSearch").activeFocus, "Ctrl+F should still focus Settings search");
                launcher.card.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-polish-help.png")));
                keys.wait(80);
                const settingsList = find("settingsList");
                settingsList.flick(0, -2200);
                keys.tryVerify(() => settingsList.contentY >= settingsList.contentHeight - settingsList.height - 1,
                    1500, "The end of the desktop defaults should be reachable by scrolling");
                launcher.card.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-polish-help-desktop.png")));
                keys.wait(80);
                launcher.handleEscape(); keys.wait(180);
                keys.verify(find("launcherSearch").activeFocus);
                const original = launcher.applications;
                launcher.applications = [{id: "menu-fixture", name: "Menu Fixture"}];
                state.searchText = "Menu Fixture";
                const results = find("launcherSearchResults");
                keys.tryVerify(() => results.currentItem !== null);
                const menu = Array.from(results.currentItem.data).find(item => item.objectName === "searchResultMenu");
                keys.verify(!!menu, "The selected app should have a menu");
                keys.keyClick(Qt.Key_F10, Qt.ShiftModifier);
                keys.verify(!menu.visible, "Shift+F10 should leave app actions closed");
                keys.keyClick(Qt.Key_Menu);
                keys.tryCompare(menu, "visible", true);
                menu.close();
                state.searchText = "";
                launcher.applications = Array.from({length:2000}, (_, i) => ({id:"fixture-" + i, name:"Editor " + i, genericName:"Text editor", keywords:["document"], noDisplay:false}));
                const firstQueryTimings = [], warmQueryTimings = [];
                for (let i = 0; i < 80; i++) {
                    state.searchText = "";
                    let start = Date.now();
                    state.searchText = "editor";
                    const firstResults = launcher.results;
                    firstQueryTimings.push(Date.now() - start);
                    const index = launcher.searchIndex;
                    keys.compare(index.length, 2000);
                    keys.verify(firstResults.length > 0);

                    start = Date.now();
                    state.searchText = i % 2 ? "editor " + i : "edtor";
                    const warmResults = launcher.results;
                    warmQueryTimings.push(Date.now() - start);
                    keys.verify(warmResults.length > 0);
                    keys.verify(launcher.searchIndex === index, "Typing must reuse the launcher index");
                }
                firstQueryTimings.sort((a,b) => a-b);
                warmQueryTimings.sort((a,b) => a-b);
                console.log("POLISH_METRIC search_first_query_2000_apps_p95_ms", firstQueryTimings[75]);
                console.log("POLISH_METRIC search_warm_query_2000_apps_p95_ms", warmQueryTimings[75]);
                state.searchText = "";
                launcher.applications = original;
                state.openSettings("system.about", ""); keys.wait(200);
                keys.tryVerify(() => Backend.ready, 3000);
                if (find("aboutDiagnostics").visible) throw Error("Diagnostics expanded by default");
                find("aboutDiagnosticsDisclosure").activated();
                find("copyDiagnostics").trigger();
                const report = JSON.parse(Quickshell.clipboardText);
                keys.compare(report.application, "Vela");
                keys.verify(!!report.build.source_sha256);
                keys.compare(Object.keys(report).sort().join(), "activeOperations,application,backend,build,pendingCallbacks,protocol,reconnects,subsystems");
                launcher.card.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-polish-about.png")));
                keys.wait(80);
                state.openSettings("appearance", ""); keys.wait(180);
                theme.textScale = 1.3;
                state.activePopover = ""; state.searchText = "audio"; keys.wait(180);
                keys.verify(find("launcherSearch").height >= theme.controlHeight);
                launcher.card.grabToImage(result => result.saveToFile(Quickshell.shellPath("ui-polish-large-search.png")));
                keys.wait(80);
                theme.reducedMotion = true;
                state.launcherOpen = false;
                keys.compare(launcher.visible, false);
                console.log("UI_PASS POLISH_UI_PASS"); Qt.quit();
            } catch (e) { console.error("UI_FAIL POLISH_UI_FAIL", e, e.stack); Qt.quit(); }
        }
    }
}
