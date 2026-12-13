import QtQuick
import Quickshell

Scope {
    id: root
    property string current: ""
    property int duration: 1600
    property int initialDelay: 1000
    property bool initialized: false
    property bool showing: false
    property bool hovered: false
    property string previous: ""
    function reveal() {
        showing = true;
        if (!hovered) hide.restart();
    }
    function dismiss() { hide.stop(); showing = false; }
    onHoveredChanged: {
        if (hovered) hide.stop();
        else if (showing) hide.restart();
    }
    onCurrentChanged: {
        if (initialized && previous && current && previous !== current) reveal();
        previous = current;
    }
    Timer {
        interval: root.initialDelay
        running: true
        onTriggered: { root.previous = root.current; root.initialized = true; }
    }
    Timer { id: hide; interval: root.duration; onTriggered: root.showing = false }
}
