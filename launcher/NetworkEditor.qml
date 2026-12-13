pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "NetworkFields.js" as Fields

Item {
    id: root
    readonly property string uiStateKey: "NetworkEditor"
    readonly property var uiStateFields: ["currentTab", "draft", "nameDraft", "autoConnectDraft", "meteredDraft"]
    property alias nameDraft: nameField.text
    property alias autoConnectDraft: autoConnect.checked
    property alias meteredDraft: metered.currentIndex
    readonly property bool retainUi: !!password.text || awaitingSave || networkService.busy
    objectName: "networkEditor"
    required property var theme
    required property var networkService
    required property var profile
    signal closed()
    property int currentTab: 0
    property var draft: ({})
    property bool confirmingForget: false
    property bool confirmingDiscard: false
    property bool awaitingSave: false
    readonly property bool wifi: profile.type === "802-11-wireless"
    readonly property bool dirty: nameField.text !== profile.name || autoConnect.checked !== profile.autoconnect
        || ["unknown", "yes", "no"][metered.currentIndex] !== profile.metered || !!password.text || Object.keys(draft).length > 0
    readonly property var optionFields: {
        const fields = Fields.fields(currentTab, wifi, profile.personal);
        if (currentTab !== 2 && currentTab !== 3) return fields;
        const method = value(fields[0]);
        if (method === "disabled") return fields.slice(0, 1);
        if (method === "link-local") return fields.filter(f => ["method", "never-default", "route-metric"].some(k => f.key.endsWith("." + k)));
        if (method === "auto" || method === "dhcp") return fields.filter(f => !["addresses", "gateway"].some(k => f.key.endsWith("." + k)) || !!value(f));
        return fields;
    }
    function value(field) { return draft[field.key] !== undefined ? draft[field.key] : (profile.options || {})[field.key] !== undefined ? profile.options[field.key] : field.fallback; }
    function setOption(field, value) {
        const next = Object.assign({}, draft);
        const original = (profile.options || {})[field.key] !== undefined ? profile.options[field.key] : field.fallback;
        if (value === original) delete next[field.key]; else next[field.key] = value;
        draft = next;
    }
    function cancelPending() {
        if (networkService.busy) return true;
        if (confirmingForget) { confirmingForget = false; return true; }
        if (confirmingDiscard) { confirmingDiscard = false; return true; }
        if (dirty) { confirmingDiscard = true; keepEditing.forceActiveFocus(); }
        else closed();
        return true;
    }
    function save() {
        const options = Object.assign({}, draft);
        for (const family of ["ipv4", "ipv6"]) {
            if (options[family + ".method"] === "manual" && options[family + ".addresses"] === undefined)
                options[family + ".addresses"] = (profile.options || {})[family + ".addresses"] || "";
        }
        awaitingSave = true;
        networkService.perform("save", {uuid: profile.uuid, name: nameField.text, autoconnect: autoConnect.checked,
            metered: ["unknown", "yes", "no"][metered.currentIndex], password: password.text, options: options});
        password.text = "";
    }
    onCurrentTabChanged: list.contentY = 0
    SettingsSidebar {
        id: navigation
        objectName: "networkNavigation"
        theme: root.theme
        enabled: !root.networkService.busy
        labels: root.wifi ? ["General", "Security", "IPv4", "IPv6", "Wi-Fi"] : ["General", "IPv4", "IPv6", "Wired"]
        currentIndex: root.wifi ? root.currentTab : [0, 2, 3, 4].indexOf(root.currentTab)
        onActivated: index => root.currentTab = root.wifi ? index : [0, 2, 3, 4][index]
    }
    Item {
        anchors {
            left: navigation.vertical ? navigation.right : parent.left
            leftMargin: navigation.vertical ? root.theme.section : 0
            right: parent.right
            top: navigation.vertical ? parent.top : navigation.bottom
            topMargin: navigation.vertical ? 0 : root.theme.normal
            bottom: parent.bottom
        }
        Flickable {
            id: list
            anchors { top: parent.top; left: parent.left; right: parent.right; bottom: footer.top; bottomMargin: root.theme.normal }
            clip: true; contentHeight: body.implicitHeight; boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ShellScrollBar { theme: root.theme }
            Column {
                id: body
                width: list.width - (list.contentHeight > list.height ? root.theme.normal : 0)
                spacing: root.theme.normal
                enabled: !root.networkService.busy
                DetailCard {
                    width: parent.width; theme: root.theme
                    title: ["General", "Security", "IPv4", "IPv6", root.wifi ? "Wi-Fi" : "Wired"][root.currentTab]
                    subtitle: root.currentTab === 0 ? "Preferences for this connection" : root.currentTab === 1 ? "Authentication and saved credentials" : root.currentTab === 2 ? "Internet Protocol version 4" : root.currentTab === 3 ? "Internet Protocol version 6" : "Adapter preferences for this connection"
                }
                Column {
                    width: parent.width; spacing: root.theme.normal; visible: root.currentTab === 0
                    SettingsCardRow {
                        theme: root.theme; title: "Connection name"
                        SettingsTextField {
                            id: nameField; objectName: "networkName"; theme: root.theme
                            anchors.verticalCenter: parent.verticalCenter; width: parent.width
                            text: root.profile.name; maximumLength: 128; Accessible.name: "Connection name"
                        }
                    }
                    SettingsCardRow {
                        theme: root.theme; title: "Connect automatically"; subtitle: "Join whenever this network is available"
                        SettingsSwitch {
                            id: autoConnect; objectName: "networkAutoconnect"; theme: root.theme
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            checked: root.profile.autoconnect; Accessible.name: "Connect automatically"
                        }
                    }
                    SettingsCardRow {
                        theme: root.theme; title: "Data usage"; subtitle: "Limited tells apps to reduce background data use."
                        SettingsComboBox {
                            id: metered; objectName: "networkMetered"; theme: root.theme
                            anchors.verticalCenter: parent.verticalCenter; width: parent.width
                            model: ["Automatic", "Limited", "Unlimited"]
                            currentIndex: Math.max(0, ["unknown", "yes", "no"].indexOf(root.profile.metered))
                            Accessible.name: "Data usage"
                        }
                    }
                    StatusButton {
                        objectName: "networkForget"; width: parent.width; theme: root.theme
                        label: "Forget network…"; destructive: true; quietDestructive: true
                        onActivated: { root.confirmingForget = true; cancelForget.forceActiveFocus(); }
                    }
                }
                Column {
                    width: parent.width; spacing: root.theme.normal; visible: root.currentTab === 1
                    DetailCard {
                        width: parent.width; theme: root.theme
                        title: root.wifi ? root.profile.personal ? "Personal Wi-Fi" : root.profile.security ? "Managed network security" : "Open network" : "Wired security"
                        subtitle: root.profile.personal ? "Leave the password blank to keep it unchanged." : "Existing security settings are preserved. Enterprise and certificate setup are not yet available here."
                    }
                    SettingsTextField {
                        id: password; objectName: "networkPassword"
                        width: parent.width; theme: root.theme; visible: root.profile.personal
                        echoMode: TextInput.Password; inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                        placeholderText: "New Wi-Fi password"; Accessible.name: "New Wi-Fi password"
                    }
                }
                Repeater {
                    model: root.optionFields
                    NetworkOptionRow {
                        required property var modelData
                        theme: root.theme; field: modelData; value: root.value(modelData)
                        onEdited: value => root.setOption(modelData, value)
                    }
                }
            }
        }
        Column {
            id: footer
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            spacing: root.theme.tight
            Rectangle { width: parent.width; height: 1; color: root.theme.border }
            SettingsDescription {
                theme: root.theme
                color: root.networkService.lastError ? root.theme.error : root.theme.secondaryText
                text: root.networkService.busy ? root.networkService.actionStatusText || "Saving…" : root.networkService.lastError || (root.confirmingForget ? "Forget “" + root.profile.name + "”? Saved settings and passwords will be removed; this may disconnect you." : root.confirmingDiscard ? "Discard your unsaved changes?" : "Changes are saved for the next connection. Saving does not reconnect the network.")
            }
            Row {
                width: parent.width; spacing: root.theme.tight
                visible: root.confirmingForget
                StatusButton {
                    id: cancelForget; objectName: "networkForgetCancel"
                    width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Cancel"
                    onActivated: root.confirmingForget = false
                }
                StatusButton {
                    objectName: "networkForgetConfirm"
                    width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Forget"; destructive: true
                    enabled: !root.networkService.busy
                    onActivated: root.networkService.perform("forget", {uuid: root.profile.uuid})
                }
            }
            Row {
                width: parent.width; spacing: root.theme.tight; visible: root.confirmingDiscard
                StatusButton {
                    id: keepEditing; objectName: "networkKeepEditing"
                    width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Keep editing"
                    onActivated: root.confirmingDiscard = false
                }
                StatusButton {
                    objectName: "networkDiscardConfirm"
                    width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Discard"; destructive: true
                    onActivated: root.closed()
                }
            }
            Row {
                width: parent.width; spacing: root.theme.tight
                visible: !root.confirmingForget && !root.confirmingDiscard
                StatusButton {
                    width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Cancel"
                    enabled: !root.networkService.busy
                    onActivated: root.cancelPending()
                }
                StatusButton {
                    objectName: "networkSave"
                    width: (parent.width - parent.spacing) / 2; theme: root.theme; label: "Save changes"; suggested: true
                    enabled: !root.networkService.busy && !!nameField.text.trim() && root.dirty
                    onActivated: root.save()
                }
            }
        }
    }
    Connections {
        target: root.networkService
        ignoreUnknownSignals: true
        function onActionFinished(action, success) {
            if (action === "save" && root.awaitingSave) { root.awaitingSave = false; if (success) root.closed(); }
            if (action === "forget" && success && root.confirmingForget) root.closed();
        }
    }
    Connections {
        target: root.Window.window
        function onActiveFocusItemChanged() {
            const item = root.Window.window.activeFocusItem;
            if (!item) return;
            let ancestor = item;
            while (ancestor && ancestor !== body) ancestor = ancestor.parent;
            if (!ancestor) return;
            const point = item.mapToItem(body, 0, 0);
            if (point.y < list.contentY) list.contentY = Math.max(0, point.y);
            else if (point.y + item.height > list.contentY + list.height) list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, point.y + item.height - list.height));
        }
    }
}
