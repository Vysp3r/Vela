import QtQuick
import QtTest
import "../launcher"
import ".."

TestCase {
    name: "CapturePage"
    visible: true
    when: windowShown
    width: 700
    height: 800
    Theme { id: theme }
    QtObject {
        id: service
        property bool checked: true
        property bool checking: false
        property string unavailableReason: ""
        property bool busy: false
        property bool available: true
        property var capabilities: ({"hyprpicker": true, "setpriv": true, "grim": true, "slurp": true, "wl-copy": true})
        property string mode: "region"
        property int delaySeconds: 0
        property bool copyToClipboard: false
        property bool optionsExpanded: true
        function setOptionsExpanded(value) { optionsExpanded = value; }
        property bool preferencesReady: true
        function setCopyToClipboard(value) { copyToClipboard = value; }
        property string screenshotDirectory: ""
        function setScreenshotDirectory(path) { screenshotDirectory = path; }
        property string error: ""
        property string resultText: ""
        property string savedPath: ""
        property int captures: 0
        function capture() { captures++; }
        function refresh() {}
    }
    ScreenshotToolbar { id: toolbar; visible: true; width: 640; theme: theme; service: service }
    SignalSpy { id: dismissSpy; target: toolbar; signalName: "dismissed" }
    function init() {
        service.optionsExpanded = true;
        service.available = true; service.busy = false; service.error = "";
        service.checking = false; service.checked = true;
        service.unavailableReason = "";
        service.capabilities = {"hyprpicker": true, "setpriv": true, "grim": true, "slurp": true, "wl-copy": true};
        theme.textScale = 1; theme.fontPointSize = 10.5;
        service.captures = 0; toolbar.width = 640; dismissSpy.clear();
        service.mode = "region"; service.delaySeconds = 0; service.copyToClipboard = false;
    }
    function test_collapse() {
        service.copyToClipboard = true;
        const toggle = findChild(toolbar, "captureOptionsToggle");
        const field = findChild(toolbar, "captureFolder");
        field.text = "/tmp/unfinished-folder";
        wait(50);
        const expandedHeight = toolbar.implicitHeight;
        toggle.forceActiveFocus();
        keyClick(Qt.Key_Space);
        verify(!findChild(toolbar, "captureOptions").visible);
        verify(!findChild(toolbar, "captureCopy").visible);
        verify(!field.visible);
        verify(findChild(toolbar, "captureStart").visible);
        wait(50);
        verify(toolbar.implicitHeight < expandedHeight);
        toolbar.visible = false; toolbar.visible = true;
        verify(!findChild(toolbar, "captureOptions").visible);
        toggle.trigger();
        compare(field.text, "/tmp/unfinished-folder");
        verify(service.copyToClipboard);

    }
    function test_folders() {
        const field = findChild(toolbar, "captureFolder");
        field.text = "/tmp/screenshots";
        findChild(toolbar, "captureFolderSave").trigger();
        compare(service.screenshotDirectory, "/tmp/screenshots");
        field.text = ""; field.accepted();
        compare(service.screenshotDirectory, "");
    }
    function test_screenshotSettings() {
        findChild(toolbar, "captureArea").activated(2); compare(service.mode, "desktop");
        findChild(toolbar, "captureDelay").activated(2); compare(service.delaySeconds, 5);
        const copy = findChild(toolbar, "captureCopy");
        verify(copy.visible); copy.checked = true; copy.toggled(); verify(service.copyToClipboard);
        const start = findChild(toolbar, "captureStart");
        verify(start.enabled); start.trigger(); compare(service.captures, 1);
        service.busy = true; verify(!start.enabled);
        service.busy = false; service.available = false; verify(!start.enabled);
        verify(findChild(toolbar, "captureConfiguration") === null);
        toolbar.focusCapture(); keyClick(Qt.Key_Escape); compare(dismissSpy.count, 1);
    }
    function test_layout() {
        verify(findChild(toolbar, "captureKind") === null);
        verify(findChild(toolbar, "recordingArea") === null);
        for (const [size, textScale, pointSize] of [[640, 1, 10.5], [320, 1, 10.5], [320, 1.3, 20]]) {
            theme.textScale = textScale; theme.fontPointSize = pointSize;
            toolbar.width = size; wait(50);
            verify(toolbar.implicitHeight > 0, "Toolbar has a preferred height");
            for (const name of ["captureArea", "captureDelay", "captureStart", "captureCopy", "captureFolder", "captureFolderSave"]) {
                const control = findChild(toolbar, name);
                const position = control.mapToItem(toolbar, 0, 0);
                verify(position.x + control.width <= toolbar.width + 1, name);
            }
            const area = findChild(toolbar, "captureArea");
            const start = findChild(toolbar, "captureStart");
            const label = findChild(start, "statusButtonLabel");
            verify(!label.truncated);
            if (size === 640) compare(area.y, start.y);
            if (textScale > 1) compare(start.width, toolbar.width);
        }
    }
    function test_capability_refresh_and_optional_clipboard() {
        const start = findChild(toolbar, "captureStart");
        const area = findChild(toolbar, "captureArea");
        service.busy = true;
        service.checking = true;
        verify(area.enabled);
        verify(!start.enabled);
        service.busy = false;
        service.checking = false;
        service.capabilities = {"grim": true};
        verify(start.enabled);
        const copy = findChild(toolbar, "captureCopy");
        verify(!copy.enabled);
        service.copyToClipboard = true;
        verify(copy.enabled);
    }
}
