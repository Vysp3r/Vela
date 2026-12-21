pragma Singleton
import QtQuick
import Quickshell

QtObject {
    id: root
    property bool ready: false
    property var build: ({})
    readonly property var subsystemNames: ["network", "display", "notifications", "audio", "session", "animation",
        "appearance", "desktop_style", "night_light", "brightness", "display_reads", "tray_actions", "audio_actions", "network_actions"]
    property var health: ({})
    property int activeOperations: 0
    property int reconnects: 0
    property bool connectedBefore: false
    readonly property bool packaged: Quickshell.shellPath("").replace(/\/$/, "") === "/usr/share/quickshell/vela"
    readonly property string recoveryHint: packaged
        ? "Update Vela and system packages together, then restart Vela."
        : "Run scripts/vela-tools build-backend from the Vela checkout, then retry."
    readonly property var loaderEnvironment: ({"LC_ALL": "C"})
    property string missingLibrary: ""
    function loaderLibrary(line) {
        // Keep only the SONAME. stderr may include private paths or payloads.
        const match = /: error while loading shared libraries: (lib[A-Za-z0-9_+.-]{1,96}\.so(?:\.\d+)*):/.exec(line);
        return match ? match[1] : "";
    }
    function startupError(library) {
        return "Vela backend unavailable. " + (library ? "Cannot load " + library + ". " : "") + recoveryHint;
    }
    function diagnosticSummary() {
        return JSON.stringify({
            application: "Vela", backend: !Object.keys(subscribers).length ? "Inactive" : ready ? "Connected" : "Reconnecting", protocol: 1,
            build: build,
            subsystems: subsystemNames.map(name => ({name: name, status: !subscribers[name] ? "Inactive"
                : !ready ? "Reconnecting" : health[name] || "Starting"})),
            pendingCallbacks: Object.keys(pending).length,
            activeOperations: activeOperations,
            reconnects: reconnects
        }, null, 2);
    }
    property var subscribers: ({})
    property var states: ({})
    property var errors: ({})
    property var pending: ({})
    property double nextId: 0
    readonly property string error: ready ? "" : startupError(missingLibrary)
    onSubscribersChanged: {
        if (Object.keys(subscribers).length === 0) {
            connectedBefore = false;
            failed();
        }
    }
    signal response(double id, bool ok, string error, var data)
    signal event(string subsystem, var data)
    signal state(string subsystem, var data)
    signal available(string subsystem)
    signal unavailable(string subsystem)
    function beginOperation() { activeOperations++; }
    function endOperation() { activeOperations = Math.max(0, activeOperations - 1); }
    function setHealth(name, status) {
        if (!subsystemNames.includes(name)) return;
        const next = Object.assign({}, health);
        next[name] = status;
        health = next;
    }
    function acquire(name) {
        const first = !subscribers[name];
        const next = Object.assign({}, subscribers);
        next[name] = (next[name] || 0) + 1;
        subscribers = next;
        if (first) setHealth(name, "Starting");
        if (first && ready) send("subscribe", {subsystem: name});
    }
    function release(name) {
        const next = Object.assign({}, subscribers);
        if ((next[name] || 0) <= 1) { delete next[name]; if (ready) send("cancel", {subsystem: name}); }
        else next[name]--;
        subscribers = next;
    }
    readonly property int parameterLimit: 65536
    readonly property int frameLimit: 1048576
    function utf8Bytes(text) {
        if (!/[^\x00-\x7f]/.test(text)) return text.length;
        let bytes = 0;
        for (let i = 0; i < text.length; ++i) {
            const c = text.charCodeAt(i);
            if (c < 128) bytes++;
            else if (c < 2048) bytes += 2;
            else if (c >= 0xd800 && c <= 0xdbff && text.charCodeAt(i+1) >= 0xdc00 && text.charCodeAt(i+1) <= 0xdfff) {
                bytes += 4;
                ++i;
            } else bytes += 3;
        }
        return bytes;
    }
    function fits(text, limit) {
        return text.length * 3 <= limit || (text.length <= limit && utf8Bytes(text) <= limit);
    }
    function rejection(id) {
        if (id === -2) return "Request too large";
        if (id === -3) return "Invalid backend request";
        return "Backend busy or unavailable";
    }
    function reject(code, callback) {
        if (callback) callback(false, rejection(code));
        return code;
    }
    function send(method, params, callback) {
        if (!ready || (callback && Object.keys(pending).length >= 8))
            return reject(-1, callback);
        let body;
        try { body = JSON.stringify(params || {}); }
        catch (_) { return reject(-3, callback); }
        if (!body || typeof method !== "string") return reject(-3, callback);
        if (!fits(body, parameterLimit)) return reject(-2, callback);
        const id = ++nextId;
        const message = '{"v":1,"id":' + id + ',"method":' + JSON.stringify(method) + ',"params":' + body + '}\n';
        if (!fits(message, frameLimit)) return reject(-2, callback);
        if (callback) { const next = Object.assign({}, pending); next[id] = {callback: callback, deadline: Date.now() + 30000}; pending = next; }
        monitor.write(message);
        return id;
    }
    function failed() {
        ready = false;
        health = ({});
        handshake.stop();
        const callbacks = pending; pending = {};
        Object.keys(callbacks).forEach(id => callbacks[id].callback(false, "Backend disconnected; retry"));
        Object.keys(subscribers).forEach(name => unavailable(name));
    }
    function invalidProtocol() { failed(); monitor.child.running = false; }
    function receive(line) {
        if (!fits(line, frameLimit - 1)) { invalidProtocol(); return; }
        let message;
        try { message = JSON.parse(line); } catch (e) { invalidProtocol(); return; }
        if (!message || message.v !== 1) { invalidProtocol(); return; }
        const name = message.subsystem;
        if (message.type === "ready" && name === "backend") {
            const identity = message.build || {};
            const safe = {};
            for (const key of ["version", "compiler", "profile", "source_sha256"])
                if (typeof identity[key] === "string" && identity[key].length <= 200) safe[key] = identity[key];
            build = safe;
            missingLibrary = "";
            if (connectedBefore) reconnects = Math.min(1000000, reconnects + 1);
            connectedBefore = true;
            ready = true; handshake.stop();
            Object.keys(subscribers).forEach(name => send("subscribe", {subsystem: name}));
        } else if (message.type === "response") {
            const error = message.ok ? "" : (message.message || (message.code === "busy_or_unavailable"
                ? rejection(-1) : "Backend operation failed; refresh and retry"));
            const request = pending[message.id];
            if (request) { const next = Object.assign({}, pending); delete next[message.id]; pending = next; }
            response(message.id, !!message.ok, error, message.data || {});
            if (request) request.callback(!!message.ok, error);
        } else if (message.type === "state") {
            const next = Object.assign({}, states); next[name] = message.data; states = next;
            state(name, message.data);
        } else if (message.type === "event") event(name, message.data);
        else if (message.type === "ready" || message.type === "error") {
            setHealth(name, message.type === "ready" ? "Available" : "Reconnecting");
            const next = Object.assign({}, errors); next[name] = message.type === "error" ? "Service unavailable; reconnecting…" : ""; errors = next;
            if (message.type === "ready") available(name); else unavailable(name);
        }
    }
    property Timer deadlines: Timer {
        interval: 1000; repeat: true; running: Object.keys(root.pending).length > 0
        onTriggered: {
            const next = Object.assign({}, root.pending);
            const expired = [];
            Object.keys(next).forEach(id => { if (Date.now() >= next[id].deadline) { expired.push(next[id]); delete next[id]; } });
            if (expired.length) root.pending = next;
            expired.forEach(request => request.callback(false, "Backend request timed out; retry"));
        }
    }
    property Timer handshake: Timer { interval: 5000; onTriggered: { root.failed(); root.monitor.child.running = false; } }
    property ProcessSupervisor monitor: ProcessSupervisor {
        enabled: Object.keys(root.subscribers).length > 0
        command: [Quickshell.shellPath(".local/bin/vela-backend")]
        stdinEnabled: true
        onRecovered: root.handshake.start()
        onUnavailable: root.failed()
        onLine: data => root.receive(data)
        onDiagnosticLine: data => {
            const library = root.loaderLibrary(data);
            if (library && !root.ready) root.missingLibrary = library;
        }
    }
}
