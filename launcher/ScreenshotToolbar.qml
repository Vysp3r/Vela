pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    required property var theme
    required property var service
    readonly property real minimumFieldWidth: theme.bodyText * 9
    readonly property bool wide: width >= 2 * minimumFieldWidth + captureStart.implicitWidth + optionsToggle.implicitWidth + 3 * spacing
    readonly property bool stacked: width < 2 * Math.max(minimumFieldWidth, captureStart.implicitWidth, optionsToggle.implicitWidth) + spacing
    readonly property real halfWidth: Math.floor((width - spacing) / 2)
    readonly property real fieldWidth: wide ? Math.floor((width - captureStart.implicitWidth - optionsToggle.implicitWidth - 3 * spacing) / 2)
        : stacked ? width : halfWidth
    signal dismissed()
    spacing: theme.tight
    Keys.onEscapePressed: event => { root.dismissed(); event.accepted = true; }
    function focusCapture() { captureArea.forceActiveFocus(); }
    Flow {
        width: parent.width
        spacing: root.spacing
        SettingsComboBox {
            id: captureArea
            objectName: "captureArea"
            width: root.fieldWidth; theme: root.theme
            model: ["Region", "Display", "Desktop", "Window"]
            Accessible.name: "Screenshot area"
            enabled: !root.service.busy || root.service.checking
            currentIndex: ["region", "output", "desktop", "window"].indexOf(root.service.mode)
            onActivated: index => root.service.mode = ["region", "output", "desktop", "window"][index]
        }
        SettingsComboBox {
            objectName: "captureDelay"
            width: root.fieldWidth; theme: root.theme
            model: ["No delay", "3 seconds", "5 seconds", "10 seconds"]
            Accessible.name: "Delay before capture or freeze"
            enabled: !root.service.busy || root.service.checking
            currentIndex: [0, 3, 5, 10].indexOf(root.service.delaySeconds)
            onActivated: index => root.service.delaySeconds = [0, 3, 5, 10][index]
        }
        StatusButton {
            id: captureStart
            objectName: "captureStart"
            width: root.wide ? implicitWidth : root.fieldWidth
            theme: root.theme
            label: "Take Screenshot"
            tooltipEnabled: false
            suggested: true
            enabled: !root.service.busy && root.service.available
            onActivated: root.service.capture()
        }
        StatusButton {
            id: optionsToggle
            objectName: "captureOptionsToggle"
            theme: root.theme
            width: root.wide ? implicitWidth : root.fieldWidth
            label: "Options"
            active: root.service.optionsExpanded
            Accessible.expandable: true
            Accessible.expanded: root.service.optionsExpanded
            tooltipEnabled: false
            enabled: root.service.preferencesReady
            onActivated: {
                forceActiveFocus();
                root.service.setOptionsExpanded(!root.service.optionsExpanded);
            }
        }
    }
    Column {
        objectName: "captureOptions"
        width: parent.width
        spacing: root.spacing
        visible: root.service.optionsExpanded
        SettingsSwitch {
            objectName: "captureCopy"
            width: parent.width; theme: root.theme
            text: "Also copy image to clipboard"
            checked: root.service.copyToClipboard
            enabled: root.service.preferencesReady && !root.service.busy
                && (root.service.copyToClipboard || !!root.service.capabilities["wl-copy"])
            onToggled: root.service.setCopyToClipboard(checked)
        }
        SettingsDescription {
            theme: root.theme
            visible: root.service.checked && !root.service.capabilities["wl-copy"]
            text: "Clipboard copying requires wl-copy. Screenshots can still be saved."
        }
        Flow {
            id: folderControls
            width: parent.width
            spacing: root.theme.tight
            readonly property bool stacked: width - saveFolder.implicitWidth - spacing < root.minimumFieldWidth
            SettingsTextField {
                id: folder
                objectName: "captureFolder"
                width: folderControls.stacked ? parent.width : parent.width - saveFolder.implicitWidth - parent.spacing
                theme: root.theme
                Accessible.name: "Screenshot folder"
                placeholderText: "Default screenshot folder"
                text: root.service.screenshotDirectory || ""
                enabled: root.service.preferencesReady && !root.service.busy
                onAccepted: root.service.setScreenshotDirectory(text)
            }
            StatusButton {
                id: saveFolder
                objectName: "captureFolderSave"
                theme: root.theme
                label: "Save Folder"
                width: folderControls.stacked ? parent.width : implicitWidth
                enabled: folder.enabled && folder.text !== root.service.screenshotDirectory
                onActivated: root.service.setScreenshotDirectory(folder.text)
            }
        }
        SettingsDescription {
            width: parent.width; theme: root.theme
            text: "Use a full folder path or mounted WebDAV address. Leave empty to use the default."
        }
    }
    SettingsDescription {
        width: parent.width; theme: root.theme
        visible: root.service.mode === "window"
        text: "Choose a visible window. Anything overlapping it will also appear in the screenshot."
    }
    SettingsDescription {
        width: parent.width; theme: root.theme
        visible: !!text
        text: !root.service.checked && root.service.checking ? "Checking screenshot tools…" : root.service.unavailableReason
    }
    SettingsDescription { width: parent.width; theme: root.theme; text: root.service.error; color: root.theme.error; visible: !!text }
    SettingsDescription { width: parent.width; theme: root.theme; text: root.service.resultText; visible: !!text }
    SettingsDescription { width: parent.width; theme: root.theme; text: root.service.savedPath; visible: !!text; wrapMode: Text.WrapAnywhere }
    StatusButton {
        theme: root.theme; label: "Refresh availability"; flat: true
        visible: !root.service.checking && (!root.service.checked || !!root.service.unavailableReason)
        enabled: !root.service.busy
        onActivated: {
            root.focusCapture();
            root.service.refresh();
        }
    }
}
