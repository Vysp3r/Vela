pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import QtQuick.Dialogs
import ".."

Column {
    id: root
    objectName: "wallpaperPage"
    readonly property string uiStateKey: "WallpaperPage"
    readonly property var uiStateFields: ["selected", "particleDetailsExpanded", "imageDetailsExpanded"]
    readonly property bool retainUi: service.busy || picker.visible || particleColorPicker.visible || backgroundColorPicker.visible
    required property var theme
    required property var service
    spacing: theme.normal
    property string selected: "*"
    property string styleDraft: "drift"
    property string shapeDraft: "circle"
    property string densityDraft: "normal"
    property string speedDraft: "normal"
    property string particleColorDraft: "#aab8cc"
    readonly property var particleOptionsDraft: ({style: styleDraft, shape: shapeDraft, density: densityDraft, speed: speedDraft, color: particleColorDraft})
    property string typeDraft: "image"
    property string pathDraft: ""
    property string colorDraft: "#000000"
    property string modeDraft: "fill"
    property bool inheritDraft: false
    property bool particleDetailsExpanded: false
    property bool imageDetailsExpanded: false
    function saveCurrent() {
        service.save(selected, {type: typeDraft, particles: particleOptionsDraft,
            path: pathDraft, color: colorDraft, mode: modeDraft}, inheritDraft);
    }
    function storedDraft(name) {
        const entry = service.storedEntry(name);
        const particles = entry.particles || {};
        return {
            typeDraft: entry.type || "image", styleDraft: particles.style || "drift",
            shapeDraft: particles.shape || "circle", densityDraft: particles.density || "normal",
            speedDraft: particles.speed || "normal",
            particleColorDraft: ({cool: "#aab8cc", white: "#c0c0c0", warm: "#ccb89a"})[particles.color] || particles.color || "#aab8cc",
            pathDraft: entry.path, colorDraft: entry.color, modeDraft: entry.mode,
            inheritDraft: service.inherits(name)
        };
    }
    function revealAnchor(anchor) {
        if (inheritDraft && anchor) return "wallpaperInherit";
        if (anchor === "wallpaperImagePath") {
            if (previewEntry.type === "particles") return "wallpaperType";
            imageDetailsExpanded = true;
        }
        if (anchor === "wallpaperParticleOptions") {
            if (previewEntry.type !== "particles") return "wallpaperType";
            particleDetailsExpanded = true;
            return "wallpaperParticleStyle";
        }
        return anchor;
    }
    function cancelPending() {
        if (particleDetailsExpanded && particleDisclosure.visible) {
            particleDetailsExpanded = false;
            particleDisclosure.forceActiveFocus();
            return true;
        }
        if (imageDetailsExpanded && imageDisclosure.visible) {
            imageDetailsExpanded = false;
            imageDisclosure.forceActiveFocus();
            return true;
        }
        return false;
    }
    readonly property var previewEntry: inheritDraft ? service.storedEntry("*") : ({type: typeDraft, particles: particleOptionsDraft, path: pathDraft, color: colorDraft, mode: modeDraft})
    readonly property var displayNames: ["*"].concat(Quickshell.screens.map(s => s.name)).concat(Object.keys(service.settings.displays).filter(n => n !== "*" && !Quickshell.screens.some(s => s.name === n)))
    readonly property var displayFields: ["typeDraft", "styleDraft", "shapeDraft", "densityDraft", "speedDraft", "particleColorDraft", "pathDraft", "colorDraft", "modeDraft", "inheritDraft"]
    function selectDisplay(name) { selected = name; loadDisplay(); }
    function loadDisplay() {
        const draft = storedDraft(selected);
        for (const field of displayFields) root[field] = draft[field];
    }
    function refresh() { loadDisplay(); }
    Component.onCompleted: refresh()
    Connections { target: root.service; function onSettingsChanged() { root.refresh(); } }
    SettingsDescription { theme: root.theme; visible: !!root.service.loadError; text: root.service.loadError; color: root.theme.error }
    StatusButton {
        theme: root.theme
        visible: !!root.service.loadError
        enabled: !root.service.busy
        width: parent.width
        label: "Retry loading"
        onActivated: root.service.reload()
    }
    // Put the pickers in the launcher overlay. A separate window can sit behind
    // the launcher's layer-shell surface and never receive input.
    ColorDialog {
        id: particleColorPicker
        objectName: "particleColorPicker"
        title: "Choose particle color"
        options: ColorDialog.DontUseNativeDialog
        popupType: Controls.Popup.Item
        onAccepted: { root.particleColorDraft = selectedColor.toString(); root.saveCurrent(); }
    }
    ColorDialog {
        id: backgroundColorPicker
        objectName: "wallpaperBackgroundColorPicker"
        title: "Choose background color"
        options: ColorDialog.DontUseNativeDialog
        popupType: Controls.Popup.Item
        onAccepted: { root.colorDraft = selectedColor.toString(); root.saveCurrent(); }
    }
    FileDialog {
        id: picker
        objectName: "wallpaperImagePicker"
        title: "Choose a wallpaper"
        options: FileDialog.DontUseNativeDialog
        popupType: Controls.Popup.Item
        nameFilters: ["Images (*.png *.jpg *.jpeg *.webp *.bmp *.avif)"]
        onAccepted: {
            const uri = selectedFile.toString();
            if (!uri.startsWith("file:///")) return;
            const path = decodeURIComponent(uri.substring(7));
            root.pathDraft = path;
            root.saveCurrent();
        }
    }
    SettingsGroup {
        objectName: "wallpaperEditor"
        enabled: root.service.ready
        theme: root.theme; title: ""
        SettingsRow {
            theme: root.theme; title: "Display"
            SettingsComboBox {
                theme: root.theme; width: parent.width
                model: root.displayNames.map(n => n === "*" ? "All displays (default)" : n)
                currentIndex: root.displayNames.indexOf(root.selected)
                Accessible.name: "Wallpaper display"
                onActivated: index => root.selectDisplay(root.displayNames[index])
            }
        }
        SettingsSwitch { objectName: "wallpaperInherit"; theme: root.theme; width: parent.width; visible: root.selected !== "*"; text: "Use the default wallpaper"; checked: root.inheritDraft; onToggled: { root.inheritDraft = checked; root.saveCurrent(); } }
        SettingsRow {
            theme: root.theme; title: "Wallpaper type"
            SettingsComboBox {
                theme: root.theme; width: parent.width; enabled: !root.inheritDraft
                model: ["Image or solid color", "Particles"]
                currentIndex: root.typeDraft === "particles" ? 1 : 0
                objectName: "wallpaperType"
                Accessible.name: "Wallpaper type"
                onActivated: index => { root.typeDraft = index === 1 ? "particles" : "image"; root.saveCurrent(); }
            }
        }
        SettingsDescription {
            theme: root.theme; visible: root.previewEntry.type === "particles" && root.theme.reducedMotion
            text: "Animation is paused while Reduce Motion is enabled."
        }
        Rectangle {
            width: parent.width; height: Math.min(width * 9 / 16, 160 * root.theme.uiScale)
            color: /^#[0-9a-fA-F]{6}$/.test(root.previewEntry.color) ? root.previewEntry.color : "#000000"
            radius: root.theme.cardRadius
            clip: true
            Loader {
                anchors.fill: parent
                active: root.previewEntry.type === "particles"
                sourceComponent: ParticleWallpaper { options: root.previewEntry.particles || ({}); animated: !root.theme.reducedMotion }
            }
            Image {
                id: preview
                objectName: "wallpaperImagePreview"
                cache: false
                anchors.fill: parent
                source: root.previewEntry.type === "particles" ? "" : root.service.source(root.previewEntry.path)
                asynchronous: true; autoTransform: true
                sourceSize.width: parent.width
                fillMode: root.previewEntry.mode === "fit" ? Image.PreserveAspectFit : root.previewEntry.mode === "stretch" ? Image.Stretch : root.previewEntry.mode === "center" ? Image.Pad : Image.PreserveAspectCrop
            }
        }
        SettingsLinkRow {
            id: particleDisclosure
            objectName: "wallpaperParticleDisclosure"
            theme: root.theme; title: "Particle options"
            visible: root.previewEntry.type === "particles"
            expanded: root.particleDetailsExpanded
            onActivated: root.particleDetailsExpanded = !root.particleDetailsExpanded
        }
        Column {
            objectName: "wallpaperParticleOptions"
            width: parent.width; spacing: root.theme.normal
            visible: root.previewEntry.type === "particles" && root.particleDetailsExpanded
            enabled: !root.inheritDraft
            SettingsDescription { theme: root.theme; text: "Particle style" }
            SettingsComboBox {
                theme: root.theme; width: parent.width
                model: ["Drifting", "Starry night"]
                currentIndex: root.styleDraft === "starry" ? 1 : 0
                objectName: "wallpaperParticleStyle"
                Accessible.name: "Particle style"
                onActivated: index => { root.styleDraft = index === 1 ? "starry" : "drift"; root.saveCurrent(); }
            }
            SettingsDescription { theme: root.theme; visible: root.styleDraft !== "starry"; text: "Particle shape" }
            SettingsComboBox {
                theme: root.theme; width: parent.width
                visible: root.styleDraft !== "starry"
                model: ["Circle", "Square", "Diamond"]
                currentIndex: ["circle", "square", "diamond"].indexOf(root.shapeDraft)
                Accessible.name: "Particle shape"
                onActivated: index => { root.shapeDraft = ["circle", "square", "diamond"][index]; root.saveCurrent(); }
            }
            SettingsDescription { theme: root.theme; text: "Density" }
            SettingsComboBox {
                theme: root.theme; width: parent.width
                model: ["Sparse (24)", "Balanced (48)", "Dense (96)"]
                currentIndex: ["sparse", "normal", "dense"].indexOf(root.densityDraft)
                Accessible.name: "Particle density"
                onActivated: index => { root.densityDraft = ["sparse", "normal", "dense"][index]; root.saveCurrent(); }
            }
            SettingsDescription { theme: root.theme; text: root.styleDraft === "starry" ? "Animation speed" : "Drift speed" }
            SettingsComboBox {
                theme: root.theme; width: parent.width
                model: ["Slow", "Normal", "Fast"]
                currentIndex: ["slow", "normal", "fast"].indexOf(root.speedDraft)
                Accessible.name: root.styleDraft === "starry" ? "Star animation speed" : "Particle drift speed"
                onActivated: index => { root.speedDraft = ["slow", "normal", "fast"][index]; root.saveCurrent(); }
            }
            SettingsDescription { theme: root.theme; text: "Particle color" }
            Row {
                width: parent.width; spacing: root.theme.normal
                Rectangle {
                    width: root.theme.controlHeight; height: width
                    radius: root.theme.cardRadius
                    color: root.particleColorDraft
                    border.width: 1; border.color: root.theme.border
                }
                StatusButton {
                    theme: root.theme; width: parent.width - root.theme.controlHeight - parent.spacing
                    label: "Choose color… (" + root.particleColorDraft.toUpperCase() + ")"
                    onActivated: {
                        particleColorPicker.selectedColor = root.particleColorDraft;
                        particleColorPicker.open();
                    }
                }
            }
        }
        SettingsDescription { theme: root.theme; visible: preview.status === Image.Error; text: "This image cannot be loaded. Choose another image or use a solid color."; color: root.theme.error }
        SettingsDescription { theme: root.theme; visible: root.previewEntry.type !== "particles"; text: root.previewEntry.path ? root.previewEntry.path.split("/").pop() : "Solid color" }
        Row {
            width: parent.width; spacing: root.theme.normal
            visible: root.previewEntry.type !== "particles"
            enabled: !root.inheritDraft
            StatusButton {
                objectName: "wallpaperChooseImage"
                theme: root.theme; width: (parent.width - parent.spacing) / 2
                label: "Choose image…"
                onActivated: picker.open()
            }
            StatusButton {
                objectName: "wallpaperClearImage"
                theme: root.theme; width: (parent.width - parent.spacing) / 2
                label: "Use solid color"; enabled: !!root.pathDraft
                onActivated: { root.pathDraft = ""; root.saveCurrent(); }
            }
        }
        SettingsRow {
            theme: root.theme; title: "Background color"
            visible: root.previewEntry.type !== "particles"
            StatusButton {
                objectName: "wallpaperBackgroundColor"
                theme: root.theme; width: parent.width; enabled: !root.inheritDraft
                label: "Choose color…"
                onActivated: {
                    backgroundColorPicker.selectedColor = root.colorDraft;
                    backgroundColorPicker.open();
                }
            }
        }
        SettingsRow {
            theme: root.theme; title: "Image layout"
            visible: root.previewEntry.type !== "particles" && !!root.previewEntry.path
            SettingsComboBox {
                objectName: "wallpaperImageLayout"
                theme: root.theme; width: parent.width; enabled: !root.inheritDraft
                model: ["Fill", "Fit", "Stretch", "Center"]
                currentIndex: ["fill", "fit", "stretch", "center"].indexOf(root.modeDraft)
                Accessible.name: "Wallpaper image layout"
                onActivated: index => { root.modeDraft = ["fill", "fit", "stretch", "center"][index]; root.saveCurrent(); }
            }
        }
        SettingsLinkRow {
            id: imageDisclosure
            objectName: "wallpaperImageDisclosure"
            theme: root.theme; title: "Image file details"
            visible: root.previewEntry.type !== "particles"
            expanded: root.imageDetailsExpanded
            onActivated: root.imageDetailsExpanded = !root.imageDetailsExpanded
        }
        SettingsTextField {
            objectName: "wallpaperImagePath"
            theme: root.theme; width: parent.width
            visible: root.previewEntry.type !== "particles" && root.imageDetailsExpanded
            enabled: !root.inheritDraft; text: root.pathDraft
            placeholderText: "Absolute image path"; Accessible.name: "Wallpaper image path"
            onTextEdited: root.pathDraft = text
            onEditingFinished: if (text !== root.service.storedEntry(root.selected).path) root.saveCurrent()
        }
        SettingsDescription { theme: root.theme; visible: !!root.service.imageErrorText; text: root.service.imageErrorText; color: root.theme.error }
    }
    SettingsDescription { theme: root.theme; visible: !!root.service.actionErrorText; text: root.service.actionErrorText; color: root.theme.error }
    StatusButton {
        objectName: "wallpaperRetry"
        theme: root.theme; label: "Retry saving"
        visible: root.service.saveFailed && root.service.ready
        enabled: !root.service.busy
        onActivated: root.service.retrySave()
    }
}
