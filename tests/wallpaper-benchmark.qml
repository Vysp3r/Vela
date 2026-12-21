import QtQuick
import Quickshell

ShellRoot {
    id: root
    property int changes: 0
    property var lastUpdates: ({})
    property var intervals: []
    function update(index) {
        const now = Date.now();
        if (lastUpdates[index]) intervals.push(now - lastUpdates[index]);
        lastUpdates[index] = now;
        changes++;
    }
    Timer {
        interval: 1000; repeat: true; running: true
        onTriggered: console.log("BENCH_INTERVALS", JSON.stringify(root.intervals))
    }
    Variants {
        model: BENCH_MODEL
        FloatingWindow {
            id: surface
            required property var modelData
            implicitWidth: 1920; implicitHeight: 1080; visible: true
            property bool measured: false
            Timer {
                interval: 500; running: true
                onTriggered: {
                    console.log("BENCH_SURFACE", surface.width, surface.height);
                    surface.measured = true;
                }
            }
            Loader {
                anchors.fill: parent
                sourceComponent: BENCH_IMAGE ? image : particles
            }
            Component {
                id: particles
                ParticleWallpaper {
                    onPhaseChanged: root.update(surface.modelData)
                    animated: BENCH_ANIMATED
                    options: ({density: "BENCH_DENSITY", style: "BENCH_STYLE"})
                }
            }
            Component {
                id: image
                WallpaperImage {
                    // Cage resizes floating windows after creation. Production
                    // already knows its output size when it starts decoding.
                    source: surface.measured ? "image.png" : ""
                    layout: "fill"
                    outputSize: Qt.size(surface.width, surface.height)
                    // Identical paths across outputs use the production sharing policy.
                    cache: BENCH_MODEL.length > 1
                    onStatusChanged: if (status === Image.Ready) console.log("BENCH_IMAGE_READY")
                }
            }
        }
    }
}
