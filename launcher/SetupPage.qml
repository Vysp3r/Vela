pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Rectangle {
    id: root
    objectName: "setupWizard"
    color: theme.window
    required property var theme
    required property var integrations
    required property var appState
    readonly property var service: integrations.setup
    readonly property string previewCommands: (service.preview?.commands || []).map(command => command.join(" ")).join("\n")
    property string stage: "welcome"
    property int index: 0
    property string requestedKey: ""
    property bool details: false
    property bool recovery: false
    signal dismissed()
    readonly property var step: service.rows[index] || {key: "", name: "Checking your computer…", status: "Not checked", decision: "pending"}
    readonly property var help: ({
        desktop: "Use Vela’s desktop and screen-lock defaults. Your existing settings are kept.",
        startup: "Have Vela start automatically when you sign in to your desktop.",
        bindings: "Open your launcher with Super + Space and control music with your media keys.",
        locking: "Set up a lock screen to protect your desktop when you are away.",
        audio: "Set up the services used for speakers, headphones and microphones.",
        network: "Let Vela manage Wi-Fi, wired connections and your saved VPNs.",
        bluetooth: "Prepare Bluetooth for headphones, keyboards and other accessories.",
        permissions: "Let apps ask you to choose a screen, share a window or open a file.",
        night: "Use warmer screen colors in the evening.",
        brightness: "Control supported displays from Vela. External monitors may need DDC/CI enabled in their own menu.",
    })[step.key] || step.explanation || ""
    readonly property bool decided: ["applied", "reviewed"].includes(step.decision)
    readonly property bool unavailable: step.status === "Missing software"
    readonly property bool needsChoice: stage === "step" && !decided && !unavailable
        && (!!service.error || (!!service.preview && service.preview.actionable))
    readonly property var stepTitles: ({desktop: "Your desktop", startup: "Start at login",
        bindings: "Keyboard shortcuts", locking: "Screen lock", audio: "Sound",
        network: "Internet connections", bluetooth: "Bluetooth", permissions: "Sharing and file dialogs",
        night: "Night Light", brightness: "Screen brightness"})
    readonly property string stepTitle: stepTitles[step.key] || step.name
    readonly property var summaryGroups: [
        {key: "applied", title: "Changes saved", rows: service.rows.filter(row => row.decision === "applied")},
        {key: "reviewed", title: "No changes needed", rows: service.rows.filter(row => row.decision === "reviewed")},
        {key: "later", title: "Left for later", rows: service.rows.filter(row => !["applied", "reviewed"].includes(row.decision))}
    ].filter(group => group.rows.length > 0)
    function prepareStep() {
        if (stage === "step" && !service.busy && !decided && !unavailable && step.key)
            service.run({action: "preview", key: step.key});
    }
    function focusPrimary() { primary.forceActiveFocus(); }
    function resetView() {
        service.preview = null; service.error = ""; service.message = "";
        details = false; recovery = false; list.contentY = 0;
        Qt.callLater(focusPrimary);
    }
    function begin(key) {
        if (service.busy) return;
        requestedKey = key || "";
        index = Math.max(0, service.rows.findIndex(r => r.key === requestedKey));
        stage = requestedKey ? "step" : "welcome";
        resetView();
        if (requestedKey) service.refresh();
    }
    function advance() {
        if (stage === "welcome") { stage = "step"; index = 0; }
        else if (index + 1 < service.rows.length) index++;
        else stage = "summary";
        resetView(); service.refresh();
    }
    function back() {
        if (service.preview && service.preview.recovery) { resetView(); return; }
        if (stage === "summary") { stage = "step"; index = Math.max(0, service.rows.length - 1); }
        else if (index > 0) index--;
        else stage = "welcome";
        resetView();
        if (stage !== "welcome") service.refresh();
    }
    function primaryAction() {
        if (service.error) {
            if (service.preview && service.preview.recovery)
                service.run({action:"preview-recovery",token:service.preview.token});
            else { resetView(); service.refresh(); }
        }
        else if (stage === "welcome") advance();
        else if (stage === "summary" && !service.preview) service.run({action:"finish"});
        else if (unavailable && !decided) service.run({action:"skip",key:step.key});
        else if (service.preview) service.run({action:service.preview.recovery ? "recover" : "apply",token:service.preview.token,seal:service.preview.seal});
        else if (["applied", "reviewed"].includes(step.decision)) advance();
        else prepareStep();
    }
    Keys.onEscapePressed: { if (!service.busy) { if (service.preview && service.preview.recovery) resetView(); else dismissed(); } }

    Column {
        id: heading
        width: parent.width
        spacing: root.theme.normal
        visible: root.stage !== "welcome"
        Image {
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.theme.setupIconSize; height: width
            source: root.theme.iconPath(({network: "network-wireless-symbolic", bluetooth: "bluetooth-active-symbolic", audio: "audio-volume-high-symbolic", brightness: "video-display-symbolic"})[root.step.key] && root.stage === "step" ? ({network: "network-wireless-symbolic", bluetooth: "bluetooth-active-symbolic", audio: "audio-volume-high-symbolic", brightness: "video-display-symbolic"})[root.step.key] : "emblem-system-symbolic")
            sourceSize: Qt.size(width, height)
        }
        SettingsDescription { horizontalAlignment: Text.AlignHCenter; theme: root.theme; text: root.stage === "summary" ? "Setup summary" : root.stepTitle; font.pixelSize: root.theme.titleText; font.bold: true; color: root.theme.text }
        SettingsDescription { horizontalAlignment: Text.AlignHCenter; theme: root.theme; text: root.stage === "step" ? "Step " + (root.index + 1) + " of " + root.service.rows.length : "Open Desktop setup from Settings → About to review your choices." }
    }
    Flickable {
        id: list
        anchors { top: heading.visible ? heading.bottom : parent.top; topMargin: heading.visible ? root.theme.major : 0; bottom: footer.top; bottomMargin: root.theme.normal; left: parent.left; right: parent.right }
        clip: true
        contentHeight: content.height
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        Column {
            id: content
            width: list.width
            spacing: root.theme.normal
            topPadding: welcome.visible ? Math.max(0, (list.height - welcome.implicitHeight) / 2) : 0
            Column {
                id: welcome
                objectName: "setupWelcome"
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(parent.width, root.theme.setupWindowWidth * 0.72)
                spacing: root.theme.section
                visible: root.stage === "welcome"

                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: root.theme.setupIconSize + root.theme.section
                    height: width
                    radius: root.theme.windowRadius
                    color: root.theme.accentSurface
                    Image {
                        anchors.centerIn: parent
                        width: root.theme.setupIconSize
                        height: width
                        source: root.theme.iconPath("emblem-system-symbolic")
                        sourceSize: Qt.size(width, height)
                    }
                }
                Column {
                    width: parent.width
                    spacing: root.theme.tight
                    SettingsDescription {
                        theme: root.theme
                        text: "Welcome to Vela"
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: root.theme.titleText
                        font.weight: Font.DemiBold
                        color: root.theme.text
                        Accessible.role: Accessible.Heading
                    }
                    SettingsDescription {
                        theme: root.theme
                        text: "Find apps, manage notifications, and adjust your Hyprland desktop from one launcher."
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: root.theme.bodyText
                    }
                }
                DetailCard {
                    width: parent.width
                    theme: root.theme
                    title: "Make Vela easy to open"
                    subtitle: "Set up Super + Space for the launcher and choose whether Vela starts at login."
                    iconName: "window-new-symbolic"
                }
                DetailCard {
                    width: parent.width
                    theme: root.theme
                    title: "Review changes before applying"
                    subtitle: "See which files or services each step would change. You can skip any step."
                    iconName: "document-save-symbolic"
                }
            }
            Column {
                width: parent.width; spacing: root.theme.section; visible: root.stage === "step"
                SettingsDescription { theme: root.theme; text: root.help; font.pixelSize: root.theme.bodyText; color: root.theme.text }
                SettingsDescription {
                    objectName: "setupExplanation"
                    theme: root.theme
                    text: root.service.busy ? (["apply", "recover"].includes(root.service.action) ? "Saving your changes…" : "Checking what this feature needs…")
                        : root.decided ? (root.step.decision === "applied" ? "Your changes have been saved." : "No settings needed to change.")
                        : root.unavailable ? "This feature needs extra software. You can continue and set it up later."
                        : root.service.error ? "This step needs attention. You can check again or leave it for later."
                        : root.service.preview ? root.service.preview.consequence : "Checking what this feature needs…"
                }
                Column {
                    objectName: "setupFileChanges"
                    width: parent.width; spacing: root.theme.tight
                    visible: !!root.service.preview && (root.service.preview.fileChanges || []).length > 0
                    SettingsDescription { theme: root.theme; text: "Files that will change"; color: root.theme.text; font.bold: true }
                    Repeater {
                        model: root.service.preview ? (root.service.preview.fileChanges || []) : []
                        SettingsDescription { required property var modelData; theme: root.theme; text: modelData.action + " " + modelData.kind + " · " + modelData.path }
                    }
                }
            }
            Column {
                width: parent.width; spacing: root.theme.normal; visible: root.stage === "summary" && !root.service.preview
                Repeater {
                    model: root.stage === "summary" ? root.summaryGroups : []
                    SettingsGroup {
                        id: summaryGroup
                        required property var modelData
                        objectName: "setupSummary-" + modelData.key
                        theme: root.theme
                        title: modelData.title
                        Repeater {
                            model: summaryGroup.modelData.rows
                            SettingsDescription {
                                required property var modelData
                                width: parent?.width ?? 0
                                theme: root.theme
                                text: root.stepTitles[modelData.key] || modelData.name
                                color: root.theme.text
                            }
                        }
                    }
                }
                SettingsLinkRow {
                    width: Math.min(parent.width, implicitWidth)
                    theme: root.theme
                    visible: root.service.recovery.length > 0
                    title: "Undo setup changes"
                    disclosure: true
                    expanded: root.recovery
                    onActivated: root.recovery = !root.recovery
                }
                Repeater {
                    model: root.recovery ? root.service.recovery : []
                    StatusButton { required property string modelData; width: parent.width; theme: root.theme; label: "Review saved changes · " + modelData.slice(0,8); detail: "Restore unchanged files. System service changes are not undone."; enabled: !root.service.busy; onActivated: root.service.run({action:"preview-recovery",token:modelData}) }
                }
            }
            Column {
                width: parent.width; spacing: root.theme.normal; visible: !!root.service.preview && !!root.service.preview.recovery
                SettingsDescription { theme: root.theme; text: "Undo these file changes?"; color: root.theme.text; font.pixelSize: root.theme.bodyText }
                SettingsDescription { theme: root.theme; text: root.service.preview ? root.service.preview.consequence : "" }
                TechnicalCode { title: "File changes"; code: root.service.preview?.diff || "" }
                TechnicalCode { title: "Completed commands"; code: root.previewCommands }
            }
            SettingsLinkRow {
                objectName: "setupDetails"
                width: Math.min(parent.width, implicitWidth)
                theme: root.theme
                visible: root.stage === "step" && !root.service.busy
                title: "Technical details"
                disclosure: true
                expanded: root.details
                onActivated: root.details = !root.details
            }
            Column {
                width: parent.width; spacing: root.theme.normal; visible: root.stage === "step" && root.details
                Row {
                    width: parent.width
                    height: Math.max(resultHeading.implicitHeight, retry.height)
                    spacing: root.theme.normal
                    SettingsDescription {
                        id: resultHeading
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - retry.width - parent.spacing
                        theme: root.theme
                        text: "Check result"
                        color: root.theme.text
                        font.pixelSize: root.theme.bodyText
                        font.weight: Font.DemiBold
                        Accessible.role: Accessible.Heading
                    }
                    StatusButton {
                        id: retry
                        objectName: "setupRetry"
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width / 2)
                        theme: root.theme
                        label: "Check again"
                        enabled: !root.service.busy
                        onActivated: { root.resetView(); root.service.refresh(); }
                    }
                }
                SettingsGroup {
                    theme: root.theme
                    title: ""
                    Column {
                        width: parent.width
                        spacing: root.theme.tight
                        SettingsDescription {
                            theme: root.theme
                            objectName: "setupCheckStatus"
                            text: root.service.error ? "Needs attention" : root.step.status
                            color: root.service.error ? root.theme.error : root.theme.text
                            font.weight: Font.DemiBold
                        }
                        SettingsDescription {
                            theme: root.theme
                            text: root.service.error || root.step.detail || ""
                            visible: !!text
                        }
                    }
                    Column {
                        width: parent.width
                        spacing: root.theme.tight
                        visible: !!root.step.requirements
                        SettingsDescription { theme: root.theme; text: "Requirements"; color: root.theme.text; font.weight: Font.DemiBold }
                        SettingsDescription { theme: root.theme; text: root.step.requirements || "" }
                    }
                }
                TechnicalCode {
                    objectName: "setupDiff"
                    title: "Proposed file changes"
                    code: root.service.preview?.fileChanges?.length ? root.service.preview.diff : ""
                }
                TechnicalCode {
                    objectName: "setupCommands"
                    title: "Commands to run"
                    code: root.previewCommands
                }
            }
        }
    }

    component TechnicalCode: SettingsGroup {
        id: block
        required property string code
        theme: root.theme
        visible: !!code
        TextEdit {
            objectName: "setupCodeText"
            width: parent.width
            text: block.code
            textFormat: TextEdit.PlainText
            font.family: "monospace"
            font.pixelSize: block.theme.smallText
            color: block.theme.text
            selectionColor: block.theme.suggestedAction
            selectedTextColor: block.theme.actionText
            wrapMode: TextEdit.Wrap
            readOnly: true
            selectByMouse: true
            activeFocusOnTab: true
            Accessible.name: block.title
        }
    }
    Column {
        id: footer
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        spacing: root.theme.tight
        SettingsDescription { theme: root.theme; visible: !!root.service.error && root.stage !== "step"; text: root.service.error; color: root.theme.error }

        Row {
            width: parent.width; spacing: root.theme.normal
            StatusButton {
                id: backButton
                objectName: "setupBack"
                width: Math.min(implicitWidth, (parent.width - 2 * parent.spacing) / (root.stage === "welcome" ? 2 : 3))
                theme: root.theme
                label: root.stage === "welcome" ? "Open launcher" : "Back"
                enabled: !root.service.busy
                onActivated: {
                    if (root.stage === "welcome") {
                        root.dismissed();
                        root.appState.launcherOpen = true;
                    } else root.back();
                }
            }
            Item { width: Math.max(0, parent.width - backButton.width - primary.width - (skipButton.visible ? skipButton.width : 0) - parent.spacing * (skipButton.visible ? 3 : 2)); height: 1 }
            StatusButton { id: skipButton; objectName: "setupSkip"; width: backButton.width; theme: root.theme; visible: root.needsChoice; flat: true; label: "Later"; enabled: !root.service.busy && !!root.step.key; onActivated: root.service.run({action:"skip",key:root.step.key}) }
            StatusButton {
                id: primary; objectName: "setupPrimary"
                width: Math.min(implicitWidth, parent.width - backButton.width - (skipButton.visible ? skipButton.width : 0) - parent.spacing * (skipButton.visible ? 3 : 2)); theme: root.theme; suggested: true
                label: root.service.busy ? (["apply", "recover"].includes(root.service.action) ? "Saving…" : "Checking…")
                    : root.service.error ? "Check again"
                    : root.stage === "welcome" ? "Start setup"
                    : root.service.preview && root.service.preview.recovery ? "Restore files"
                    : root.stage === "summary" ? "Finish setup"
                    : root.service.preview && root.service.preview.actionable ? "Apply and continue" : "Continue"
                enabled: !root.service.busy && (!!root.service.error || root.stage === "welcome" || root.stage === "summary" || root.service.rows.length > 0)
                    && (root.stage !== "step" || root.decided || root.unavailable || !!root.service.preview || !!root.service.error)
                onActivated: root.primaryAction()
            }
        }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = root.Window.window.activeFocusItem;
            if (!item) return;
            let ancestor = item;
            while (ancestor && ancestor !== content) ancestor = ancestor.parent;
            if (!ancestor) return;
            const point = item.mapToItem(content, 0, 0);
            if (point.y < list.contentY) list.contentY = Math.max(0, point.y);
            else if (point.y + item.height > list.contentY + list.height)
                list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, point.y + item.height - list.height));
        }
    }
    Connections {
        target: root.service
        function onFinishedAction(action) {
            if (root.service.error) return;
            if (action === "status") {
                if (root.requestedKey) { root.index = Math.max(0, root.service.rows.findIndex(r => r.key === root.requestedKey)); root.requestedKey = ""; }
                root.prepareStep();
            }
            if (["apply", "skip"].includes(action)) root.advance();
            if (action === "recover") { root.resetView(); root.service.refresh(); }
            Qt.callLater(root.focusPrimary);
            if (action === "finish") {
                root.dismissed();
                root.appState.launcherOpen = true;
            }
        }
    }
}
