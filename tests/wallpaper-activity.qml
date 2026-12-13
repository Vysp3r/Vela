import QtQuick
import QtTest
import "services"

TestCase {
    name: "WallpaperActivity"
    QtObject {
        id: mockBackend
        property int subscribers: 0
        signal state(string name, var data)
        signal unavailable(string name)
        function acquire(name) { subscribers++; }
        function release(name) { subscribers--; }
    }
    QtObject { id: testWorkspace }
    QtObject { id: otherWorkspace }
    QtObject {
        id: testMonitor
        property string name: "fixture"
        property var activeWorkspace: testWorkspace
        property var lastIpcObject: ({specialWorkspace: {id: 0}})
    }
    QtObject {
        id: window
        property var monitor: testMonitor
        property var workspace: testWorkspace
        property var lastIpcObject: ({fullscreen: 0})
    }
    WallpaperActivity { id: activity; backend: mockBackend; monitors: [testMonitor]; windows: [window] }
    function init() {
        activity.enabled = false; testMonitor.activeWorkspace = testWorkspace;
        testMonitor.lastIpcObject = {specialWorkspace: {id: 0}};
        window.lastIpcObject = {fullscreen: 0};
    }
    function test_session_and_subscription_lifecycle() {
        compare(mockBackend.subscribers, 0); activity.enabled = true;
        compare(mockBackend.subscribers, 1); verify(activity.animate("fixture"));
        mockBackend.state("animation", {locked: true, active: true}); verify(!activity.animate("fixture"));
        mockBackend.state("animation", {locked: false, active: false}); verify(!activity.animate("fixture"));
        mockBackend.state("animation", {locked: false, active: true}); verify(activity.animate("fixture"));
        mockBackend.state("animation", {locked: true}); mockBackend.unavailable("animation"); verify(activity.animate("fixture"));
        activity.enabled = false; compare(mockBackend.subscribers, 0);
        mockBackend.state("animation", {locked: true}); verify(!activity.sessionPaused);
    }
    function test_fullscreen_is_per_visible_workspace() {
        activity.enabled = true;
        window.lastIpcObject = {fullscreen: 1}; verify(activity.animate("fixture"));
        window.lastIpcObject = {fullscreen: 2}; verify(!activity.animate("fixture"));
        verify(activity.animate("another-output"));
        testMonitor.activeWorkspace = otherWorkspace; verify(activity.animate("fixture"));
        testMonitor.activeWorkspace = testWorkspace; verify(!activity.animate("fixture"));
        testMonitor.lastIpcObject = {specialWorkspace: {id: -99}}; verify(activity.animate("fixture"));
        testMonitor.lastIpcObject = {specialWorkspace: {id: 0}}; activity.windows = [];
        verify(activity.animate("fixture")); activity.windows = [window];
    }
    function cleanup() { activity.enabled = false; }
}
