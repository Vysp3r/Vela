import QtQuick

Item {
    id: root
    readonly property int status: icon.status
    property bool lightTheme: false
    property url iconSource: ""
    Image {
        id: icon
        anchors.fill: parent
        source: root.lightTheme && (String(root.iconSource).startsWith("../icons/") || String(root.iconSource).startsWith(Qt.resolvedUrl("../icons/")))
            ? String(root.iconSource).replace("/icons/", "/icons/light/") : root.iconSource
        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
        fillMode: Image.PreserveAspectFit
        visible: status === Image.Ready
    }
    Image {
        anchors.fill: parent
        source: visible ? "../icons/" + (root.lightTheme ? "light/" : "") + "application-fallback.svg" : ""
        sourceSize: Qt.size(Math.ceil(width * 2), Math.ceil(height * 2))
        fillMode: Image.PreserveAspectFit
        visible: icon.status !== Image.Ready
    }
}
