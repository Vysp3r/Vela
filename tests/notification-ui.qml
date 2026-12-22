import QtQuick
import QtTest
import Quickshell
import "notifications"

ShellRoot {
    id: root
    property int phase: 0
    property int invokedActions: 0
    TestCase { id: pointer; when: false }
    Theme { id: theme; lightTheme: root.phase === 1; uiScale: root.phase === 1 ? 1.25 : 1 }
    FloatingWindow {
        implicitWidth: 560
        implicitHeight: 1000
        color: theme.window
        Column {
            id: cards
            anchors.centerIn: parent
            spacing: theme.normal
            NotificationCard {
                id: shortCard
                width: theme.notificationWidth
                theme: theme
                appName: "Vela"
                notification: ({ summary: "Settings updated", body: "", actions: [] })
            }
            NotificationCard {
                id: whitespaceCard
                width: theme.notificationWidth
                theme: theme
                appName: "Vela"
                notification: ({ summary: "Settings updated", body: "  \n\n  ", actions: [] })
            }
            NotificationCard {
                id: blankActionCard
                width: theme.notificationWidth
                theme: theme
                appName: "kitty"
                notification: ({ summary: "Task complete", body: "", actions: [
                    {identifier: "default", text: "  ", invoke: function() { root.invokedActions++; }}
                ] })
            }
            NotificationCard {
                id: unnamedActionCard
                width: theme.notificationWidth
                theme: theme
                appName: "Vela"
                notification: ({ summary: "Action available", body: "", actions: [
                    {identifier: "custom", text: "", invoke: function() { root.invokedActions++; }}
                ] })
            }
            NotificationCard {
                id: longCard
                width: theme.notificationWidth
                theme: theme
                appName: "Vela"
                notification: ({ summary: "Shell settings now uses the shared responsive sidebar", body: "Appearance, launcher, accessibility and shortcuts are ready.", actions: [{ text: "Open settings", invoke: function() {} }] })
            }
        }
    }
    function findAction(item) {
        if (item.objectName === "notificationAction") return item;
        for (const child of item.children || []) {
            const found = findAction(child);
            if (found) return found;
        }
        return null;
    }
    Timer {
        interval: 600
        running: true
        repeat: true
        onTriggered: {
            if (shortCard.height !== whitespaceCard.height || shortCard.height > 110 * theme.uiScale || longCard.height <= shortCard.height) {
                console.error("UI_FAIL: notification content geometry"); Qt.quit(); return;
            }
            const defaultAction = root.findAction(blankActionCard);
            const customAction = root.findAction(unnamedActionCard);
            const namedAction = root.findAction(longCard);
            if (!defaultAction || defaultAction.label !== "Open" || defaultAction.displayLabel !== "Open"
                    || !customAction || customAction.label !== "Run action" || namedAction.label !== "Open settings") {
                console.error("UI_FAIL: notification action label fallback"); Qt.quit(); return;
            }
            const before = root.invokedActions;
            pointer.mouseClick(blankActionCard,12,12,Qt.LeftButton);
            blankActionCard.previews = false;
            pointer.mouseClick(blankActionCard,12,12,Qt.LeftButton);
            blankActionCard.previews = true;
            if (root.invokedActions !== before + 1) {
                console.error("UI_FAIL: default action or private click"); Qt.quit(); return;
            }
            root.findAction(blankActionCard).trigger(); customAction.trigger();
            if (root.invokedActions !== before + 3) {
                console.error("UI_FAIL: notification action invocation"); Qt.quit(); return;
            }
            cards.grabToImage(result => {
                result.saveToFile(Quickshell.shellPath("notification-" + root.phase + ".png"));
                if (root.phase++ === 1) { console.log("NOTIFICATION_UI_PASS"); Qt.quit(); }
            });
        }
    }
}
