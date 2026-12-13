import QtQuick
import Quickshell
import "../services"
import "../services/WindowLogic.js" as Logic
import "../launcher"
import ".."

ShellRoot {
    id: test
    property var sent: []
    property int activations: 0
    property int closes: 0
    Theme { id: theme }
    QtObject {
        id: handle
        property string appId: "org.example.Editor"
        function activate() { test.activations++; }
        function close() { test.closes++; }
    }
    WindowService {
        id: service
        windows: []
        monitors: [{name: "DP-1"}, {name: "HDMI-A-1"}]
        workspaces: [{id: 1, name: "1", monitor: {name: "DP-1"}}, {id: 2, name: "2", monitor: {name: "HDMI-A-1"}}]
        dispatch: request => { test.sent = test.sent.concat([request]); }
        usingLua: false
    }
    function compare(actual, expected) { if (actual !== expected) throw new Error("WINDOWS_FAIL: " + actual + " != " + expected); }
    function verify(value) { if (!value) throw new Error("WINDOWS_FAIL assertion"); }
    Timer {
        interval: 200; running: true
        onTriggered: {
            test.init(); test.test_staleAndActions();
            test.init(); test.test_dispatchEscaping();
            service.monitors = []; service.windows = []; service.workspaces = [];
            test.verify(!service.available);
            console.log("WINDOWS_PASS"); Qt.quit();
        }
    }
    function init() {
        service.monitors = [{name: "DP-1"}, {name: "HDMI-A-1"}];
        service.workspaces = [{id: 1, name: "1", monitor: {name: "DP-1"}}, {id: 2, name: "2", monitor: {name: "HDMI-A-1"}}];
        service.enabled = false;
        service.windows = [
            {address: "0xabc", title: "Draft notes", wayland: handle, lastIpcObject: {}, monitor: {name: "DP-1"}, workspace: {name: "1"}},
            {address: "0xdef", title: "Terminal", wayland: null, lastIpcObject: {class: "kitty"}, monitor: {name: "HDMI-A-1"}, workspace: {name: "2"}}
        ];
        test.sent = []; test.activations = 0; test.closes = 0;
    }
    function test_staleAndActions() {
        verify(service.activate("0xabc"));
        verify(service.closeWindow("0xabc"));
        compare(test.activations, 1); compare(test.closes, 1);
        verify(!service.activate("0xdef"));
        verify(service.moveWindow("0xabc", "2"));
        compare(test.sent[0], "movetoworkspacesilent 2,address:0xabc");
        verify(!service.moveWindow("0xabc", "missing"));
        service.windows = [];
        verify(!service.activate("0xabc"));
        verify(!service.closeWindow("0xabc"));
        verify(!service.moveWindow("0xabc", "2"));
        compare(test.sent.length, 1);
    }
    function test_dispatchEscaping() {
        compare(Logic.moveRequest("0XABC", {id: -1, name: "special-project"}, false), "movetoworkspacesilent name:special-project,address:0xABC");
        compare(Logic.moveRequest("0xabc", {id: -1, name: "special:notes"}, false), "movetoworkspacesilent special:notes,address:0xabc");
        compare(Logic.moveRequest("bogus", {id: 1, name: "1"}, true), "");
        compare(Logic.moveRequest("0xabc", {id: -1, name: "bad,argument"}, false), "");
        compare(Logic.moveRequest("abc", {id: -1, name: 'notes"\\\n'}, true), 'hl.dsp.window.move({window = "address:0xabc", workspace = "name:notes\\"\\\\\\010", follow = false})');
        verify(service.activateWorkspace("2"));
        compare(test.sent[0], "workspace 2");
        verify(!service.activateWorkspace("gone"));
        service.workspaces = [
            {id: 3, name: "3", monitor: {name: "DP-1"}},
            {name: "Notes", monitor: {name: "DP-1"}},
            {id: 1, name: "1", monitor: {name: "DP-1"}},
            {id: 2, name: "2", monitor: {name: "HDMI-A-1"}},
            {id: -99, name: "special:notes", monitor: {name: "DP-1"}}
        ];
        compare(service.workspacesForMonitor("DP-1").map(w => w.name).join(), "1,3,Notes");
        verify(service.cycleWorkspace("DP-1", "1", -1));
        compare(test.sent[1], "workspace name:Notes");
        verify(service.cycleWorkspace("DP-1", "Notes", 1));
        compare(test.sent[2], "workspace 1");
        verify(!service.cycleWorkspace("HDMI-A-1", "2", 1));
        verify(!service.cycleWorkspace("DP-1", "missing", 1));
        service.usingLua = true;
        verify(service.cycleWorkspace("DP-1", "1", -1));
        compare(test.sent[3], 'hl.dsp.focus({workspace = "name:Notes"})');
    }
}
