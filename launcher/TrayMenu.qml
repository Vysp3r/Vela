pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic as Basic
import Quickshell

// Keep parent openers alive while browsing a submenu. One overlay avoids
// crossing the launcher surface boundary or creating another focus grab.
Basic.Popup {
    id: root
    required property var theme
    required property QsMenuHandle handle
    popupType: Basic.Popup.Item
    modal: true
    dim: false
    focus: true
    padding: theme.tight
    margins: theme.normal
    width: Math.min(280 * theme.uiScale * theme.textScale, Math.max(0, parent.Window.width - 2 * margins))
    height: Math.min(Math.min(pages.implicitHeight, 10 * theme.controlHeight) + 2 * padding,
                     Math.floor(parent.Window.height / 2), Math.max(0, parent.Window.height - 2 * margins))
    x: (parent.width - width) / 2
    y: -height - theme.tight
    background: Rectangle {
        radius: root.theme.controlRadius
        color: root.theme.popover
        border.color: root.theme.popoverBorder
    }
    onAboutToShow: pages.push(page, { sourceMenu: handle }, Basic.StackView.Immediate)
    onHandleChanged: if (visible) close()
    onClosed: pages.clear(Basic.StackView.Immediate)
    contentItem: Basic.StackView {
        id: pages
        focus: true
        implicitHeight: currentItem ? currentItem.implicitHeight : root.theme.controlHeight
    }

    function back() {
        if (pages.depth > 1) pages.pop(Basic.StackView.Immediate);
        else close();
    }

    Component {
        id: page
        ListView {
            id: list
            required property QsMenuHandle sourceMenu
            readonly property bool nested: Basic.StackView.index > 0
            readonly property var entries: opener.children.values
            readonly property bool hasToggles: entries.some(entry => entry && entry.buttonType !== QsMenuButtonType.None)
            readonly property bool hasIcons: entries.some(entry => entry && !!entry.icon)
            onSourceMenuChanged: if (!sourceMenu) root.close()
            implicitHeight: Math.max(root.theme.controlHeight, contentHeight)
            clip: true
            focus: true
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: false
            Accessible.role: Accessible.PopupMenu
            Basic.ScrollBar.vertical: Basic.ScrollBar {}
            QsMenuOpener { id: opener; menu: list.sourceMenu }
            // A null first row gives touch and mouse users a way back.
            model: nested ? [null].concat(entries) : entries
            function selectable(index) {
                const entry = model[index];
                return (nested && index === 0) || (!!entry && entry.enabled && !entry.isSeparator);
            }
            function step(start, direction) {
                for (let i = 1; i <= count; ++i) {
                    const target = (start + direction * i + count) % count;
                    if (selectable(target)) {
                        currentIndex = target;
                        positionViewAtIndex(target, ListView.Contain);
                        return;
                    }
                }
                currentIndex = -1;
            }
            onCountChanged: step(nested ? 0 : -1, 1)
            function choose(index, submenuOnly) {
                if (!selectable(index)) return;
                const entry = model[index];
                if (!entry) {
                    if (!submenuOnly) root.back();
                } else if (entry.hasChildren) {
                    pages.push(page, {sourceMenu: entry}, Basic.StackView.Immediate);
                } else if (!submenuOnly) {
                    entry.triggered();
                    root.close();
                }
            }
            Keys.onUpPressed: step(currentIndex, -1)
            Keys.onDownPressed: step(currentIndex, 1)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Home) step(-1, 1);
                else if (event.key === Qt.Key_End) step(0, -1);
                else return;
                event.accepted = true;
            }
            Keys.onLeftPressed: root.back()
            Keys.onRightPressed: choose(currentIndex, true)
            Keys.onEscapePressed: root.back()
            Keys.onReturnPressed: choose(currentIndex, false)
            Keys.onEnterPressed: choose(currentIndex, false)
            Keys.onSpacePressed: choose(currentIndex, false)

            delegate: ShellMenuItem {
                id: row
                required property var modelData
                required property int index
                readonly property bool separator: !!modelData && modelData.isSeparator
                readonly property bool radio: !!modelData && modelData.buttonType === QsMenuButtonType.RadioButton
                readonly property bool toggle: radio || (!!modelData && modelData.buttonType === QsMenuButtonType.CheckBox)
                theme: root.theme
                width: list.width
                height: separator ? theme.normal : implicitHeight
                enabled: list.selectable(index)
                focusPolicy: Qt.NoFocus
                highlighted: enabled && ListView.isCurrentItem
                text: modelData ? modelData.text : "Back"
                onHoveredChanged: if (hovered && enabled) list.currentIndex = index
                onClicked: list.choose(index, false)
                Accessible.role: separator ? Accessible.Separator : radio ? Accessible.RadioButton
                    : toggle ? Accessible.CheckBox : Accessible.MenuItem
                Accessible.name: text
                Accessible.description: modelData && modelData.hasChildren ? "Submenu" : ""
                Accessible.focusable: enabled
                Accessible.focused: highlighted && list.activeFocus
                Accessible.checkable: toggle
                Accessible.checked: toggle && modelData.checkState === Qt.Checked
                Accessible.checkStateMixed: toggle && modelData.checkState === Qt.PartiallyChecked
                Accessible.onPressAction: list.choose(index, false)
                contentItem: Row {
                    spacing: root.theme.tight
                    visible: !row.separator
                    Item {
                        visible: list.hasToggles
                        width: root.theme.iconSize
                        height: width
                        anchors.verticalCenter: parent.verticalCenter
                        Rectangle {
                            anchors.centerIn: parent
                            visible: row.toggle
                            width: Math.min(parent.width, root.theme.bodyText + 2)
                            height: width
                            radius: row.radio ? width / 2 : root.theme.controlRadius / 2
                            border.color: row.Accessible.checked ? root.theme.accent : root.theme.secondaryText
                            color: row.Accessible.checked ? root.theme.accent : "transparent"
                            Text {
                                anchors.centerIn: parent
                                font.family: root.theme.fontFamily
                                font.pixelSize: root.theme.bodyText
                                font.bold: true
                                color: row.Accessible.checked ? root.theme.window : label.color
                                text: !row.toggle ? "" : row.modelData.checkState === Qt.PartiallyChecked ? "−"
                                    : !row.Accessible.checked ? "" : row.radio ? "•" : "✓"
                            }
                        }
                    }
                    AppIcon {
                        id: icon
                        visible: list.hasIcons
                        opacity: row.modelData && row.modelData.icon ? 1 : 0
                        iconSource: opacity ? row.modelData.icon : ""
                        lightTheme: root.theme.lightTheme
                        width: root.theme.iconSize
                        height: width
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        id: label
                        width: row.availableWidth - arrow.width - (root.theme.iconSize + root.theme.tight)
                            * (Number(list.hasToggles) + Number(icon.visible)) - root.theme.tight
                        anchors.verticalCenter: parent.verticalCenter
                        font: row.font
                        text: row.text
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        color: row.enabled ? root.theme.text : root.theme.disabledText
                    }
                    Text {
                        id: arrow
                        anchors.verticalCenter: parent.verticalCenter
                        font: row.font
                        color: label.color
                        text: !row.modelData ? "‹" : row.modelData.hasChildren ? "›" : ""
                    }
                }
                Rectangle {
                    visible: row.separator
                    anchors.centerIn: parent
                    width: row.availableWidth
                    height: 1
                    color: root.theme.border
                }
            }
        }
    }
}
