pragma ComponentBehavior: Bound
import QtQuick
import QtCore

ShellMenu {
    id: root
    required property var entry
    signal modifyRequested(var argv)

    // Resolve on demand so package changes take effect without restarting Vela.
    function editCommand() {
        if (!entry || entry.kind || entry.unavailable || !entry.id || /[\/\x00\r\n]/.test(entry.id))
            return [];
        const editor = StandardPaths.findExecutable("exo-desktop-item-edit").toString();
        if (!editor.startsWith("file:///")) return [];
        const file = StandardPaths.locate(StandardPaths.ApplicationsLocation, entry.id + ".desktop").toString();
        if (!file.startsWith("file:///")) return [];
        return [decodeURIComponent(editor.slice(7)), decodeURIComponent(file.slice(7))];
    }

    property ShellMenuItem modifyItem: null
    onAboutToShow: {
        const available = editCommand().length > 0;
        if (available && !modifyItem) {
            modifyItem = modifyAction.createObject(null);
            addItem(modifyItem);
        } else if (!available && modifyItem) {
            removeItem(modifyItem);
            modifyItem = null;
        }
    }
    Component {
        id: modifyAction
        ShellMenuItem {
            theme: root.theme
            text: "Modify"
            onTriggered: {
                const argv = root.editCommand();
                if (argv.length) root.modifyRequested(argv);
            }
        }
    }
}
