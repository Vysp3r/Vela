import QtQuick
import Quickshell
import Quickshell.Services.Mpris
import Quickshell.Services.SystemTray

Scope {
    id: root
    property SetupService setup: SetupService {}
    property var audio: null
    property var network: null
    property var bluetooth: null
    property var brightness: null
    property var night: null
    property var rawRows: []
    readonly property var rows: rawRows.map(row => {
        let status = row.status, detail = row.detail;
        const missing = row.status === "Missing software";
        if(row.key === "night" && night) {
            if(night.applied) {status = "Running";detail = "Vela owns the running color backend. Per-display rendering and HDR need visual verification.";}
            else if(night.error) {status = "Temporarily unavailable";detail = night.error;}
        }
        if(row.key === "media") status = Mpris.players.values.length ? "Available" : "Idle";
        if(row.key === "tray") status = SystemTray.items.values.length ? "Available" : "Idle";
        if(row.key === "audio" && audio) status = audio.ready ? "Available" : "Temporarily unavailable";
        if(row.key === "network" && network) status = network.lastError ? "Temporarily unavailable" : network.status.devices.length ? "Available" : "No hardware detected";
        if(row.key === "bluetooth" && bluetooth) status = !bluetooth.status.available ? (row.status === "Temporarily unavailable" ? "Temporarily unavailable" : "No hardware detected") : bluetooth.status.powered ? "Available" : "Intentionally disabled";
        if(row.key === "brightness" && brightness) {
            if(brightness.busy) status = "Checking…";
            else if(brightness.error) { status = "Temporarily unavailable"; detail = brightness.error; }
            else if(brightness.outputs.length) {
                const count = brightness.outputs.filter(o=>o.available).length;
                status = count === brightness.outputs.length ? "Verified operation" : count ? "Partially available" : "Unsupported or inaccessible";
                detail = "Hardware brightness reads confirmed on " + count + " of " + brightness.outputs.length + " displays. See Settings → Brightness for each output’s result.";
            }
        }
        if (missing) { status = row.status; detail = row.detail; }
        return Object.assign({}, row, {status: status, detail: detail});
    })
    property string error: ""
    property string actionFeedbackKey: ""
    readonly property string actionErrorText: error
    property string selected: ""
    readonly property bool busy: check.process.running
    function refresh() { check.refresh(); if(brightness) brightness.refresh(); }
    function checkDiagnostics() { check.refresh(); }
    function entry(key) { return rows.find(r => r.key === key) || {status: "Not checked", detail: "Open Setup to check requirements."}; }
    Snapshot {
        id: check
        command: [Quickshell.shellPath(".local/bin/vela-backend"), "integration-diagnostics"]
        onUpdated: value => { root.rawRows = value.rows || []; root.error = value.error || ""; }
        onErrorChanged: root.error = error
    }
}
