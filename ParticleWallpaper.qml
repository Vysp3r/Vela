pragma ComponentBehavior: Bound
import QtQuick

// Scene-graph dots: no browser, Canvas texture upload, blur or pairwise links.
Rectangle {
    id: root
    color: "#000000"
    clip: true
    property bool animated: true
    readonly property bool running: visible && animated && width > 0 && height > 0
    property var options: ({})
    readonly property bool starry: options.style === "starry"
    readonly property int particleCount: options.density === "sparse" ? 24 : options.density === "dense" ? 96 : 48
    readonly property real speed: options.speed === "slow" ? 0.5 : options.speed === "fast" ? 2 : 1
    readonly property color particleColor: /^#[0-9a-fA-F]{6}$/.test(options.color || "") ? options.color : options.color === "white" ? "#c0c0c0" : options.color === "warm" ? "#ccb89a" : "#aab8cc"
    readonly property real dotScale: Math.max(0.55, Math.min(1.5, Math.min(width, height) / 1080))
    readonly property real margin: 12 * dotScale
    readonly property real spanX: width + 2 * margin
    readonly property real spanY: height + 2 * margin
    readonly property real fadeDistance: 24 * dotScale
    property real phase: 0

    // Stable, independent samples avoid diagonal bands and reshuffling on edits.
    function sample(index: int, salt: int): real {
        const value = Math.sin((index + 1) * 127.1 + salt * 311.7) * 43758.5453;
        return value - Math.floor(value);
    }
    function wrap(value: real, span: real): real {
        const remainder = value % span;
        return remainder < 0 ? remainder + span : remainder;
    }

    // Keep the native frame lifecycle: an independent timer would continue
    // changing the scene even when the compositor stops requesting frames.
    // Only update particle geometry at most 30 times per second.
    property real frameBudget: 0
    function advanceFrame(seconds: real): void {
        if (!Number.isFinite(seconds)) return;
        frameBudget += Math.max(0, Math.min(seconds, 0.05));
        if (frameBudget < 1 / 30) return;
        phase += Math.min(frameBudget, 0.05) * speed;
        frameBudget = 0;
    }
    function updateParticles(model: var): void {
        const currentPhase = phase;
        const count = model.count;
        for (let i = 0; i < count; ++i) {
            const particle = model.itemAt(i);
            if (particle) particle.place(currentPhase);
        }
    }
    function refreshParticles(): void { updateParticles(particles); }
    onPhaseChanged: refreshParticles()
    onWidthChanged: Qt.callLater(refreshParticles)
    onHeightChanged: Qt.callLater(refreshParticles)
    onOptionsChanged: Qt.callLater(refreshParticles)
    FrameAnimation {
        running: root.running
        onRunningChanged: root.frameBudget = 0
        onTriggered: root.advanceFrame(frameTime)
    }
    Repeater {
        id: particles
        model: root.particleCount
        delegate: Rectangle {
            required property int index
            readonly property real depth: root.sample(index, 1)
            readonly property real originX: root.sample(index, 2) * root.spanX
            readonly property real originY: root.sample(index, 3) * root.spanY
            readonly property real offset: root.sample(index, 4) * Math.PI * 2
            readonly property real direction: root.sample(index, 5) * Math.PI * 2
            readonly property real velocity: (0.6 + depth * 1.4) * (root.starry ? 0.5 : 1)
            readonly property real directionX: (root.starry ? Math.cos(direction) * 3 : 2) * root.dotScale
            readonly property real directionY: (root.starry ? Math.sin(direction) * 3 : -3) * root.dotScale
            readonly property real sway: (8 + depth * 18) * root.dotScale
            readonly property real brightness: root.starry ? 0.35 + depth * 0.5 : 0.2 + depth * 0.4
            readonly property real twinkleRate: 0.35 + depth * 0.3
            width: (root.starry ? 1.2 + depth * 2.2 : 1.4 + depth * 3.2) * root.dotScale
            height: width
            radius: root.starry ? width / 2 : root.options.shape === "square" || root.options.shape === "diamond" ? 0 : width / 2
            rotation: !root.starry && root.options.shape === "diamond" ? 45 : 0
            antialiasing: true
            color: root.particleColor
            // Nearer motes are larger, brighter and faster. Fade at the boundary
            // so wrapping never exposes a sudden arrival or departure.
            // Stars drift more slowly and twinkle on independent cycles.
            // Compute one pose per step rather than propagating phase through
            // drift, x/y, edge-distance and opacity binding chains.
            function place(phase: real): void {
                const drift = phase * velocity;
                const px = root.wrap(originX + drift * directionX
                           + Math.sin(drift * 0.035 + offset) * sway, root.spanX) - root.margin;
                const py = root.wrap(originY + drift * directionY
                           + Math.cos(drift * 0.025 + offset) * sway, root.spanY) - root.margin;
                const edge = Math.min(px + width / 2, py + height / 2,
                                      root.width - px - width / 2, root.height - py - height / 2);
                const light = root.starry ? brightness * (0.72 + 0.28 * Math.sin(phase * twinkleRate + offset)) : brightness;
                x = px; y = py;
                opacity = light * Math.max(0, Math.min(1, edge / root.fadeDistance));
            }
            Component.onCompleted: place(root.phase)
        }
    }
}
