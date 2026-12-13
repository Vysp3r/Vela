import QtQuick
import QtQuick.Shapes

Item {
    id: root
    objectName: "nowPlayingHeader"
    required property var theme
    required property var mediaService
    required property date now
    implicitHeight: Math.max(clock.implicitHeight, mediaArea.visible ? mediaArea.implicitHeight : 0)
    height: implicitHeight

    Column {
        id: clock
        spacing: root.theme.tight
        Text { textFormat: Text.PlainText; font.family: root.theme.fontFamily; text: Qt.formatDateTime(root.now, "h:mm AP"); color: root.theme.text; font.pixelSize: root.theme.clockText; font.weight: Font.DemiBold }
        Text { textFormat: Text.PlainText; font.family: root.theme.fontFamily; text: Qt.formatDateTime(root.now, "dddd, MMMM d"); color: root.theme.secondaryText; font.pixelSize: root.theme.captionText }
    }
    Item {
        id: mediaArea
        anchors { top: parent.top; right: parent.right }
        visible: root.mediaService.available && root.width > clock.implicitWidth + 220
        width: Math.max(0, Math.min(root.theme.mediaHeaderMaximumWidth,
            root.width - clock.implicitWidth - root.theme.major,
            Math.ceil(Math.max(trackTitle.implicitWidth, trackArtist.implicitWidth)) + artwork.width + root.theme.normal))
        implicitHeight: summary.height
        Item {
            id: summary
            width: parent.width
            height: clock.implicitHeight
            Column {
                anchors { left: parent.left; right: artwork.left; rightMargin: root.theme.normal; verticalCenter: parent.verticalCenter }
                spacing: root.theme.tight
                Text {
                    id: trackTitle
                    objectName: "nowPlayingTitle"
                    textFormat: Text.PlainText
                    font.family: root.theme.fontFamily
                    width: parent.width
                    text: root.mediaService.player ? root.mediaService.title || root.mediaService.player.identity : ""
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                    color: root.theme.text
                    font.pixelSize: root.theme.headingText + 3
                    font.weight: Font.DemiBold
                }
                Text {
                    id: trackArtist
                    textFormat: Text.PlainText
                    font.family: root.theme.fontFamily
                    width: parent.width
                    text: root.mediaService.player ? root.mediaService.artist : ""
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                    color: root.theme.secondaryText
                    font.pixelSize: root.theme.captionText
                }
            }
            Rectangle {
                id: artwork
                anchors.right: parent.right
                width: summary.height
                height: summary.height
                radius: root.theme.cardRadius
                color: root.theme.view
                Image {
                    id: artImage
                    anchors.fill: parent
                    visible: !!source
                    source: root.visible && root.Window.window && root.Window.window.visible && root.mediaService.player ? root.mediaService.player.trackArtUrl : ""
                    asynchronous: true
                    sourceSize: Qt.size(Math.ceil(artwork.width * 2), Math.ceil(artwork.height * 2))
                    fillMode: Image.PreserveAspectCrop
                    clip: true
                }
                Shape {
                    anchors.fill: parent
                    visible: !!artImage.source
                    ShapePath {
                        strokeColor: "transparent"
                        fillColor: root.theme.window
                        fillRule: ShapePath.OddEvenFill
                        PathRectangle {
                            width: artwork.width
                            height: artwork.height
                        }
                        PathRectangle {
                            width: artwork.width
                            height: artwork.height
                            radius: artwork.radius
                        }
                    }
                }
                Text {
                    font.family: root.theme.fontFamily
                    anchors.centerIn: parent
                    visible: artImage.status !== Image.Ready
                    text: "♫"
                    color: root.theme.secondaryText
                    font.pixelSize: 26
                }
            }
        }
    }
}
