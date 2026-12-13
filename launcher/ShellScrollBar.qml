import QtQuick
import QtQuick.Controls

ScrollBar {
    id: root
    Accessible.name: orientation === Qt.Vertical ? "Scroll vertically" : "Scroll horizontally"
    Accessible.ignored: !visible
    required property var theme
    policy: ScrollBar.AsNeeded
    interactive: true
    hoverEnabled: true
    // An invisible full-size thumb must not intercept a nested page's scrollbar.
    visible: policy !== ScrollBar.AlwaysOff && (policy === ScrollBar.AlwaysOn || size < 1)
    // Keep pointer input above the Flickable's content item.
    z: 1
    implicitWidth: 10
    minimumSize: 0.08
    padding: 2
    contentItem: Rectangle {
        implicitWidth: 6
        implicitHeight: 24
        radius: width / 2
        color: root.pressed ? root.theme.accent : root.hovered ? root.theme.secondaryText : root.theme.popoverBorder
        opacity: root.size < 1 ? 1 : 0
        Behavior on color { ColorAnimation { duration: root.theme.fastDuration } }
    }
    background: Item {}
}
