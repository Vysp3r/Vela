import QtQuick

// Input ownership and privacy are independent of this short presentation lifetime.
Item {
    id: root
    required property var theme
    property bool shown: false
    property bool immediate: false
    readonly property bool instant: immediate || !theme || theme.reducedMotion
    readonly property bool presenting: shown || opacity > 0
    opacity: 0
    function update() {
        fade.stop();
        const destination = shown ? 1 : 0;
        // Reversing a partial fade should not take another full transition.
        const duration = instant ? 0 : Math.round(theme.pageDuration * Math.abs(destination - opacity));
        if (!duration) {
            opacity = destination;
            return;
        }
        fade.to = destination;
        fade.duration = duration;
        fade.start();
    }
    onShownChanged: update()
    onInstantChanged: if (instant) update()
    Component.onCompleted: update()
    NumberAnimation {
        id: fade
        target: root; property: "opacity"
        easing.type: Easing.OutCubic
    }
}
