// Manual live probe: opens a temporary layer-shell text field for three seconds.
// Uses no Vela components, settings, or services. Run only for focus diagnostics.
import QtQuick
import QtQuick.Controls
import Quickshell
ShellRoot {
    PanelWindow {
        anchors { top: true; bottom: true; left: true; right: true }
        focusable: visible
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        id: surface
        visible: true
        implicitWidth: 300; implicitHeight: 100
        TextField { id: input; anchors.centerIn: parent; placeholderText: "Temporary focus check"; focus: true }
    }
    property int step: 0
    Timer {
        interval: 250; running: true; repeat: true
        onTriggered: {
            if (step % 4 === 0) input.forceActiveFocus();
            else if (step % 4 === 1) input.focus = false;
            else if (step % 4 === 2) surface.visible = false;
            else surface.visible = true;
            if (++step === 12) Qt.quit();
        }
    }
}
