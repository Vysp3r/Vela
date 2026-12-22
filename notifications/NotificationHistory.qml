pragma ComponentBehavior: Bound
import "../services/PrivacyPolicy.js" as Privacy
import QtQuick
import Quickshell
import Quickshell.Io

Scope {
    id: root
    required property var preferences
    readonly property var policy: preferences?.privacy || {apps:{}}
    readonly property int days: policy.rememberNotifications === true
        ? ([1,7,30].includes(policy.historyDays) ? policy.historyDays : 1) : 0
    readonly property bool unseen: entries.some(e => !e.seen)
    property var entries: []
    property int nextSerial: 0
    property bool loaded: false
    property bool cleared: false

    // Only plain, bounded snapshots. Live IDs stay inside this shell process.
    function record(n, app, mail = false) {
        const rest = entries.filter(e => e.live !== n.id);
        if (n.transient) {
            if (rest.length !== entries.length) entries = rest;
            return;
        }
        const key = Privacy.appKey(n);
        const preview = Privacy.previews(policy, key);
        entries = [{serial:++nextSerial, live:n.id, app:app.slice(0,128), key:key, at:Date.now(), seen:false, mail:mail,
            summary:preview ? String(n.summary || "").trim().slice(0,180) : "",
            body:preview ? String(n.body || "").trim().slice(0,360) : ""}].concat(rest.slice(0,99));
    }
    function close(id, expired) {
        if (!entries.some(e => e.live === id)) return;
        entries = expired ? entries.map(e => e.live === id ? Object.assign({},e,{live:0}) : e)
            : entries.filter(e => e.live !== id);
    }
    function markSeen() {
        if (unseen) entries = entries.map(e => e.seen ? e : Object.assign({},e,{seen:true}));
    }
    function remove(entry) { entries = entries.filter(e => e.serial !== entry.serial); }
    function clear() { cleared = true; entries = []; }
    function prune() {
        const cutoff = days ? Date.now() - days * 86400000 : 0;
        entries = entries.filter(e => e.at > cutoff).map(e => {
            if (!Privacy.previews(policy,e.key)) return Object.assign({},e,{summary:"",body:""});
            if (!e.mail) return e;
            const options = preferences?.email;
            return Object.assign({},e,{summary:options?.hideSender ? "" : e.summary,
                body:options?.hideSubject ? "" : e.body});
        });
    }
    onPolicyChanged: Qt.callLater(prune)
    Connections {
        target: root.preferences
        ignoreUnknownSignals: true
        function onEmailChanged() { root.prune(); }
    }
    Timer {
        id: retention
        onTriggered: root.prune()
    }
    // Preserve the session over a Quickshell reload, including session-only mode.
    PersistentProperties {
        id: session
        reloadableId: "notification-history"
        property string snapshot: ""
        onReloaded: {
            if (!snapshot) return;
            root.loaded = true;
            root.entries = JSON.parse(snapshot).map(e => Object.assign({},e,{serial:++root.nextSerial,live:e.mail ? 0 : e.live}));
        }
    }
    function changed() {
        retention.stop();
        if (days && entries.length) {
            const oldest = Math.min(...entries.map(e => e.at));
            retention.interval = Math.max(1, Math.min(2147483647, oldest + days * 86400000 - Date.now()));
            retention.start();
        }
        if (loaded || !preferences?.historyPath) session.snapshot = JSON.stringify(entries);
        if (loaded && file.path) save.restart();
    }
    onEntriesChanged: Qt.callLater(changed)
    function serialize() {
        if (!days) return "[]";
        return JSON.stringify(entries.map(e => {
            const row = {app:e.app, key:e.key, at:e.at, seen:e.seen, mail:e.mail};
            if (!e.mail && policy.savePreviews === true && Privacy.previews(policy,e.key)) {
                row.summary = e.summary;
                row.body = e.body;
            }
            return row;
        }));
    }
    Timer {
        id: save
        interval: 180
        onTriggered: {
            const json = root.serialize();
            if (json !== file.text()) file.setText(json);
        }
    }
    FileView {
        id: file
        path: root.preferences?.ready ? root.preferences.historyPath || "" : ""
        printErrors: false
        atomicWrites: true
        onLoaded: {
            if (!root.loaded && root.days && !root.cleared) {
                try {
                    const rows = JSON.parse(text());
                    const now = Date.now();
                    const restored = [];
                    for (const e of Array.isArray(rows) ? rows.slice(0,100) : []) {
                        if (!e || typeof e.app !== "string" || typeof e.key !== "string"
                            || !Number.isSafeInteger(e.at) || e.at > now || e.at <= now - root.days * 86400000) continue;
                        const preview = root.policy.savePreviews === true && !e.mail && Privacy.previews(root.policy,e.key);
                        restored.push({serial:++root.nextSerial,live:0,app:e.app.slice(0,128),key:e.key.slice(0,256),at:e.at,seen:e.seen === true,
                            mail:e.mail === true,summary:preview ? String(e.summary || "").slice(0,180) : "",
                            body:preview ? String(e.body || "").slice(0,360) : ""});
                    }
                    root.entries = root.entries.concat(restored).slice(0,100);
                } catch (_) { /* Ignore malformed history without logging its content. */ }
            }
            root.loaded = true;
            root.prune();
        }
    }
}
