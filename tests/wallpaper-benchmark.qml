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
            Timer {
                interval: 500; running: true
                onTriggered: console.log("BENCH_SURFACE", surface.width, surface.height)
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
                Image {
                    source: "image.png"; cache: false; asynchronous: true
                    sourceSize: Qt.size(width, height); fillMode: Image.PreserveAspectCrop
                    onStatusChanged: if (status === Image.Ready) console.log("BENCH_IMAGE_READY")
                }
            }
        }
    }
}
