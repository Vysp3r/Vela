import "../services"
import "../launcher"
import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

PanelWindow {
    id: root
    PopupMonitor { id: popupMonitor }
    screen: popupMonitor.screen
    required property var theme
    property bool show: false
    property bool ready: false
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var microphone: Pipewire.defaultAudioSource
    property bool showingMicrophone: false
    readonly property var currentAudio: showingMicrophone ? microphone : sink
    readonly property bool muted: !!currentAudio && !!currentAudio.audio && currentAudio.audio.muted
    readonly property real level: currentAudio && currentAudio.audio ? currentAudio.audio.volume : 0
    FadeVisibility { id: visibilityState; theme: root.theme; shown: root.show }
    visible: visibilityState.presenting
    focusable: false
    mask: Region {}
    aboveWindows: true
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    anchors { bottom: true }
    implicitWidth: indicator.implicitWidth
    implicitHeight: indicator.implicitHeight + theme.section

    PwObjectTracker { objects: [root.sink, root.microphone] }
    Timer { interval: 1500; running: true; onTriggered: root.ready = true }
    Timer { id: hideTimer; interval: 1800; onTriggered: root.show = false }
    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumesChanged() { root.flash(false) }
        function onMutedChanged() { root.flash(false) }
    }
    Connections {
        target: root.microphone ? root.microphone.audio : null
        function onMutedChanged() { root.flash(true) }
    }
    function flash(microphoneEvent) {
        if (!ready) return;
        popupMonitor.select();
        showingMicrophone = microphoneEvent;
        show = true;
        hideTimer.restart();
    }
    LevelIndicator {
        id: indicator
        theme: root.theme
        opacity: visibilityState.opacity
        anchors.fill: parent
        anchors.bottomMargin: root.theme.section
        muted: root.muted
        percent: Math.round(100 * root.level)
        iconName: root.showingMicrophone
            ? (muted ? "microphone-sensitivity-muted-symbolic" : "audio-input-microphone-symbolic")
            : root.theme.volumeIcon(root.level, muted)
        label: root.showingMicrophone ? (muted ? "Microphone muted" : "Microphone")
            : (muted ? "Volume muted" : "Volume")
    }
}
