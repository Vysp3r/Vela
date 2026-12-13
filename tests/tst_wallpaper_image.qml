import QtQuick
import QtTest
import "../osd"

Item {
    width: 60
    height: 40
    // A 9×7 PNG with red, green and blue regions exposes off-by-one crops.
    readonly property url testImage: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAkAAAAHCAMAAADtRZdSAAAACVBMVEX/AAAA/wAAAP8tSs2KAAAAGElEQVQI12NgQAKMjIwIFhMTEx4WAwoAAAS0ACLNi7WhAAAAAElFTkSuQmCC"
    id: root

    Image {
        id: original
        width: cropped.width
        height: cropped.height
        source: root.testImage
        fillMode: Image.Pad
    }

    WallpaperImage {
        id: cropped
        x: 20
        width: 4
        height: 4
        layout: "center"
        outputSize: Qt.size(width, height)
        pngSize: [9, 7]
        source: root.testImage
    }

    TestCase {
        name: "WallpaperImage"
        when: windowShown

        function test_center_crop_data() {
            return [{tag: "both axes", width: 4, height: 4},
                    {tag: "one axis", width: 9, height: 4},
                    {tag: "fully visible", width: 10, height: 8}];
        }

        function test_center_crop(row) {
            cropped.width = row.width;
            cropped.height = row.height;
            tryCompare(cropped, "status", Image.Ready);
            compare(cropped.paintedWidth, Math.min(row.width, 9));
            compare(cropped.paintedHeight, Math.min(row.height, 7));
            const expected = grabImage(original);
            const actual = grabImage(cropped);
            for (let y = 0; y < row.height; ++y)
                for (let x = 0; x < row.width; ++x)
                    compare(actual.pixel(x, y), expected.pixel(x, y));
        }

        function test_hidpi_leaves_centering_to_qt() {
            cropped.outputScale = 2;
            tryCompare(cropped, "status", Image.Ready);
            compare(cropped.paintedWidth, 9);
            compare(cropped.paintedHeight, 7);
            cropped.outputScale = 1;
        }
    }
}
