pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "Email.js" as Email

Scope {
    id: root
    required property var preferences
    required property var notifications
    required property var network
    readonly property var options: preferences.email
    readonly property string noticePolicy: JSON.stringify([options.hideSender, options.hideSubject, options.openAction, options.readAction])
    onNoticePolicyChanged: if (notifications) notifications.clearEmail()
    property bool installed: false
    FileView {
        path: Quickshell.shellPath("services/email.enabled")
        printErrors: false
        onLoaded: root.installed = true
    }
    readonly property bool monitoring: installed && preferences.ready && options.enabled && options.accounts.length > 0
    readonly property string config: monitoring ? JSON.stringify({op:"configure", accounts:options.accounts,
        idle:options.idle, limit:options.limit, poll:options.poll}) : ""
    property int generation: 0
    property var snapshots: ({})
    readonly property var accounts: options.accounts.map(a => Email.summarize(a, snapshots, options.limit))
    readonly property int count: accounts.reduce((sum,a) => sum + a.count,0)
    readonly property string tooltip: accounts.map(a => a.account.name + " · " + (a.error ? describe(a.error) : a.ready ? a.count : "…")).join("\n")
    readonly property string webmail: accounts.find(a => a.count && a.account.webmail)?.account.webmail
        || accounts.find(a => a.account.webmail)?.account.webmail || ""
    property string error: ""
    property string feedback: ""
    property string operation: ""
    property var pending: null
    property string request: ""
    readonly property bool busy: !!operation
    readonly property bool running: worker.running
    signal saved()

    function describe(code) {
        switch (code) {
        case "password": return Email.tr("Enter the password for this account.")
        case "keyring": return Email.tr("Unlock your keyring or start Secret Service, then retry.")
        case "auth": return Email.tr("Sign-in failed. Check your credentials, then refresh.")
        case "folder": return Email.tr("Check the folder names and access permissions.")
        case "tls": return Email.tr("Secure connection failed. Check the host, certificate and TLS mode.")
        case "network": return Email.tr("Connection lost. Retrying…")
        case "timeout": return Email.tr("Connection timed out.")
        case "stale": return Email.tr("Mailbox changed. Refresh and try again.")
        case "read": return Email.tr("Could not mark the message as read.")
        case "worker": return Email.tr("Email service unavailable. Check the notifier package.")
        default: return Email.tr("Check your account details and try again.")
        }
    }
    function submit(op, account, password) {
        if (busy || !installed) return;
        error = ""; feedback = "";
        pending = Email.account(account);
        if (!pending) { error = describe("invalid"); return; }
        request = JSON.stringify({op:op, account:pending, password:password});
        operation = op;
        watchdog.restart();
        flush();
    }
    function flush() {
        if (!worker.running || !request) return;
        worker.write(request + "\n");
        request = "";
    }
    function complete(code) {
        watchdog.stop();
        request = "";
        if (code) error = describe(code);
        else if (operation === "test") feedback = Email.tr("Connected. All folders are accessible.");
        else if (pending) {
            const list = options.accounts.slice();
            const index = list.findIndex(a => a.id === pending.id);
            if (operation === "remove") {
                if (index >= 0) list.splice(index,1);
            } else if (index >= 0) list[index] = pending;
            else list.push(pending);
            const oldConfig = config;
            preferences.setEmail({accounts:list});
            if (oldConfig === config && monitoring) configure();
            saved();
        }
        pending = null;
        operation = "";
    }
    Timer { id: watchdog; interval: 28000; onTriggered: root.complete("worker") }
    function send(data) {
        if (monitoring && worker.running) worker.write(JSON.stringify(data)+"\n");
    }
    function refresh() { error = ""; send({op:"refresh"}); }
    function canRead(message) {
        const row = snapshots[JSON.stringify([message.id,message.folder])];
        return monitoring && worker.running && !!row && !row.error && row.validity === message.validity;
    }
    function read(message) {
        // A live popup can outlast its connection or mailbox generation.
        if (!canRead(message)) { error = describe("stale"); return; }
        send({op:"read",id:message.id,folder:message.folder,validity:message.validity,uid:message.uid});
    }
    function open(url) { if (url && url.startsWith("https://")) Qt.openUrlExternally(url); }
    function configure() {
        generation++;
        notifications.clearEmail();
        snapshots = {};
        clearBatch();
        if (worker.running) worker.write(JSON.stringify(Object.assign(config ? JSON.parse(config)
            : {op:"configure",accounts:[],poll:300,idle:true,limit:5}, {generation:generation}))+"\n");
    }
    onConfigChanged: configure()
    property bool held: false
    onMonitoringChanged: {
        if (monitoring && !held) { Backend.acquire("session"); held = true; }
        else if (!monitoring && held) { Backend.release("session"); held = false; }
        if (!monitoring) { summarized = false; notifications.clearEmail(); }
    }
    Component.onDestruction: if (held) Backend.release("session")
    readonly property string connection: monitoring ? JSON.stringify(network.connected.map(d => d.connection)) : ""
    onConnectionChanged: if (monitoring && Object.keys(snapshots).length) reconnect.restart()
    Connections {
        target: Backend
        function onState(name,data) { if (name === "session" && root.monitoring && data.reconcile && Object.keys(root.snapshots).length) reconnect.restart(); }
    }
    Timer { id: reconnect; interval: 1000; onTriggered: if (root.accounts.some(a => a.ready || a.error)) root.send({op:"reconnect"}) }
    ProcessSupervisor {
        id: worker
        enabled: root.monitoring || root.busy
        command: [Quickshell.shellPath(".local/bin/vela-email-notifier")]
        stdinEnabled: true
        onRecovered: { root.error = ""; root.configure(); root.flush(); }
        onUnavailable: { root.error = root.describe("worker"); if (root.busy) root.complete("worker"); }
        onLine: data => {
            try { root.receive(JSON.parse(data)); }
            catch (_) { root.error = root.describe("worker"); }
        }
    }
    function receive(data) {
        if (data.reply) { if (busy) complete(data.error); return; }
        if (!data.id) { error = describe(data.error); return; }
        if (!monitoring || data.generation !== generation) return;
        const key = JSON.stringify([data.id,data.folder]);
        const row = data.error ? Object.assign({},snapshots[key],{error:data.error}) : data;
        snapshots = Object.assign({},snapshots,{[key]:row});
        if (!summarized && accounts.every(a => a.ready || a.error)) {
            summarized = true;
            if (options.summary) summary();
        }
        if (data.fresh && allowed) {
            arrivals += data.fresh;
            latest = data.messages.find(m => m.uid === data.newest) || null;
            if (!batch.running) batch.start();
        }
    }
    property bool summarized: false
    property int arrivals: 0
    property var latest: null
    readonly property bool allowed: monitoring && options.notifications && !notifications.dnd
    onAllowedChanged: if (!allowed) { clearBatch(); notifications.clearEmail(); }
    function clearBatch() { batch.stop(); arrivals = 0; latest = null; }
    function summary() {
        if (allowed && count) notify(count === 1 ? Email.tr("1 unread message") : Email.tr("%1 unread messages").arg(count),"",null);
    }
    Timer {
        interval: Math.max(1,root.options.reminder) * 60000
        repeat: true
        running: root.allowed && root.options.reminder > 0 && root.count > 0
        onTriggered: root.summary()
    }
    Timer {
        id: batch
        interval: 900
        onTriggered: {
            if (root.allowed && root.arrivals) {
                const one = root.arrivals === 1 ? root.latest : null;
                const title = root.arrivals > 1 ? Email.tr("%1 new messages").arg(root.arrivals)
                    : one && !root.options.hideSender && one.sender ? one.sender : Email.tr("New email");
                root.notify(title, one && !root.options.hideSubject ? one.subject : "", one);
            }
            root.clearBatch();
        }
    }
    function notify(title,body,message) {
        const actions = [];
        const url = message ? options.accounts.find(a => a.id === message.id)?.webmail : webmail;
        if (url && options.openAction) actions.push({identifier:"open", text:Email.tr("Open webmail"), invoke:() => open(url)});
        if (message && options.readAction) actions.push({identifier:"read", text:Email.tr("Mark as read"), invoke:() => read(message)});
        notifications.showEmail(title,body,actions);
    }
}
