pragma ComponentBehavior: Bound
import QtQuick

Column {
    id: root
    required property var theme
    property var service: null
    readonly property var delays: [0, 60, 300, 600, 900, 1800, 3600]
    readonly property var delayLabels: ["Never", "1 minute", "5 minutes", "10 minutes", "15 minutes", "30 minutes", "1 hour"]
    readonly property var policy: service ? service.policy : ({lockSeconds: 300, suspendSeconds: 0})
    // Sleep must follow locking. Offer only compatible values, without silently
    // changing the other setting when a delay is selected.
    readonly property var lockOptions: delays.filter(value => !policy.suspendSeconds || (value > 0 && value < policy.suspendSeconds))
    readonly property var sleepOptions: delays.filter(value => value === 0 || (policy.lockSeconds > 0 && value > policy.lockSeconds))
    spacing: theme.normal
    SettingsGroup {
        width: parent.width
        theme: root.theme
        title: "Lock & Sleep"
        SettingsRow {
            theme: root.theme; title: "Lock after"
            SettingsComboBox {
                width: parent.width; objectName: "sessionLockDelay"
                theme: root.theme; Accessible.name: "Lock after"
                enabled: !!root.service && root.service.ready
                model: root.lockOptions.map(value => root.delayLabels[root.delays.indexOf(value)])
                currentIndex: root.lockOptions.indexOf(root.policy.lockSeconds)
                onActivated: index => root.service.setPolicy({lockSeconds: root.lockOptions[index], suspendSeconds: root.policy.suspendSeconds})
            }
        }
        SettingsRow {
            theme: root.theme; title: "Sleep after"
            SettingsComboBox {
                width: parent.width; objectName: "sessionSleepDelay"
                theme: root.theme; Accessible.name: "Sleep after"
                enabled: !!root.service && root.service.ready && root.sleepOptions.length > 1
                model: root.sleepOptions.map(value => root.delayLabels[root.delays.indexOf(value)])
                currentIndex: root.sleepOptions.indexOf(root.policy.suspendSeconds)
                onActivated: index => root.service.setPolicy({lockSeconds: root.policy.lockSeconds, suspendSeconds: root.sleepOptions[index]})
            }
        }
    }
    SettingsDescription { theme: root.theme; text: "Choose a lock delay before enabling automatic sleep."; visible: root.policy.lockSeconds === 0 }
    SettingsDescription {
        objectName: "screenLockStatus"
        theme: root.theme
        text: !root.service ? "Screen lock settings are unavailable."
            : !root.service.ready && root.service.busy ? "Loading settings…"
            : root.service.busy && root.service.request.action === "reconcile" ? "Applying…"
            : root.service.busy || (root.service.pendingPolicy && !root.service.saveFailed) ? "Saving…" : ""
        visible: !!text
    }
    SettingsDescription {
        objectName: "screenLockIntegration"
        theme: root.theme
        text: root.service ? root.service.state.integration || "" : ""
        visible: !!text && !!root.service && !root.service.busy && text !== root.service.actionErrorText
    }
    SettingsDescription { theme: root.theme; text: "Hypridle and Hyprlock are required for automatic locking and sleep."; visible: !!root.service && (root.service.state.hypridleAvailable === false || root.service.state.hyprlockAvailable === false) }
    SettingsDescription { objectName: "screenLockError"; theme: root.theme; text: root.service ? root.service.actionErrorText : ""; visible: !!text; color: root.theme.error }
    StatusButton {
        objectName: "screenLockRetry"
        theme: root.theme; label: "Retry"
        visible: !!root.service && !!root.service.actionErrorText && !root.service.busy
        onActivated: root.service.retryPolicy()
    }
}
