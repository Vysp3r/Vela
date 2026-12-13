import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Scope {
    id: root
    property var microphoneTestNode: null
    readonly property real microphoneLevel: microphonePeak.peak
    function startMicrophoneTest(node) { microphoneTestNode = node && node.ready && node.audio ? node : null; }
    function stopMicrophoneTest() { microphoneTestNode = null; }
    PwNodePeakMonitor {
        id: microphonePeak
        node: root.microphoneTestNode
        enabled: !!root.microphoneTestNode && root.microphoneTestNode.ready
    }
    property var outputTestNode: null
    readonly property bool outputTesting: outputTest.busy
    property string outputTestError: ""
    function startOutputTest(node) {
        if (!ready || busy || !node || !outputs.includes(node) || !node.ready || !node.audio) return;
        outputTestNode = node;
        outputTestError = "";
        if (node.audio.muted || node.audio.volume <= 0) {
            const fix = node.audio.muted ? "Unmute this output before testing." : "Raise this output’s volume before testing.";
            outputTestError = node === sink ? fix : fix + " Use this device to open its volume controls.";
            return;
        }
        const serial = (node.properties || {})["object.serial"];
        outputTest.start({action: "test", serial: String(serial || "")});
    }
    function stopOutputTest() {
        outputTestNode = null;
        outputTestError = "";
        outputTest.cancel();
    }
    property var preferences: null
    function run(args) {
        actionError = "";
        action.start({name: args[1], profile: args[2]});
    }
    function applicationKey(node) {
        const props = node.properties || {};
        for (const key of ["application.id", "pipewire.access.portal.app_id", "application.process.binary", "application.name"])
            if (typeof props[key] === "string" && props[key].trim()) return key + ":" + props[key];
        return "";
    }
    function groupApplications(nodes) {
        const groups = [];
        const byKey = {};
        nodes.forEach((node, index) => {
            const key = applicationKey(node) || "unidentified:" + (node.id === undefined ? index : node.id);
            if (!byKey[key]) {
                const props = node.properties || {};
                const group = {key: key, name: props["application.name"] || node.description || node.name || "Application", streams: []};
                byKey[key] = group;
                groups.push(group);
            }
            byKey[key].streams.push(node);
        });
        groups.forEach(group => {
            // Capture clients may advertise names such as "Chromium input".
            // Prefer the playback client's application name, independent of node order.
            const playback = group.streams.find(node => streamDirection(node) === "output"
                && !!(node.properties || {})["application.name"]);
            if (playback) group.name = playback.properties["application.name"];
        });
        return groups;
    }
    function genericStreamName(node) {
        const name = String((node.properties || {})["media.name"] || "").trim();
        return !name || /^(audiostream|recordstream|playback|recording|capture|stream)$/i.test(name.replace(/[\s_-]/g, ""));
    }
    function streamName(node, index, peers = []) {
        const name = String((node.properties || {})["media.name"] || "").trim();
        if (!genericStreamName(node)) return name;
        const direction = streamDirection(node);
        const label = direction === "input" ? "Audio recording" : "Audio playback";
        const matching = peers.filter(n => genericStreamName(n) && streamDirection(n) === direction);
        const ordinal = peers.slice(0, index + 1).filter(n => genericStreamName(n) && streamDirection(n) === direction).length;
        return matching.length > 1 ? label + " " + ordinal : label;
    }
    function streamDirection(node) {
        const mediaClass = (node.properties || {})["media.class"];
        if (mediaClass === "Stream/Output/Audio") return "output";
        if (mediaClass === "Stream/Input/Audio") return "input";
        // Quickshell 0.3.1 marks AudioOutStream with Sink and AudioInStream with Source.
        return node.isSink ? "output" : "input";
    }
    onInputsChanged: if (microphoneTestNode && !inputs.includes(microphoneTestNode)) stopMicrophoneTest()
    onOutputsChanged: if (outputTestNode && !outputs.includes(outputTestNode)) stopOutputTest()
    onSourceChanged: stopMicrophoneTest()
    property var cards: []
    function cardFor(node) {
        if (!node || node.isStream || !node.properties || node.properties["device.id"] === undefined) return null;
        return cards.find(c => c.deviceId === String(node.properties["device.id"])) || null;
    }
    function inactiveCards(isOutput) {
        const activeNodes = isOutput ? outputs : inputs;
        return cards.filter(c => (isOutput ? c.hasOutput : c.hasInput)
            && !activeNodes.some(n => { const card = cardFor(n); return card && card.name === c.name; }));
    }
    // Serialize profile changes and tests so cancellation drops the test worker.
    readonly property bool busy: action.busy || outputTesting
    property string actionError: ""
    property string monitorError: ""
    readonly property string lastError: actionError || Backend.errors.audio || Backend.error || monitorError
    function deviceName(node) {
        const card = cardFor(node);
        return (preferences && (preferences.audioNames[node.name] || (card && preferences.audioNames[card.name])))
            || node.description || node.name || "Audio device";
    }
    function rename(node, name) { if (preferences) preferences.setAudioName(node.name, name); }
    function refresh() { if (Backend.states.audio) cards = ready ? Backend.states.audio.cards : []; }
    function setProfile(card, profile) {
        if (busy || !ready) return;
        run(["profile", card.name, profile]);
    }
    onReadyChanged: if (ready) { refresh(); } else { stopMicrophoneTest(); stopOutputTest(); cards = []; }
    Component.onCompleted: { Backend.acquire("audio"); refresh(); }
    Component.onDestruction: Backend.release("audio")
    Connections {
        target: Backend
        function onState(name, data) { if (name === "audio") { root.cards = root.ready ? data.cards : []; } }
        function onAvailable(name) { if (name === "audio") { root.monitorError = ""; root.refresh(); } }
        function onUnavailable(name) { if (name === "audio") root.monitorError = "Audio helpers unavailable; reconnecting…"; }
    }
    BackendOperation {
        id: action
        subsystem: "audio_actions"
        method: "audio.action"
        onFinished: (ok, error, data) => {
            root.actionError = ok ? "" : error || "Could not change audio profile";
            root.refresh();
        }
    }
    BackendOperation {
        id: outputTest
        subsystem: "audio_actions"
        method: "audio.action"
        timeout: 6000
        onFinished: (ok, error) => {
            if (ok) root.outputTestNode = null;
            else if (root.outputTestNode) root.outputTestError = error || "Could not play the test sound.";
        }
    }

    readonly property bool ready: Pipewire.ready
    readonly property var nodes: Pipewire.nodes.values
    readonly property var outputs: nodes.filter(n => n.audio && !n.isStream && n.isSink)
    readonly property var inputs: nodes.filter(n => n.audio && !n.isStream && !n.isSink)
    readonly property var streams: nodes.filter(n => n.audio && n.isStream)
    readonly property var sink: Pipewire.defaultAudioSink
    // WirePlumber may expose only the configured source until capture starts.
    readonly property var source: Pipewire.defaultAudioSource || Pipewire.preferredDefaultAudioSource
    readonly property string summary: !ready ? "Audio unavailable" : sink ? deviceName(sink) + (sink.audio && sink.audio.muted ? " · Muted" : "") : "No output device"
    PwObjectTracker { objects: [root.sink, root.source].filter(node => !!node) }
    function nodesForTab(tab) {
        return tab === 0 ? outputs : tab === 1 ? inputs : streams;
    }
    function select(node) {
        if (!node || !node.ready || node.isStream) return;
        if (node.isSink) Pipewire.preferredDefaultAudioSink = node;
        else Pipewire.preferredDefaultAudioSource = node;
    }
}
