pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls

Item {
    id: root
    required property var theme
    required property var labels
    property var itemNames: []
    property int currentIndex: 0
    property real availableWidth: parent ? parent.width : 0
    property real breakpoint: theme.settingsSidebarBreakpoint
    readonly property bool vertical: availableWidth >= breakpoint
    signal activated(int index)
    width: vertical ? theme.settingsSidebarWidth : availableWidth
    height: vertical ? (parent ? parent.height : 0) : theme.controlHeight

    function itemAt(index) { return sections.itemAt(index); }
    function reveal(index) {
        const button = itemAt(index);
        if (!button) return;
        if (vertical) {
            if (button.y < viewport.contentY) viewport.contentY = button.y;
            else if (button.y + button.height > viewport.contentY + viewport.height)
                viewport.contentY = button.y + button.height - viewport.height;
            viewport.contentY = Math.max(0, Math.min(viewport.contentY, viewport.contentHeight - viewport.height));
        } else {
            if (button.x < viewport.contentX) viewport.contentX = button.x;
            else if (button.x + button.width > viewport.contentX + viewport.width)
                viewport.contentX = button.x + button.width - viewport.width;
            viewport.contentX = Math.max(0, Math.min(viewport.contentX, viewport.contentWidth - viewport.width));
        }
    }
    function select(index) {
        activated(index);
        const button = itemAt(index);
        if (button) button.forceActiveFocus();
        reveal(index);
    }
    function revealCurrent() { revealTimer.restart(); }
    Timer { id: revealTimer; interval: 0; onTriggered: root.reveal(root.currentIndex) }
    onCurrentIndexChanged: revealCurrent()
    onWidthChanged: revealCurrent()
    onHeightChanged: revealCurrent()
    onVerticalChanged: { viewport.contentX = 0; viewport.contentY = 0; revealCurrent(); }
    Component.onCompleted: revealCurrent()

    Flickable {
        id: viewport
        objectName: "settingsNavigationViewport"
        anchors.fill: parent
        clip: true
        contentWidth: Math.max(width, sectionLayout.implicitWidth)
        contentHeight: Math.max(height, sectionLayout.implicitHeight)
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ShellScrollBar { theme: root.theme; policy: root.vertical ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }
        Grid {
            id: sectionLayout
            columns: root.vertical ? 1 : Math.max(1, sections.count)
            rowSpacing: root.theme.tight
            columnSpacing: root.theme.tight
            Repeater {
                id: sections
                model: root.labels
                SettingsNavigationButton {
                    required property int index
                    required property string modelData
                    objectName: root.itemNames[index] || ""
                    theme: root.theme
                    width: root.vertical ? root.width - root.theme.normal : Math.max(112 * root.theme.uiScale, implicitWidth)
                    text: modelData
                    checked: root.currentIndex === index
                    onClicked: root.select(index)
                    onActiveFocusChanged: if (activeFocus) root.reveal(index)
                    function moveSection(offset) { root.select((index + offset + sections.count) % sections.count); }
                    Keys.onDownPressed: event => { if (root.vertical) moveSection(1); else event.accepted = false; }
                    Keys.onUpPressed: event => { if (root.vertical) moveSection(-1); else event.accepted = false; }
                    Keys.onRightPressed: event => { if (!root.vertical) moveSection(1); else event.accepted = false; }
                    Keys.onLeftPressed: event => { if (!root.vertical) moveSection(-1); else event.accepted = false; }
                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Home) { root.select(0); event.accepted = true; }
                        else if (event.key === Qt.Key_End) { root.select(sections.count - 1); event.accepted = true; }
                    }
                }
            }
        }
    }
    Rectangle {
        visible: root.vertical
        anchors { top: parent.top; bottom: parent.bottom; right: parent.right }
        width: 1
        color: root.theme.border
    }
}
