import "../services"
import "../services/PrivacyPolicy.js" as Privacy
import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

Scope {
    id: root
    property var preferences: null
    readonly property var policy: preferences ? preferences.privacy : ({previews: true, apps: {}})
    function previewFor(n) { return Privacy.previews(policy, Privacy.appKey(n)); }
    readonly property var knownApps: [...new Set(notices.map(n => Privacy.appKey(n)).concat(Object.keys(policy.apps)))].sort()
    signal shown()
    readonly property alias history: journal
    NotificationHistory { id: journal; preferences: root.preferences }
    property double hoveredId: 0
    function hover(id, active) {
        if (!active && hoveredId !== id) return;
        const previous = hoveredId;
        if (previous > 0 && previous !== (active ? id : 0) && deadlines[previous]) {
            // Allow time to recover after the pointer leaves a short-lived card.
            const resume = Math.max(deadlines[previous], Date.now() + 2000);
            saved.deadlinesJson = JSON.stringify(Object.assign({}, deadlines, {[previous]:resume}));
        }
        hoveredId = active ? id : 0;
    }
    property var notices: []
    readonly property var desktopApplications: DesktopEntries.applications.values
    readonly property bool dnd: saved.dndUntil !== 0
    readonly property double dndUntil: saved.dndUntil
    // Critical notifications bypass DND; ordinary arrivals during DND never burst later.
    property var suppressed: JSON.parse(saved.suppressedJson)
    onSuppressedChanged: saved.suppressedJson = JSON.stringify(suppressed)
    readonly property var visibleNotices: notices.filter(n => Privacy.visible(n.urgency === NotificationUrgency.Critical, dnd, suppressed.includes(n.id)))
    function setDnd(minutes) {
        saved.dndUntil = minutes === 0 ? 0 : minutes < 0 ? -1 : Date.now() + minutes * 60000;
        if (dnd) suppressed = [...new Set(suppressed.concat(notices.filter(n => n.urgency !== NotificationUrgency.Critical).map(n => n.id)))];
    }
    Timer {
        property double deadline: root.dndUntil
        interval: Math.max(1, deadline - Date.now())
        running: deadline > 0
        onDeadlineChanged: { if (deadline > 0) restart(); else stop(); }
        onTriggered: saved.dndUntil = 0
    }
    readonly property var deadlines: JSON.parse(saved.deadlinesJson)
    PersistentProperties {
        id: saved
        reloadableId: "notification-state"
        property string suppressedJson: "[]"
        property double dndUntil: 0
        property string deadlinesJson: "{}"
    }
    function appNameFor(notification) {
        const desktopId = String(notification.desktopEntry || "").trim().replace(/\.desktop$/, "");
        const desktop = desktopId ? DesktopEntries.byId(desktopId) || DesktopEntries.heuristicLookup(desktopId) : null;
        if (desktop && desktop.name) return desktop.name;
        const name = String(notification.appName || "").trim();
        if (name && name.toLowerCase() !== "app") return name;
        // Electron/Flatpak senders can omit app_name while supplying their icon ID.
        const icon = String(notification.appIcon || "").trim();
        const iconEntry = icon && !icon.includes("/") ? DesktopEntries.byId(icon) || DesktopEntries.heuristicLookup(icon) : null;
        return iconEntry && iconEntry.name ? iconEntry.name : name || "App";
    }
    function appIconFor(notification) {
        const icon = String(notification.appIcon || "").trim();
        if (icon) return icon.startsWith("image://") ? icon : preferences ? preferences.iconUrl(icon) : icon.startsWith("/") ? "file://" + icon : icon.startsWith("file://") ? icon : icon.includes("://") ? "" : Quickshell.iconPath(icon);
        const desktopId = String(notification.desktopEntry || "").trim().replace(/\.desktop$/, "");
        const desktop = desktopId ? DesktopEntries.byId(desktopId) || DesktopEntries.heuristicLookup(desktopId) : null;
        return desktop && desktop.icon ? (preferences ? preferences.iconUrl(desktop.icon) : Quickshell.iconPath(desktop.icon)) : "";
    }
    function deadline(notification, reset) {
        const key = String(notification.id);
        if (reset || root.deadlines[key] === undefined) {
            // Installed 0.3.1 exposes D-Bus milliseconds unchanged (tested).
            const timeout = notification.expireTimeout;
            const persistent = timeout === 0 || notification.resident || notification.urgency === NotificationUrgency.Critical;
            saved.deadlinesJson = JSON.stringify(Object.assign({}, root.deadlines, {
                [key]: persistent ? 0 : Date.now() + (timeout < 0 ? 6000 : timeout)
            }));
        }
        return root.deadlines[key];
    }
    function add(notification) {
        notification.tracked = true;
        if (dnd && notification.urgency !== NotificationUrgency.Critical && !suppressed.includes(notification.id)) suppressed = suppressed.concat([notification.id]);
        shown();
        deadline(notification, !notification.lastGeneration);
        if (!notification.lastGeneration) journal.record(notification, appNameFor(notification));
        if (!notices.includes(notification)) notices = notices.concat([notification]);
    }
    // Observe IDs only to reset an identical replacement, for which 0.3.1 emits
    // neither onNotification nor any changed-property signal.
    QtObject {
        id: replacementObserver
        Component.onCompleted: Backend.acquire("notifications")
        Component.onDestruction: Backend.release("notifications")
    }
    Connections {
        target: Backend
        function onEvent(name, data) {
            if (name !== "notifications") return;
            const id = Number(data.replacesId);
            if (!(id > 0)) return;
            Qt.callLater(() => {
                const notice = root.notices.find(n => n.id === id);
                if (notice) {
                    root.deadline(notice, true);
                    journal.record(notice, root.appNameFor(notice));
                    root.shown();
                }
            });
        }
    }
    function remove(notification, reason) {
        const key = String(notification.id);
        journal.close(notification.id, reason === NotificationCloseReason.Expired);
        if (hoveredId === notification.id) hoveredId = 0;
        notices = notices.filter(item => item !== notification);
        suppressed = suppressed.filter(id => id !== notification.id);
        const next = Object.assign({}, root.deadlines);
        delete next[key];
        saved.deadlinesJson = JSON.stringify(next);
        // closed() is already destroying it: never write tracked or close again.
    }
    NotificationServer {
        keepOnReload: true
        persistenceSupported: true
        actionsSupported: true
        bodySupported: true
        onNotification: notification => root.add(notification)
    }
    Instantiator {
        model: root.notices
        delegate: QtObject {
            id: item
            required property var modelData
            function changed() {
                root.deadline(modelData, true);
                journal.record(modelData, root.appNameFor(modelData));
            }
            property Connections changes: Connections {
                target: item.modelData
                function onClosed(reason) { expiry.stop(); root.remove(item.modelData, reason) }
                function onSummaryChanged() { item.changed() }
                function onBodyChanged() { item.changed() }
                function onExpireTimeoutChanged() { item.changed() }
                function onUrgencyChanged() { item.changed() }
                function onTransientChanged() { item.changed() }
                function onResidentChanged() { item.changed() }
                function onActionsChanged() { item.changed() }
            }
            property Timer timer: Timer {
                id: expiry
                property double deadline: root.hoveredId === item.modelData.id ? 0 : root.deadlines[String(item.modelData.id)] || 0
                interval: Math.max(1, deadline - Date.now())
                running: deadline > 0
                onDeadlineChanged: { if (deadline > 0) restart(); else stop(); }
                onTriggered: if (deadline > 0) item.modelData.expire()
            }
        }
    }
}
