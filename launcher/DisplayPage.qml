pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Item {
    id: root
    readonly property string uiStateKey: "DisplayPage"
    readonly property var uiStateFields: ["dirty", "draft", "selected"]
    // Clean pages reopen from the current service snapshot.
    readonly property var uiStateDefaults: dirty ? ({}) : ({draft: draft})
    readonly property bool retainUi: displayService.busy || pending
    objectName: "displayPage"
    property var preferences: null
    property var night: null
    property var brightness: null
    property var integrations: null
    property var appState: null
    property bool embedded: false
    required property var theme
    required property var displayService
    required property real viewportHeight
    // Settings owns scrolling in embedded mode, including the editor footer.
    implicitHeight: embedded
        ? content.implicitHeight + footerSpace
            + (pending ? confirmation.implicitHeight + theme.normal : 0)
        : viewportHeight
    property var draft: []
    property int selected: 0
    onSelectedChanged: if (selected >= draft.length && selected > 0) selected = Math.max(0, draft.length - 1)
    property bool dirty: false
    readonly property var output: draft[selected] || null
    readonly property bool hdrSelected: !!output && output.cm.startsWith("hdr")
    readonly property var liveOutputs: displayService.status.outputs || []
    readonly property var liveOutput: output ? liveOutputs.find(m => m.name === output.name) : null
    readonly property var capabilities: liveOutput && liveOutput.capabilities ? liveOutput.capabilities : ({})
    readonly property var recommendations: liveOutput && liveOutput.recommendations ? liveOutput.recommendations : ({colorMode: "srgb", vrr: 0})
    readonly property bool pending: !!displayService.status.settingsPending
    readonly property bool showDraftActions: dirty && !pending
    readonly property bool showComfortShortcut: !embedded && !!appState
    readonly property bool noDisplays: liveOutputs.length === 0
    readonly property bool refreshing: !!displayService.refreshing
    readonly property bool showDiscoveryRetry: !pending && (!!displayService.discoveryError || (noDisplays && !refreshing))
    readonly property string displayError: displayService.lastError || displayService.status.settingsError || ""
    readonly property real footerSpace: footer.visible ? footer.implicitHeight + theme.normal : 0
    readonly property var resolutions: output ? [...new Set(output.modes.map(m => m.split("@")[0]))] : []
    readonly property string resolution: output ? output.mode.split("@")[0] : ""
    readonly property var rates: output ? output.modes.filter(m => m.split("@")[0] === resolution).map(m => m.split("@")[1]).sort((a, b) => Number(a) - Number(b)) : []
    function reset() {
        draft = JSON.parse(JSON.stringify(liveOutputs));
        selected = Math.min(selected, Math.max(0, draft.length - 1));
        dirty = false;
    }
    function update(key, value) {
        if (!output || (key === "bitdepth" && hdrSelected && value !== 10)) return;
        const needsHdrDepth = key === "cm" && value.startsWith("hdr") && output.bitdepth !== 10;
        if (output[key] === value && !needsHdrDepth) return;
        const copy = JSON.parse(JSON.stringify(draft));
        copy[selected][key] = value;
        if (needsHdrDepth) copy[selected].bitdepth = 10;
        stage(copy);
    }
    function moveOutput(index, x, y) {
        if (displayService.busy || pending || !draft[index] || !draft[index].enabled) return;
        x = Math.round(x); y = Math.round(y);
        if (draft[index].x === x && draft[index].y === y) return;
        const copy = JSON.parse(JSON.stringify(draft));
        copy[index].x = x; copy[index].y = y;
        selected = index;
        stage(copy);
    }
    function stage(outputs) {
        draft = outputs;
        dirty = JSON.stringify(outputs) !== JSON.stringify(liveOutputs);
    }
    Component.onCompleted: {
        reset();
        if (!embedded) displayService.refresh();
    }
    Connections {
        target: root.displayService
        function onStatusChanged() { if (!root.dirty) root.reset(); }
    }
    Item {
        id: body
        anchors.fill: parent
    Column {
        id: confirmation
        objectName: "displayConfirmation"
        anchors { top: parent.top; left: parent.left; right: parent.right }
        spacing: root.theme.tight
        visible: root.pending
        Text {
            width: parent.width
            text: "Keep this display setup? Changes revert automatically after 35 seconds."
            wrapMode: Text.Wrap; color: root.theme.text
            font.family: root.theme.fontFamily; font.pixelSize: root.theme.bodyText
        }
        Row {
            width: parent.width; spacing: root.theme.tight
            StatusButton {
                objectName: "keepDisplaySettings"
                width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Keep changes"
                enabled: !root.displayService.busy
                onActivated: {
                    root.displayService.confirmSettings();
                    root.dirty = false;
                }
            }
            StatusButton {
                objectName: "revertDisplaySettings"
                width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Revert"
                enabled: !root.displayService.busy
                onActivated: {
                    root.displayService.revertSettings();
                    root.dirty = false;
                }
            }
        }
    }
    Flickable {
        id: list
        objectName: "displaySettingsList"
        anchors { top: root.pending ? confirmation.bottom : parent.top; topMargin: root.pending ? root.theme.normal : 0; bottom: parent.bottom; bottomMargin: root.footerSpace; left: parent.left; right: parent.right }
        clip: true; contentHeight: content.implicitHeight; boundsBehavior: Flickable.StopAtBounds
        interactive: !root.embedded
        ScrollBar.vertical: ShellScrollBar {
            theme: root.theme
            policy: root.embedded ? ScrollBar.AlwaysOff : ScrollBar.AsNeeded
        }
        Column {
            id: content
            width: Math.min(root.theme.displayContentWidth, list.width - (!root.embedded && list.contentHeight > list.height ? root.theme.normal : 0))
            x: (list.width - width) / 2
            spacing: root.theme.normal
            enabled: !root.displayService.busy && !root.pending
            Column {
                id: overview
                width: parent.width
                visible: !root.pending && root.draft.length > 0
                enabled: !root.displayService.busy
                spacing: root.theme.tight
                DisplayOverview {
                    objectName: "displayOverview"
                    // Spend spare height on the preview before making settings scroll.
                    height: Math.min(root.theme.displayOverviewHeight,
                        Math.max(root.theme.displayOverviewMinimumHeight,
                            (root.embedded ? root.viewportHeight - footer.implicitHeight - root.theme.normal : list.height)
                            - displaySettings.implicitHeight - arrangementHint.implicitHeight
                            - displaySelector.height - 2 * overview.spacing - content.spacing))
                    width: parent.width; theme: root.theme; outputs: root.draft; selected: root.selected
                    onSelectedOutput: index => root.selected = index
                    onMovedOutput: (index, x, y) => root.moveOutput(index, x, y)
                }
                LabelText { id: arrangementHint; text: "Drag to arrange · Arrow keys to move · Shift for fine adjustments"; font.pixelSize: root.theme.smallText }
                Row {
                    width: parent.width
                    spacing: root.theme.normal
                    SettingsComboBox {
                        id: displaySelector
                        objectName: "displaySelector"
                        width: parent.width - identifyButton.width - parent.spacing; theme: root.theme
                        model: root.draft.map((m, i) => "Display " + (i + 1) + (m.model ? " · " + m.model : "") + (m.enabled ? "" : " · Off"))
                        currentIndex: root.selected; Accessible.name: "Selected display"
                        onActivated: index => root.selected = index
                        ToolTip.visible: hovered
                        ToolTip.delay: 500
                        ToolTip.text: root.output ? root.output.name : ""
                    }
                    StatusButton {
                        id: identifyButton
                        objectName: "identifyDisplays"
                        width: Math.min(parent.width * 0.42, 180 * root.theme.uiScale)
                        theme: root.theme
                        label: root.displayService.identifying ? "Showing display labels…" : "Identify displays"
                        enabled: root.draft.length > 0
                        onActivated: root.displayService.identify(root.draft)
                    }
                }
            }
            Column {
                id: displaySettings
                width: parent.width; spacing: root.theme.normal
                LabelText {
                    visible: root.noDisplays && !root.pending
                    text: root.refreshing ? "Checking for displays…" : "No displays detected."
                }
                Column {
                    width: parent.width; spacing: root.theme.normal; visible: !!root.output
                    Rectangle {
                        width: parent.width
                        height: basicSettings.implicitHeight
                        color: root.theme.border; radius: root.theme.cardRadius; clip: true
                        SettingsRowGroup {
                            id: basicSettings
                            theme: root.theme
                            SettingsCardRow {
                                theme: root.theme
                                title: "Enable this display"
                                SettingsSwitch {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme; text: ""
                                    Accessible.name: "Enable this display"
                                    checked: root.output ? root.output.enabled : false
                                    onToggled: root.update("enabled", checked)
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Resolution"
                                SettingsComboBox {
                                    objectName: "displayResolution"
                                    recommendedIndex: root.resolutions.indexOf(root.recommendations.resolution || "")
                                    recommendationReason: "The monitor reports this as its native/preferred resolution."
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme; model: root.resolutions
                                    currentIndex: root.resolutions.indexOf(root.resolution); Accessible.name: "Resolution"
                                    onActivated: index => root.update("mode", root.output.modes.find(m => m.split("@")[0] === root.resolutions[index]))
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Refresh rate"
                                SettingsComboBox {
                                    objectName: "displayRefreshRate"
                                    recommendedIndex: root.rates.length - 1
                                    recommendationReason: "The highest advertised refresh rate for the selected resolution."
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme; model: root.rates.map(r => r + " Hz")
                                    currentIndex: root.output ? root.rates.indexOf(root.output.mode.split("@")[1]) : -1
                                    Accessible.name: "Refresh rate"
                                    onActivated: index => root.update("mode", root.resolution + "@" + root.rates[index])
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Color / HDR"
                                subtitle: root.capabilities.hdr === true ? "HDR supported on this connection" : root.capabilities.hdr === false ? "HDR not supported on this connection" : "HDR support could not be determined"
                                SettingsComboBox {
                                    objectName: "displayColorMode"
                                    readonly property string liveAutomaticMode: root.liveOutput && root.liveOutput.cm === "auto" && root.output && root.output.bitdepth === root.liveOutput.bitdepth
                                        ? ({srgb: "sRGB", wide: "Wide gamut", hdr: "HDR", hdredid: "HDR · EDID"})[root.liveOutput.resolvedColorMode] || "" : ""
                                    readonly property string automaticMode: liveAutomaticMode || (!root.output || root.output.bitdepth === 8 ? "sRGB"
                                        : root.capabilities.wideColor === true ? "Wide gamut" : root.capabilities.wideColor === false ? "sRGB" : "Unknown")
                                    displayText: root.output && root.output.cm === "auto" ? "Automatic color (" + automaticMode + ")" : currentText
                                    recommendedIndex: values.indexOf(allowed.includes(root.recommendations.colorMode) ? root.recommendations.colorMode : "srgb")
                                    recommendationReason: allowed.includes("auto") ? "Hyprland recommends Automatic: sRGB at 8-bit, or wide color at 10-bit when supported. Automatic HDR switching is configured separately." : "Automatic is unavailable; use standard sRGB color."
                                    readonly property var descriptions: ["Use the standard sRGB color space for SDR content.", "Use sRGB at 8-bit, or wide color at 10-bit when supported. Automatic HDR switching is a separate compositor setting.", "Use high dynamic range output. Requires display and driver support; selects 10-bit color.", "Use HDR with color information reported by the display. Selects 10-bit color.", "Use wide-gamut SDR output.", "Use the color primaries reported by the display.", "Use the DCI-P3 color space.", "Use the Display P3 color space.", "Use the Adobe RGB color space."]
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme
                                    readonly property var allValues: ["srgb", "auto", "hdr", "hdredid", "wide", "edid", "dcip3", "dp3", "adobe"]
                                    readonly property var labels: ["SDR · sRGB", "Automatic color", "HDR", "HDR · EDID", "Wide gamut", "EDID", "DCI-P3", "Display P3", "Adobe RGB"]
                                    readonly property var allowed: root.liveOutput ? root.liveOutput.supportedColorModes || ["srgb", "auto"] : ["srgb", "auto"]
                                    readonly property var values: root.output && !allowed.includes(root.output.cm) ? allowed.concat([root.output.cm]) : allowed
                                    model: values.map(v => (labels[allValues.indexOf(v)] || v) + (allowed.includes(v) ? "" : " · current"))
                                    optionDescriptions: values.map(v => allowed.includes(v) ? descriptions[allValues.indexOf(v)] : "Existing setting; this mode is not advertised for this connection.")
                                    currentIndex: root.output ? values.indexOf(root.output.cm) : 0
                                    Accessible.name: "Color mode and HDR"
                                    onActivated: index => root.update("cm", values[index])
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Color depth"
                                subtitle: root.hdrSelected ? "Locked to 10-bit for HDR" : "Selecting HDR sets 10-bit output"
                                SettingsComboBox {
                                    objectName: "displayColorDepth"
                                    enabled: !root.hdrSelected
                                    recommendedIndex: root.hdrSelected ? 1 : 0
                                    recommendationReason: recommendedIndex === 1 ? "Use 10-bit output with HDR." : "8-bit output is a conservative starting point for SDR."
                                    optionDescriptions: ["Use 8 bits per color channel.", "Use 10 bits per color channel for finer gradients. Requires display and driver support."]
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme; model: ["8-bit color", "10-bit color"]
                                    currentIndex: root.output && root.output.bitdepth === 10 ? 1 : 0
                                    Accessible.name: "Color depth"
                                    Accessible.description: root.hdrSelected ? "Locked to 10-bit while HDR is selected" : "Choose the output color depth"
                                    onActivated: index => { if (enabled) root.update("bitdepth", index === 1 ? 10 : 8); }
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Scale"
                                subtitle: "Text and interface size · 1 = 100%"
                                SettingsTextField {
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme; text: root.output ? String(root.output.scale) : "1"
                                    Accessible.name: "Display scale, 0.5 to 4"
                                    validator: DoubleValidator { bottom: 0.5; top: 4; locale: "C"; notation: DoubleValidator.StandardNotation }
                                    onEditingFinished: root.update("scale", Number(text))
                                    onActiveFocusChanged: { if (!activeFocus && !acceptableInput && root.output) text = String(root.output.scale); }
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Orientation"
                                SettingsComboBox {
                                    objectName: "displayOrientation"
                                    optionDescriptions: ["Use the display’s normal orientation.", "Rotate the output by 90 degrees.", "Turn the output upside down.", "Rotate the output by 270 degrees.", "Flip the output horizontally.", "Flip horizontally, then rotate 90 degrees.", "Flip horizontally, then rotate 180 degrees.", "Flip horizontally, then rotate 270 degrees."]
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme
                                    model: ["Normal", "Rotate 90°", "Rotate 180°", "Rotate 270°", "Flipped", "Flipped 90°", "Flipped 180°", "Flipped 270°"]
                                    currentIndex: root.output ? root.output.transform : 0
                                    Accessible.name: "Selected display orientation"
                                    onActivated: index => root.update("transform", index)
                                }
                            }
                            SettingsCardRow {
                                theme: root.theme
                                title: "Variable refresh rate"
                                visible: root.capabilities.vrr === true || (!!root.output && root.output.vrr > 0)
                                subtitle: root.capabilities.vrr === true ? "Reduce screen tearing" : root.capabilities.vrr === false ? "Not supported · existing setting" : "Support unknown · existing setting"
                                SettingsComboBox {
                                    objectName: "displayVrr"
                                    recommendedIndex: allowed.includes(root.recommendations.vrr) ? values.indexOf(root.recommendations.vrr) : values.indexOf(0)
                                    recommendationReason: root.recommendations.vrr === 2 ? "Enable VRR for fullscreen apps without relying on game/video content-type tagging." : "Use fixed refresh when VRR support is not confirmed."
                                    readonly property var descriptions: ["Use the compositor’s default variable refresh rate policy.", "Keep a fixed refresh rate.", "Allow variable refresh rate whenever supported.", "Enable VRR for any fullscreen app, regardless of its reported content type.", "Enable VRR only for fullscreen windows identified as game or video content. Untagged games do not qualify."]
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: parent.width; theme: root.theme
                                    readonly property var allowed: root.liveOutput ? root.liveOutput.supportedVrrModes || [-1, 0] : [-1, 0]
                                    readonly property var values: root.output && !allowed.includes(root.output.vrr) ? allowed.concat([root.output.vrr]) : allowed
                                    readonly property var labels: ["System default", "Off", "On", "Fullscreen only", "Fullscreen games / video"]
                                    model: values.map(v => labels[v + 1] + (allowed.includes(v) ? "" : " · current"))
                                    optionDescriptions: values.map(v => allowed.includes(v) ? descriptions[v + 1] : "Existing setting; support is not confirmed for this connection.")
                                    currentIndex: root.output ? values.indexOf(root.output.vrr) : 0
                                    Accessible.name: "Variable refresh rate"
                                    onActivated: index => root.update("vrr", values[index])
                                }
                            }
                        }
                    }

                }
            }
        }
    }
    Column {
        id: footer
        anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
        width: content.width
        spacing: root.theme.tight
        visible: root.showDraftActions || root.showComfortShortcut || root.showDiscoveryRetry || !!root.displayError
        Rectangle {
            width: parent.width; height: 1
            color: root.theme.border
        }
        LabelText {
            visible: root.showDraftActions
            text: "Changes not applied · Apply to try this setup."
            font.pixelSize: root.theme.smallText
        }
        LabelText {
            width: parent.width; visible: !!text
            text: root.displayError
            color: root.theme.error; font.pixelSize: root.theme.smallText
        }
        StatusButton {
            objectName: "retryDisplayDiscovery"
            width: parent.width; theme: root.theme
            visible: root.showDiscoveryRetry
            label: root.refreshing ? "Checking for displays…" : "Retry"
            enabled: !root.refreshing && !root.displayService.busy
            onActivated: root.displayService.refresh()
        }
        Row {
            id: footerActions
            width: parent.width; spacing: root.theme.tight
            visible: root.showComfortShortcut || root.showDraftActions
            readonly property int buttonCount: (root.showComfortShortcut ? 1 : 0) + (root.showDraftActions ? 2 : 0)
            readonly property real buttonWidth: buttonCount > 0 ? (width - spacing * (buttonCount - 1)) / buttonCount : 0
            StatusButton {
                id: comfortShortcut
                objectName: "displayComfortShortcut"
                width: footerActions.buttonWidth; theme: root.theme
                visible: root.showComfortShortcut
                label: "Display comfort"
                detail: "Brightness and Night Light"
                enabled: !root.pending && !root.displayService.busy
                onActivated: {
                    if (typeof root.appState.openSettings === "function")
                        root.appState.openSettings("displays.comfort", "");
                    else {
                        root.appState.settingsSection = 7;
                        root.appState.activePopover = "Settings";
                    }
                }
            }
            StatusButton {
                objectName: "discardDisplayEdits"
                width: footerActions.buttonWidth; theme: root.theme; label: "Discard edits"
                visible: root.showDraftActions
                enabled: !root.displayService.busy
                onActivated: root.reset()
            }
            StatusButton {
                objectName: "applyDisplaySettings"
                width: footerActions.buttonWidth; theme: root.theme; label: "Apply changes"
                visible: root.showDraftActions
                suggested: true
                enabled: root.showDraftActions && !root.displayService.busy && !root.noDisplays
                onActivated: root.displayService.applySettings(root.draft)
            }
        }
    }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = root.Window.window.activeFocusItem;
            if (!item || root.embedded) return;
            let ancestor = item;
            while (ancestor && ancestor !== content) ancestor = ancestor.parent;
            if (!ancestor) return;
            const point = item.mapToItem(content, 0, 0);
            if (point.y < list.contentY) list.contentY = Math.max(0, point.y);
            else if (point.y + item.height > list.contentY + list.height)
                list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, point.y + item.height - list.height));
        }
    }
    component LabelText: Text {
        width: parent.width; color: root.theme.secondaryText
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        font.family: root.theme.fontFamily; font.pixelSize: root.theme.bodyText
    }
}
