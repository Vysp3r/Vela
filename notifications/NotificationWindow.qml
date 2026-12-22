pragma ComponentBehavior: Bound
import "../services/Email.js" as Email
import "../services"
import "../launcher"
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

PanelWindow {
    id: root
    PopupMonitor { id: popupMonitor }
    screen: popupMonitor.screen
    required property var theme
    property var preferences: null
    readonly property var knownApps: store.knownApps
    readonly property var history: store.history
    function liveNotice(id) {
        return id === -1 ? emailNotice : store.notices.find(n => n.id === id);
    }
    function dismissEntry(entry) {
        const notice = liveNotice(entry.live);
        if (notice) notice.dismiss();
        else history.remove(entry);
    }
    function clearHistory() {
        const previous = history.entries;
        history.clear();
        for (const entry of previous) {
            const notice = liveNotice(entry.live);
            if (notice) notice.dismiss();
        }
    }
    readonly property var notices: emailNotice ? [emailNotice].concat(store.visibleNotices) : store.visibleNotices
    property var emailNotice: null
    function clearEmail(expired = false) {
        if (emailNotice) history.close(-1, expired);
        emailNotice = null;
        emailExpiry.stop();
    }
    function showEmail(summary, body, actions) {
        if (dnd) return;
        popupMonitor.select();
        clearEmail(true);
        emailNotice = {id:-1, appName:Email.tr("Email"), appIcon:"mail-unread-symbolic", summary:summary, body:body,
            actions:actions.map(a => ({identifier:a.identifier, text:a.text, invoke:() => { clearEmail(); a.invoke(); }})),
            dismiss:() => clearEmail()};
        history.record(emailNotice, emailNotice.appName, true);
        if (store.hoveredId !== -1) emailExpiry.restart();
    }
    Timer { id: emailExpiry; interval: 6000; onTriggered: root.clearEmail(true) }
    readonly property bool dnd: store.dnd
    readonly property double dndUntil: store.dndUntil
    function setDnd(minutes) { store.setDnd(minutes); }
    NotificationStore { id: store; preferences: root.preferences; onShown: popupMonitor.select() }
    FadeVisibility { id: visibilityState; theme: root.theme; shown: root.notices.length > 0 }
    visible: visibilityState.presenting
    property real lastStackHeight: 1
    Timer {
        id: shrinkStack
        interval: root.theme.pageDuration
        onTriggered: root.lastStackHeight = Math.max(1, stack.contentHeight)
    }
    ListModel { id: popupRows }
    function syncRows() {
        const ids = notices.slice(0, 3).map(n => n.id);
        for (let i = popupRows.count - 1; i >= 0; i--)
            if (!ids.includes(popupRows.get(i).noticeId)) popupRows.remove(i);
        for (let i = 0; i < ids.length; i++) {
            let found = -1;
            for (let j = i; j < popupRows.count; j++) if (popupRows.get(j).noticeId === ids[i]) { found = j; break; }
            if (found < 0) popupRows.insert(i, {noticeId: ids[i]});
            else if (found !== i) popupRows.move(found, i, 1);
        }
    }
    onNoticesChanged: syncRows()
    Component.onCompleted: syncRows()
    focusable: false
    mask: Region {
        x: stack.x
        y: stack.y
        width: stack.width
        height: visibilityState.shown ? stack.contentHeight : 0
    }
    aboveWindows: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { top: true; right: true }
    implicitWidth: Math.min(theme.notificationWidth + 2 * theme.section, screen ? screen.width : theme.notificationWidth + 2 * theme.section)
    implicitHeight: Math.max(1, lastStackHeight + 2 * theme.section)

    ListView {
        id: stack
        anchors { top: parent.top; right: parent.right; margins: root.theme.section }
        width: root.width - 2 * root.theme.section
        height: root.lastStackHeight
        interactive: false
        enabled: visibilityState.shown
        onContentHeightChanged: {
            shrinkStack.stop();
            if (contentHeight < root.lastStackHeight && root.theme.pageDuration > 0) {
                // Keep the window tall enough for the outgoing card's last frames.
                if (contentHeight > 0) shrinkStack.start();
            } else root.lastStackHeight = Math.max(1, contentHeight);
        }
        spacing: root.theme.tight
        add: Transition { NumberAnimation { property: "opacity"; from: 0; to: 1; duration: root.theme.pageDuration; easing.type: Easing.OutCubic } }
        remove: Transition { NumberAnimation { property: "opacity"; to: 0; duration: root.theme.pageDuration; easing.type: Easing.OutCubic } }
        displaced: Transition { NumberAnimation { property: "y"; duration: root.theme.pageDuration; easing.type: Easing.OutCubic } }
        model: visibilityState.presenting ? popupRows : null
        delegate: NotificationCard {
            id: card
            objectName: "notificationPopupCard"
            required property var noticeId
            readonly property var sourceNotice: root.notices.find(n => n.id === noticeId) || null
            // Snapshot display data for the exit transition: the native notification
            // may be released before its last rendered frame. Removed actions cannot run.
            readonly property var snapshot: sourceNotice ? ({
                id: noticeId, summary: sourceNotice.summary, body: sourceNotice.body,
                critical: sourceNotice.urgency === NotificationUrgency.Critical,
                actions: sourceNotice.actions.map(action => ({text: action.text, identifier: action.identifier,
                    invoke: () => { if (card.sourceNotice) action.invoke(); }})),
                dismiss: () => { if (card.sourceNotice) card.sourceNotice.dismiss(); },
                appName: store.appNameFor(sourceNotice), icon: store.appIconFor(sourceNotice), previews: store.previewFor(sourceNotice)
            }) : null
            property var retained: ({id: noticeId, summary: "", body: "", actions: [], dismiss: () => {}})
            onSnapshotChanged: if (snapshot) retained = snapshot
            Component.onCompleted: if (snapshot) retained = snapshot
            width: stack.width
            theme: root.theme
            notification: retained
            onHoveredChanged: {
                store.hover(noticeId, hovered);
                if (noticeId === -1 && root.emailNotice) {
                    if (hovered) emailExpiry.stop();
                    else emailExpiry.restart();
                }
            }
            Component.onDestruction: if (hovered) store.hover(noticeId, false)
            enabled: !!sourceNotice && visibilityState.shown
            previews: retained.previews !== false
            critical: retained.critical === true
            appName: retained.appName || ""
            appIconSource: retained.icon || ""
        }
    }
}
