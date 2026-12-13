pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "../services/SettingsDestinations.js" as Destinations

Flickable {
    id: root
    required property var theme
    property string destination: "appearance"
    property bool narrow: false
    property string expandedCategory: ""
    readonly property bool vertical: true
    readonly property var navigationEntries: Destinations.categories
    readonly property var labels: navigationEntries.map(category => category.title)
    readonly property var rows: navigationEntries.reduce((entries, category) => entries.concat(
        category, category.children.map(child => ({id: child.id, title: child.title, parentId: category.id}))), [])
    signal activated(string destination)
    signal contentFocusRequested()

    clip: true
    contentHeight: entries.implicitHeight
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ShellScrollBar { theme: root.theme }

    function rowIndex(id, parentId) {
        return rows.findIndex(row => row.id === id && row.parentId === parentId);
    }
    function selectedRow(destination) {
        const category = Destinations.categoryFor(destination);
        const page = Destinations.pageFor(destination);
        const child = expandedCategory === category.id ? rowIndex(page, category.id) : -1;
        return child >= 0 ? child : rowIndex(category.id, undefined);
    }
    function reveal(entry) {
        if (!entry || !entry.visible) return;
        const y = entry.mapToItem(entries, 0, 0).y;
        if (y < contentY) contentY = Math.max(0, y);
        else if (y + entry.height > contentY + height)
            contentY = Math.max(0, Math.min(contentHeight - height, y + entry.height - height));
    }
    function ensureVisible() {
        reveal(buttons.itemAt(selectedRow(destination)));
    }
    function focusDestination(destination) {
        buttons.itemAt(selectedRow(destination))?.forceActiveFocus();
    }
    function moveFocus(index, offset) {
        const visibleRows = rows.reduce((indices, row, i) => {
            if (!row.parentId || row.parentId === expandedCategory) indices.push(i);
            return indices;
        }, []);
        const next = (visibleRows.indexOf(index) + offset + visibleRows.length) % visibleRows.length;
        buttons.itemAt(visibleRows[next])?.forceActiveFocus();
    }
    function openCurrentGroup() {
        const category = Destinations.categoryFor(destination);
        expandedCategory = category.children.length ? category.id : "";
        Qt.callLater(ensureVisible);
    }
    function activateRow(row) {
        if (row.children?.length) {
            const alreadyExpanded = expandedCategory === row.id;
            if (narrow || (alreadyExpanded && Destinations.pageFor(destination) === row.defaultPage)) {
                expandedCategory = alreadyExpanded ? "" : row.id;
                return;
            }
            expandedCategory = row.id;
        }
        activated(row.id);
    }
    onDestinationChanged: openCurrentGroup()
    onHeightChanged: Qt.callLater(ensureVisible)
    onWidthChanged: Qt.callLater(ensureVisible)
    onContentHeightChanged: Qt.callLater(ensureVisible)
    onVisibleChanged: if (visible) Qt.callLater(ensureVisible)
    Component.onCompleted: openCurrentGroup()

    Column {
        id: entries
        width: Math.max(0, root.width - root.theme.normal)
        spacing: root.theme.tight
        Repeater {
            id: buttons
            model: root.rows
            SettingsNavigationButton {
                id: entry
                required property var modelData
                required property int index
                readonly property bool child: !!modelData.parentId
                readonly property bool expandable: !!modelData.children?.length
                readonly property bool expanded: expandable && root.expandedCategory === modelData.id

                visible: !child || root.expandedCategory === modelData.parentId
                x: child ? root.theme.normal : 0
                width: entries.width - x
                height: Math.max(root.theme.controlHeight, categoryLabel.implicitHeight + 2 * root.theme.normal)
                objectName: (child ? "settingsSubcategory-" : "settingsCategory-") + modelData.id
                theme: root.theme
                text: modelData.title
                checked: root.selectedRow(root.destination) === index
                Accessible.expandable: expandable
                Accessible.expanded: expanded
                contentItem: Item {
                    Text {
                        id: categoryLabel
                        anchors { left: parent.left; right: entry.expandable ? indicator.left : parent.right; rightMargin: entry.expandable ? root.theme.tight : 0; verticalCenter: parent.verticalCenter }
                        text: entry.text
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        color: entry.checked ? root.theme.accent : entry.child ? root.theme.secondaryText : root.theme.text
                        font.family: root.theme.fontFamily
                        font.pixelSize: root.theme.bodyText
                        font.weight: entry.checked ? Font.DemiBold : Font.Normal
                    }
                    Text {
                        id: indicator
                        visible: entry.expandable
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: "›"
                        rotation: entry.expanded ? 90 : 0
                        color: root.theme.secondaryText
                        font.family: root.theme.fontFamily
                        font.pixelSize: root.theme.headingText
                        Accessible.ignored: true
                    }
                }
                onClicked: root.activateRow(modelData)
                onActiveFocusChanged: if (activeFocus) root.reveal(entry)
                Keys.onDownPressed: root.moveFocus(index, 1)
                Keys.onUpPressed: root.moveFocus(index, -1)
                Keys.onRightPressed: {
                    if (expandable) {
                        root.expandedCategory = modelData.id;
                        buttons.itemAt(index + 1)?.forceActiveFocus();
                    } else {
                        root.contentFocusRequested();
                    }
                }
                Keys.onLeftPressed: event => {
                    if (child) buttons.itemAt(root.rowIndex(modelData.parentId, undefined))?.forceActiveFocus();
                    else if (expanded) root.expandedCategory = "";
                    else event.accepted = false;
                }
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
                        buttons.itemAt(event.key === Qt.Key_Home ? 0 : buttons.count - 1)?.forceActiveFocus();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        root.activateRow(modelData);
                        event.accepted = true;
                    }
                }
            }
        }
    }
}
