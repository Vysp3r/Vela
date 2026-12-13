import QtQuick

NumberAnimation {
    id: root
    required property var theme
    property: "opacity"
    from: 0
    to: 1
    duration: theme.pageDuration
    easing.type: Easing.OutCubic
    onDurationChanged: if (duration === 0 && running) complete()

    function reveal() {
        if (duration > 0) restart();
    }
}
