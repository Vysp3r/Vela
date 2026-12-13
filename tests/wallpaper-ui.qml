//@ pragma UseQApplication
import QtQuick
import QtQuick.Controls as Controls
import QtTest
import Quickshell
import "../launcher"
import "../services"
import ".."
ShellRoot {
    Theme { id: theme }
    WallpaperService { id: wallpaper }
    WallpaperService {
        id: stalled
        operationTimeout: 100
        backendCommand: ["sleep", "60"]
    }
    property int recoveryStage: 0
    Timer {
        interval: 100; running: true; repeat: true
        onTriggered: {
            if (stalled.busy) return;
            if (recoveryStage === 0) {
                if (!stalled.loadError || stalled.ready) throw Error("WALLPAPER_TIMEOUT_NOT_REPORTED");
                stalled.operationTimeout = 10000;
                stalled.backendCommand = [Quickshell.shellPath(".local/bin/vela-backend"), "wallpaper"];
                recoveryStage = 1;
                stalled.reload();
            } else if (recoveryStage === 1 && stalled.ready) {
                if (stalled.loadError) throw Error("WALLPAPER_RETRY_ERROR");
                stalled.backendCommand = ["sleep", "60"];
                stalled.operationTimeout = 100;
                recoveryStage = 2;
                stalled.save("*", stalled.storedEntry("*"), false);
                stalled.flush();
            } else if (recoveryStage === 2) {
                if (stalled.ready || !stalled.actionErrorText || !stalled.loadError)
                    throw Error("WALLPAPER_SAVE_TIMEOUT_NOT_REPORTED");
                stalled.backendCommand = [Quickshell.shellPath(".local/bin/vela-backend"), "wallpaper"];
                stalled.operationTimeout = 10000;
                recoveryStage = 3;
                stalled.reload();
            } else if (recoveryStage === 3 && stalled.ready) {
                recoveryStage = 4;
                stop();
            }
        }
    }
    FloatingWindow {
        TestCase { id: input; when: false; name: "WallpaperAutosave" }
        visible: true; implicitWidth: 620; implicitHeight: 900
        color: theme.window
        ParticleWallpaper { id: particles; x: -400; width: 320; height: 180; animated: false }
        Flickable {
            id: viewport
            anchors.centerIn: parent
            width: Math.min(580, parent.width - 40)
            height: parent.height - 40
            contentHeight: page.height; clip: true
            WallpaperPage {
                id: page
                width: parent.width; theme: theme; service: wallpaper
                readonly property Item overlay: Controls.Overlay.overlay
            }
        }
    }
    property real frozenPhase: 0
    Timer {
        id: checks
        interval: 300; running: true; repeat: true
        onTriggered: {
            if (!wallpaper.ready || recoveryStage !== 4) return;
            checks.stop();
            function check(value) { if (!value) throw Error("WALLPAPER_FAIL " + new Error().stack); }
            function find(item, name) {
                if (item.objectName === name) return item;
                for (const child of item.children || []) { const found = find(child, name); if (found) return found; }
                return null;
            }
            function saved() {
                input.tryVerify(() => !wallpaper.busy && !wallpaper.hasPending, 5000);
                check(!wallpaper.actionErrorText);
            }
            function checkPickerInOverlay(button, picker) {
                check(!picker.visible);
                button.trigger();
                input.tryVerify(() => picker.visible && page.overlay.children.some(item => item.visible), 1000);
                input.keyClick(Qt.Key_Escape);
                input.tryVerify(() => !picker.visible, 1000);
            }
            check(wallpaper.enabled && !wallpaper.hasPending);
            check(find(page, "wallpaperEditor").visible && !find(page, "wallpaperEnabled") && !find(page, "wallpaperApply") && !find(page, "wallpaperDiscard"));
            check(page.revealAnchor("wallpaperImagePath") === "wallpaperImagePath");
            // Queue two displays and edit the first again during its in-flight save.
            page.colorDraft = "#123456";
            page.saveCurrent();
            page.selectDisplay("DP-2");
            page.inheritDraft = false;
            page.colorDraft = "#223344";
            page.saveCurrent();
            wallpaper.flush();
            page.selectDisplay("*");
            page.modeDraft = "center";
            page.saveCurrent();
            saved();
            check(wallpaper.settings.enabled);
            check(wallpaper.entry("*").mode === "center");
            check(wallpaper.entry("*").color === "#123456");
            check(wallpaper.entry("DP-2").color === "#223344");
            page.selectDisplay("DP-2");
            check(page.colorDraft === "#223344");
            page.inheritDraft = true; page.saveCurrent(); saved();
            check(!wallpaper.settings.displays["DP-2"]);
            check(wallpaper.entry("DP-2").color === "#123456");
            page.selectDisplay("*");
            page.pathDraft = "/missing-fixture-image.png"; page.saveCurrent();
            input.tryVerify(() => wallpaper.saveFailed, 5000);
            check(find(page, "wallpaperRetry").visible && wallpaper.hasPending);
            check(wallpaper.entry("*").path === "");
            page.selectDisplay("DP-3");
            page.inheritDraft = false; page.pathDraft = ""; page.colorDraft = "#445566";
            page.saveCurrent();
            input.tryVerify(() => !wallpaper.busy && wallpaper.settings.displays["DP-3"] && wallpaper.settings.displays["DP-3"].color === "#445566", 5000);
            check(wallpaper.saveFailed && wallpaper.hasPending);
            page.selectDisplay("*");
            page.pathDraft = ""; page.saveCurrent(); saved();
            const backgroundAutosavePicker = page.resources.find(item => item.objectName === "wallpaperBackgroundColorPicker");
            checkPickerInOverlay(find(page, "wallpaperBackgroundColor"), backgroundAutosavePicker);
            backgroundAutosavePicker.selectedColor = "#345678"; backgroundAutosavePicker.accepted(); saved();
            check(wallpaper.entry("*").color === "#345678");
            const imagePicker = page.resources.find(item => item.objectName === "wallpaperImagePicker");
            checkPickerInOverlay(find(page, "wallpaperChooseImage"), imagePicker);
            imagePicker.selectedFile = Qt.resolvedUrl("fixture.png"); imagePicker.accepted(); saved();
            check(wallpaper.entry("*").path === Quickshell.shellPath("fixture.png"));
            find(page, "wallpaperImageLayout").activated(1); saved();
            check(wallpaper.entry("*").mode === "fit");
            find(page, "wallpaperClearImage").trigger(); saved();
            check(wallpaper.entry("*").path === "");
            page.revealAnchor("wallpaperImagePath");
            check(find(page, "wallpaperImagePath").visible);
            check(page.cancelPending());
            check(!find(page, "wallpaperImagePath").visible);
            wallpaper.reportImage("DP-1", true);
            check(wallpaper.imageErrorText.indexOf("background color") >= 0);
            wallpaper.reportImage("DP-1", false);
            check(wallpaper.imageErrorText === "");
            wallpaper.settings = {version:1, enabled:true, displays:{"*":{type:"particles", path:"/kept.png", color:"#123456", mode:"fill"}}};
            check(wallpaper.entry("DP-1").type === "particles");
            check(wallpaper.entry("DP-1").path === "/kept.png");
            page.refresh();
            check(page.typeDraft === "particles" && page.previewEntry.type === "particles");
            check(!find(page, "wallpaperParticleOptions").visible);
            page.revealAnchor("wallpaperParticleOptions");
            check(find(page, "wallpaperParticleOptions").visible);
            check(page.cancelPending());
            check(!find(page, "wallpaperParticleOptions").visible);
            let backgroundPicker = page.resources.find(item => item.objectName === "wallpaperBackgroundColorPicker");
            check(!!backgroundPicker);
            backgroundPicker.open();
            backgroundPicker.selectedColor = "#ff8822";
            backgroundPicker.reject();
            check(page.colorDraft === "#123456");
            backgroundPicker.open();
            backgroundPicker.selectedColor = "#ff8822";
            backgroundPicker.accept();
            check(page.colorDraft === "#ff8822");
            check(particles.particleCount === 48 && !particles.running && particles.phase === 0);
            particles.options = {density:"dense", speed:"slow", color:"warm"};
            check(particles.particleCount === 96 && particles.speed === 0.5);
            page.densityDraft = "sparse"; page.speedDraft = "fast"; page.particleColorDraft = "#12abef";
            check(page.previewEntry.particles.density === "sparse" && page.previewEntry.particles.speed === "fast");
            page.shapeDraft = "diamond";
            check(page.previewEntry.particles.shape === "diamond");
            let colorPicker = null;
            for (let i = 0; i < page.resources.length; ++i)
                if (page.resources[i].objectName === "particleColorPicker") colorPicker = page.resources[i];
            check(colorPicker !== null);
            colorPicker.selectedColor = page.particleColorDraft;
            colorPicker.open();
            colorPicker.selectedColor = "#ff8822";
            colorPicker.reject();
            check(page.particleColorDraft === "#12abef");
            colorPicker.open();
            colorPicker.selectedColor = "#8855cc";
            colorPicker.accept();
            check(page.particleColorDraft === "#8855cc");
            page.particleColorDraft = "#12abef";
            particles.options = page.particleOptionsDraft;
            check(particles.particleColor.toString() === "#12abef");
            check(!particles.starry && page.styleDraft === "drift");
            find(page, "wallpaperParticleStyle").activated(1);
            page.selectDisplay("DP-1");
            page.selectDisplay("*");
            check(page.styleDraft === "starry" && page.previewEntry.particles.style === "starry");
            particles.options = page.particleOptionsDraft;
            check(particles.starry);
            const star = particles.children.find(child => child.index === 0);
            check(!!star);
            const otherStar = particles.children.find(child => child.index === 1);
            check(!!otherStar && otherStar.direction !== star.direction);
            const otherX = otherStar.x, otherY = otherStar.y;
            const starX = star.x, starY = star.y, starOpacity = star.opacity;
            particles.phase = 4;
            check(star.x !== starX && star.y !== starY && star.opacity !== starOpacity);
            // Different motion vectors, not a shared translation of the field.
            check(Math.abs((star.x - starX) * (otherStar.y - otherY)
                           - (star.y - starY) * (otherStar.x - otherX)) > 0.001);
            check(star.radius === star.width / 2 && star.rotation === 0);
            particles.phase = 0;
            page.densityDraft = "dense"; page.speedDraft = "slow"; page.particleColorDraft = "#c0c0c0";
            particles.animated = true;
            check(particles.running);
            particles.visible = false;
            check(!particles.running);
            particles.visible = true;
            particles.width = 0;
            check(!particles.running);
            particles.width = 320;
            check(particles.running);
            checks.stop();
            // Render the expanded editor after state assertions, without saving.
            page.pathDraft = "";
            page.saveCurrent(); saved();
            page.particleDetailsExpanded = true;
            settle.start();
        }
    }
    Timer {
        id: settle; interval: 300
        onTriggered: {
            if (particles.phase <= 0) throw Error("PARTICLES_NOT_ANIMATING");
            particles.animated = false;
            if (particles.running) throw Error("PARTICLES_NOT_PAUSED");
            frozenPhase = particles.phase;
            viewport.contentY = 0;
            capture.start();
        }
    }
    Timer {
        id: capture; interval: 300
        onTriggered: {
            if (particles.phase !== frozenPhase) throw Error("PARTICLES_MOVED_WHILE_PAUSED");
            viewport.grabToImage(result => {
                if (!result.saveToFile("/tmp/vela-wallpaper-particles.png")) throw Error("WALLPAPER_CAPTURE_FAIL");
                viewport.contentY = Math.max(0, viewport.contentHeight - viewport.height); optionsCapture.start();
            });
        }
    }
    Timer {
        id: optionsCapture; interval: 200
        onTriggered: viewport.grabToImage(result => {
            if (!result.saveToFile("/tmp/vela-wallpaper-particle-options.png")) throw Error("WALLPAPER_CAPTURE_FAIL");
            console.log("WALLPAPER_UI_PASS"); Qt.quit();
        })
    }

}
