import QtQuick

Image {
    id: root
    required property string layout
    required property size outputSize
    property real outputScale: 1
    property var pngSize: null
    readonly property bool centered: layout === "center"

    asynchronous: true
    autoTransform: true
    cache: false
    sourceSize: centered ? Qt.size(0, 0)
        : Qt.size(outputSize.width * outputScale, outputSize.height * outputScale)
    sourceClipRect: {
        if (!centered || outputScale !== 1 || !pngSize || outputSize.width <= 0 || outputSize.height <= 0)
            return Qt.rect(0, 0, 0, 0);
        const w = Math.min(pngSize[0], outputSize.width);
        const h = Math.min(pngSize[1], outputSize.height);
        if (w === pngSize[0] && h === pngSize[1]) return Qt.rect(0, 0, 0, 0);
        return Qt.rect(Math.floor((pngSize[0] - w) / 2), Math.floor((pngSize[1] - h) / 2), w, h);
    }
    fillMode: layout === "fit" ? Image.PreserveAspectFit
        : layout === "stretch" ? Image.Stretch : centered ? Image.Pad : Image.PreserveAspectCrop
}
