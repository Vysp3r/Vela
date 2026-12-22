    Timer {
        interval: 800; running: true
        onTriggered: {
            try {
                keys.tryVerify(() => prefs.ready, 3000);
                const settingsButton=root.findItem(launcher.contentItem,"shellSettingsButton");
                settingsButton.forceActiveFocus(); settingsButton.trigger(); keys.wait(150);
                const settings=root.findItem(launcher.contentItem,"detailPageLoader").item;
                function find(name) { return root.findItem(settings,name); }
                const navigation=find("settingsNavigation");
                if(navigation.labels.join("|")!=="Connectivity|Sound|Displays|Power & Lock|Appearance|Notifications|Shortcuts|About") throw Error("Unexpected sections");
                if (settings.pageId !== "network" || !find("networkPage")?.visible || !find("settingsSubcategory-network").checked)
                    throw Error("Fresh Settings did not open Network under Connectivity");
                const sections=["connectivity","sound","displays","power","appearance","notifications","keyboard.help","system.about"];
                const childRoutes = {
                    "notifications.email":"notifications", "network":"connectivity", "bluetooth":"connectivity", "appearance.wallpaper":"appearance",
                    "sound.input":"sound", "sound.applications":"sound",
                    "displays.brightness":"displays", "displays.night-light":"displays", "privacy.lock":"power"
                };
                const sharedPages = {"connectivity":"network", "privacy.lock":"power"};
                const submenuPages = ["notifications", "notifications.email", "network", "bluetooth", "sound", "sound.input", "sound.applications",
                    "displays", "displays.brightness", "displays.night-light", "appearance", "appearance.wallpaper"];
                const routes = sections.concat(Object.keys(childRoutes));
                for(const mode of ["desktop","scaled","large-text","narrow"]) {
                    launcher.card.width=mode==="narrow" ? 500 : 960;
                    theme.uiScale=mode==="scaled" ? 1.25 : 1;
                    prefs.textScale=mode==="large-text" ? 1.3 : 1;
                    prefs.largeTargets=mode==="large-text";
                    for(const route of routes) {
                        settings.openDestination(route,""); keys.wait(80);
                        if(settings.destination!==route || !settings.currentPage || settings.currentPage.implicitHeight<=0) throw Error("Missing destination "+route);
                        const page = sharedPages[route] || route;
                        const category = childRoutes[route] || route;
                        const showHeading = page !== "appearance.wallpaper" && !["connectivity", "sound", "displays"].includes(category) &&
                            (mode === "narrow" || page !== category);
                        if (find("settingsSectionHeading").visible !== showHeading)
                            throw Error("Incorrect responsive heading for " + route);
                        const selected = submenuPages.includes(page) ? "settingsSubcategory-" + page : "settingsCategory-" + category;
                        if (!find(selected).checked || settings.pageId !== page)
                            throw Error("Route did not select its group: " + route + " (" + settings.pageId + ", " + navigation.expandedCategory + ")");
                        if (find("settingsParentLink")) throw Error("A settings page still has an in-page Back button");
                        if(find("fontSelector") || find("fontRenderingDisclosure") || find("workspaceFeedback") || find("presentationMode") || find("permissionSelector")) throw Error("Removed controls remain");
                    }
                    settings.openDestination("displays",""); keys.wait(80);
                    launcher.card.grabToImage(result=>result.saveToFile(Quickshell.shellPath("ui-settings-"+mode+".png")));keys.wait(80);
                }
                theme.uiScale=1;prefs.textScale=1;prefs.largeTargets=false;launcher.card.width=960;
                for(const section of sections) {
                    settings.showAllCategories();keys.wait(30);
                    navigation.activated(section);keys.wait(80);
                    if(settings.history.length) throw Error("Section switch left history");
                    if(settings.destination!==section) throw Error("Section did not open its page: "+section);
                    const page = sharedPages[section] || section;
                    const selected = submenuPages.includes(page) ? "settingsSubcategory-" + page : "settingsCategory-" + section;
                    if(navigation.navigationEntries.length!==8 || !find(selected).checked) throw Error("Sidebar selection changed: "+section);
                }
                const displaysCategory = find("settingsCategory-displays");
                const monitors = find("settingsSubcategory-displays");
                const brightnessMenu = find("settingsSubcategory-displays.brightness");
                const nightLightMenu = find("settingsSubcategory-displays.night-light");
                displaysCategory.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.destination !== "displays" || !displaysCategory.activeFocus || !monitors.checked ||
                        !brightnessMenu.visible || !nightLightMenu.visible)
                    throw Error("Opening Displays did not reveal Monitors and its submenu");
                keys.keyClick(Qt.Key_Right); keys.wait(40);
                if (!monitors.activeFocus) throw Error("Right did not enter the submenu");
                keys.keyClick(Qt.Key_Down); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.destination !== "displays.brightness" || !brightnessMenu.activeFocus || !brightnessMenu.checked || settings.history.length)
                    throw Error("Keyboard did not select the Brightness page from the sidebar");
                keys.keyClick(Qt.Key_Left); keys.keyClick(Qt.Key_Left); keys.wait(40);
                if (!displaysCategory.activeFocus || brightnessMenu.visible || nightLightMenu.visible)
                    throw Error("Left did not return to and collapse the group");
                const connectivity = find("settingsCategory-connectivity");
                const bluetooth = find("settingsSubcategory-bluetooth");
                const networkRefreshes = mock.refreshes;
                connectivity.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.pageId !== "network" || !bluetooth.visible || !find("settingsSubcategory-network").checked ||
                        mock.refreshes !== networkRefreshes + 1)
                    throw Error("Connectivity did not open and refresh Network with Bluetooth in its submenu");
                bluetooth.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.pageId !== "bluetooth" || !bluetooth.checked || settings.history.length)
                    throw Error("Bluetooth submenu did not open its page");
                connectivity.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.pageId !== "network" || !find("settingsSubcategory-network").checked)
                    throw Error("Returning to Connectivity did not open Network");
                navigation.activated("system.about");keys.wait(80);
                theme.fontPointSize=20;prefs.textScale=1.3;keys.wait(80);
                const about=find("settingsCategory-system.about");
                let position=about.mapToItem(navigation,0,0);
                if(position.y<0 || position.y+about.height>navigation.height+1) throw Error("Typography change hid the selected section");
                launcher.card.width=720;keys.wait(80);
                position=about.mapToItem(navigation,0,0);
                if(position.y<0 || position.y+about.height>navigation.height+1) throw Error("Sidebar resize hid the selected section");
                theme.fontPointSize=10.5;prefs.textScale=1;launcher.card.width=960;keys.wait(40);
                settings.openExternalDestination("Theme","");keys.wait(80);
                if(settings.destination!=="appearance" || settings.history.length) throw Error("Legacy external route changed");
                settings.openExternalDestination("network","");keys.wait(80);
                const search=find("settingsSearch");
                search.text="sound output";search.forceActiveFocus();keys.wait(40);
                keys.keyClick(Qt.Key_Down);keys.wait(20);
                if(!find("settingsLink-sound").activeFocus) throw Error("Search result did not take focus");
                keys.keyClick(Qt.Key_Return);keys.wait(80);
                if(settings.destination!=="sound" || settings.history.length!==1) throw Error("Search result lost its Back origin");
                if(!settings.goBack()) throw Error("Search result has no Back action");keys.wait(80);
                if(search.text!=="sound output" || !find("settingsLink-sound").activeFocus) throw Error("Back lost search query or result focus");
                settings.openExternalDestination("keyboard.help","");launcher.card.width=500;keys.wait(80);
                if(!settings.goBack()) throw Error("Narrow page did not return to sections");keys.wait(40);
                if(!navigation.visible || !find("settingsCategory-keyboard.help").activeFocus || settings.goBack()) throw Error("Narrow Back did not settle on its section");
                displaysCategory.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(40);
                if (!navigation.visible || !nightLightMenu.visible) throw Error("Narrow Displays did not expand in the category list");
                nightLightMenu.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (navigation.visible || settings.destination !== "displays.night-light" || !settings.goBack())
                    throw Error("Narrow submenu did not open its page");
                keys.wait(40);
                if (!nightLightMenu.activeFocus) throw Error("Narrow Back did not restore the submenu focus");
                navigation.activated("power");keys.wait(80);
                if(navigation.visible || settings.history.length) throw Error("Narrow section selection retained navigation history");
                launcher.card.width=960;keys.wait(40);
                settings.showAllCategories();keys.wait(50);
                navigation.focusDestination("appearance");keys.keyClick(Qt.Key_End);keys.wait(20);
                if(!find("settingsCategory-system.about").activeFocus) throw Error("End did not focus final section");
                keys.keyClick(Qt.Key_Down);keys.wait(20);
                if(!find("settingsCategory-connectivity").activeFocus) throw Error("Keyboard wrap failed");
                navigation.activated("appearance");keys.wait(80);
                if (find("settingsLink-appearance.wallpaper")) throw Error("Style still has a Wallpaper shortcut");
                const wallpaper = find("settingsSubcategory-appearance.wallpaper");
                wallpaper.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.destination !== "appearance.wallpaper" || !wallpaper.checked)
                    throw Error("Wallpaper did not open directly from the Appearance submenu");
                const styleMenu = find("settingsSubcategory-appearance");
                styleMenu.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.destination !== "appearance" || !styleMenu.activeFocus)
                    throw Error("Returning to Style lost sidebar focus");
                find("lightStartTime").text="08:45";find("lightStartTime").textEdited();
                settings.openDestination("sound","");keys.wait(80);
                settings.openDestination("appearance","");keys.wait(80);
                if(find("lightStartTime").text!=="08:45") throw Error("Draft did not survive page unload");
                const displayRefreshes = mock.refreshes;
                const liveDisplayStatus = mock.status;
                const monitorsResult = launcher.search("monitors").find(result => result.destination === "displays");
                if (!monitorsResult) throw Error("Monitors search result is missing");
                settings.openDestination(monitorsResult.destination, monitorsResult.anchor); keys.wait(80);
                if (mock.refreshes !== displayRefreshes + 1) throw Error("Opening Monitors did not refresh discovery");
                if (find("monitorSettingsHeading") || !find("displayOverview").activeFocus)
                    throw Error("Monitors search did not focus the arrangement directly");
                const scrollView = find("settingsList");
                if (find("brightnessGroup") || find("nightLightEnabled"))
                    throw Error("The comfort controls still appear on the Monitors page");
                if (find("applyDisplaySettings").visible || find("discardDisplayEdits").visible || find("retryDisplayDiscovery").visible)
                    throw Error("Clean Monitors page showed extra footer actions");
                find("displayPage").update("scale",1.25);
                if (!find("applyDisplaySettings").visible || !find("discardDisplayEdits").visible)
                    throw Error("Monitor edits did not reveal Apply and Discard");
                mock.discoveryError = "Display discovery failed";
                const retry = find("retryDisplayDiscovery");
                if (!retry.visible || !retry.enabled) throw Error("Display discovery failure did not offer Retry");
                retry.trigger();
                if (mock.refreshes !== displayRefreshes + 2 || find("displayPage").output.scale !== 1.25)
                    throw Error("Retry did not refresh discovery while preserving the draft");
                mock.refreshing = true;
                if (retry.enabled) throw Error("Retry allowed simultaneous discovery reads");
                mock.refreshing = false;
                mock.discoveryError = "";
                settings.openDestination("displays.night-light","");keys.wait(80);
                const modeControl = find("nightLightEnabled");
                if (!modeControl?.activeFocus || find("brightnessGroup")?.visible || find("displayPage") ||
                        settings.pageId !== "displays.night-light" || !nightLightMenu.checked)
                    throw Error("Night Light did not open and focus its own page");
                const initialBrightness = featureMock.outputs;
                featureMock.outputs = initialBrightness.concat([{name:"eDP-1", label:"Internal", percent:40, available:true}]);
                settings.openDestination("displays.brightness","");keys.wait(80);
                const brightnessControl = find("brightnessControl");
                const brightnessY = brightnessControl?.mapToItem(scrollView, 0, 0).y;
                if (!brightnessControl?.activeFocus || brightnessY < 0 || brightnessY + brightnessControl.height > scrollView.height ||
                        settings.pageId !== "displays.brightness" || find("nightLightEnabled")?.visible || !brightnessMenu.checked)
                    throw Error("Brightness route did not focus an available slider on its own page");
                featureMock.outputs = initialBrightness;
                if (mock.refreshes !== displayRefreshes + 2) throw Error("Display submenu navigation repeated monitor discovery");
                settings.openDestination("appearance","");keys.wait(80);
                settings.openDestination("displays","");keys.wait(80);
                if(!find("displayPage").dirty || find("displayPage").output.scale!==1.25) throw Error("Monitor draft lost after leaving Displays");
                if (mock.refreshes !== displayRefreshes + 3) throw Error("Returning to Monitors did not refresh discovery");
                mock.status = Object.assign({}, liveDisplayStatus, {settingsPending: true}); keys.wait(80);
                if (find("applyDisplaySettings").visible || find("discardDisplayEdits").visible ||
                        !find("keepDisplaySettings").visible || !find("revertDisplaySettings").visible)
                    throw Error("Display trial did not show only its confirmation actions");
                const keep = find("keepDisplaySettings");
                const keepY = keep.mapToItem(scrollView, 0, 0).y;
                if (keepY < 0 || keepY + keep.height > scrollView.height)
                    throw Error("Display confirmation did not scroll into view");
                mock.status = liveDisplayStatus;
                find("discardDisplayEdits").trigger();
                if (find("displayPage").dirty || find("displayPage").output.scale !== 1 ||
                        find("applyDisplaySettings").visible || find("discardDisplayEdits").visible ||
                        mock.refreshes !== displayRefreshes + 3)
                    throw Error("Discard did not restore the current values locally");
                find("displayPage").update("scale",1.25);
                find("displayPage").update("scale",1);
                if (find("applyDisplaySettings").visible || find("discardDisplayEdits").visible)
                    throw Error("Returning edits to their original values left draft actions visible");
                settings.openDestination("appearance","");keys.wait(80);
                mock.status = Object.assign({}, liveDisplayStatus, {outputs: []});
                settings.openDestination("displays","");keys.wait(80);
                if (find("displayPage").draft.length || !find("retryDisplayDiscovery").visible)
                    throw Error("Returning to Monitors reused stale displays or omitted Retry");
                mock.status = liveDisplayStatus;
                if (find("retryDisplayDiscovery").visible) throw Error("Retry remained after discovery recovered");
                if(root.findItem(launcher.contentItem,"launcherClipboardButton") || launcher.search("clipboard").some(r=>r.page==="Clipboard")) throw Error("Clipboard history remains");
                const sound = find("settingsCategory-sound");
                const outputMenu = find("settingsSubcategory-sound");
                const inputMenu = find("settingsSubcategory-sound.input");
                const applicationsMenu = find("settingsSubcategory-sound.applications");
                sound.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (settings.pageId !== "sound" || !outputMenu.checked || !inputMenu.visible || !applicationsMenu.visible || find("audioViewSelector"))
                    throw Error("Sound did not open Output with all three submenu entries and no view dropdown");
                inputMenu.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (!inputMenu.checked || !find("audioViewHint")?.text.includes("microphone"))
                    throw Error("Input submenu did not show input controls");
                const mixerResult = launcher.search("app volume mixer").find(result => result.destination === "sound.applications");
                if (!mixerResult) throw Error("Mixer search result is missing");
                settings.openDestination(mixerResult.destination, mixerResult.anchor); keys.wait(80);
                if (!applicationsMenu.checked || !find("audioViewHint")?.activeFocus || !find("audioViewHint").text.includes("each app"))
                    throw Error("Mixer result did not focus Applications");
                settings.openDestination("sound","audioInput"); keys.wait(80);
                if (!inputMenu.checked || !find("audioViewHint")?.activeFocus) throw Error("Legacy microphone route did not focus Input");
                sound.forceActiveFocus(); keys.keyClick(Qt.Key_Return); keys.wait(80);
                if (!outputMenu.checked) throw Error("Returning to Sound did not open Output");
                prefs.automaticTheme=false;
                settings.openDestination("appearance","lightStartTime");keys.wait(80);
                if(!find("themeModeCombo").activeFocus || prefs.automaticTheme) throw Error("Color search changed mode or missed its parent control");
                prefs.automaticTheme=true;
                settings.openDestination("displays.night-light","nightLightTemperature");keys.wait(80);
                if(prefs.nightLight.mode!=="Off" || !find("nightLightEnabled").activeFocus) throw Error("Warmth search enabled Night Light or missed its parent control");
                settings.openDestination("appearance.wallpaper","wallpaperImagePath");keys.wait(80);
                if(find("wallpaperEnabled")) throw Error("Removed wallpaper enable toggle remains");
                if(!find("wallpaperImagePath").visible || !find("wallpaperImagePath").activeFocus) throw Error("Image search did not reveal its file editor");
                settings.revealAnchor("wallpaperParticleOptions");keys.wait(40);
                if(!find("wallpaperType").activeFocus || find("wallpaperPage").typeDraft!=="image") throw Error("Particle search changed the wallpaper type");
                find("wallpaperPage").typeDraft="particles";
                settings.revealAnchor("wallpaperParticleOptions");keys.wait(40);
                if(!find("wallpaperParticleStyle").activeFocus || !find("wallpaperParticleOptions").visible) throw Error("Particle search did not focus the disclosed style control");
                if(!wallpaperTools.enabled || wallpaperTools.hasPending) throw Error("Search queued a wallpaper change");
                settings.openDestination("privacy.lock","");keys.wait(80);
                if (settings.pageId !== "power" || !find("sessionLockDelay").activeFocus)
                    throw Error("Screen Lock did not focus its section in Power & Lock");
                for (const removed of ["sessionPolicyDetails", "existingLockDisclosure", "sessionSavePolicy", "sessionDiscardPolicy"])
                    if (find(removed)) throw Error("Removed lock editor remains: " + removed);
                if (!find("sessionLockDelay") || !find("sessionSleepDelay")) throw Error("Lock timing controls missing");
                if (settings.currentPage.cancelPending) throw Error("Screen Lock retains a configuration disclosure flow");
                settings.openDestination("notifications","notificationDnd");keys.wait(80);
                const dnd = find("notificationDnd");
                if (!dnd || !dnd.activeFocus || !find("notificationPreviews")) throw Error("Notification settings missing or not focused");
                for (const [index, minutes] of [[1, 30], [2, 60]]) {
                    const from = Date.now();
                    if (index === 1) keys.keyClick(Qt.Key_Down);
                    else dnd.activated(index);
                    if (mock.dndUntil < from + minutes * 60000 || mock.dndUntil > Date.now() + minutes * 60000
                        || dnd.displayText !== "On" || !dnd.Accessible.description.startsWith("Ends at ")) throw Error("Timed DND selection failed");
                }
                dnd.activated(3);
                if (mock.dndUntil !== -1 || dnd.currentIndex !== 3) throw Error("Indefinite DND selection failed");
                dnd.activated(0);
                if (mock.dnd || mock.dndUntil !== 0 || dnd.currentIndex !== 0) throw Error("Turning DND off failed");
                if (find("notificationApp-Test app") || find("notificationAppPreviews")) throw Error("Removed notification Applications section remains");
                settings.history=[];
                launcher.handleEscape();keys.wait(80);
                if(state.activePopover || !settingsButton.activeFocus) throw Error("Back did not restore launcher origin");
                launcher.powerService = statusPowerMock;
                const battery = root.findItem(launcher.contentItem, "statusBatteryButton");
                if (battery.visible) throw Error("Desktop fixture unexpectedly has a battery icon");
                const power = launcher.search("power profile").find(result => result.destination === "power");
                if (!power) throw Error("Power profiles are missing from launcher search");
                const powerRefreshes = statusPowerMock.refreshes;
                state.searchText = "power profile";
                keys.wait(30);
                launcher.launch(launcher.currentItems.findIndex(result => result.destination === "power"));
                keys.wait(100);
                if (state.activePopover !== "Settings" || settings.destination !== "power" ||
                        !find("powerProfile")?.visible || find("powerProfile").textAt(1) !== "Performance" || find("batteryReadings").visible || !find("sessionLockDelay")?.visible)
                    throw Error("Power settings require a battery");
                if (find("powerProfiles").title || find("powerProfile").Accessible.name !== "Power profile")
                    throw Error("Power profile did not return to its original row");
                if (find("powerRefresh") || statusPowerMock.refreshes !== powerRefreshes + 1)
                    throw Error("Opening Power did not check controls automatically");
                launcher.handleEscape(); keys.wait(80);
                launcher.card.width = 500;
                statusPowerMock.devices = [{model: "Test Battery", percentage: 72}, {model: "Test UPS", percentage: 100, ups: true}];
                keys.wait(30);
                battery.forceActiveFocus(); battery.trigger(); keys.wait(100);
                if (state.activePopover !== "Settings" || settings.destination !== "power" || settings.categoryListVisible ||
                        !find("batteryReadings")?.visible || !find("upsReadings")?.visible)
                    throw Error("Battery icon did not open Power settings");
                if (statusPowerMock.refreshes !== powerRefreshes + 2)
                    throw Error("Reopening Power from the battery icon did not check controls");
                settings.history = [];
                launcher.handleEscape(); keys.wait(80);
                if (!navigation.visible || !find("settingsCategory-power").activeFocus)
                    throw Error("Narrow Back did not return to the Power category");
                launcher.handleEscape(); keys.wait(80);
                if (state.activePopover || !battery.activeFocus) throw Error("Back did not restore the battery shortcut");
                console.log("UI_PASS SETTINGS_NAVIGATION_PASS");Qt.quit();
            } catch(e) {console.error("UI_FAIL SETTINGS_NAVIGATION_FAIL",e,e.stack);Qt.quit();}
        }
    }
}
