#!/bin/sh
# Inject synthetic monitors and session state; never touches the host compositor.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME=$(mktemp -d /tmp/vela-wallpaper-activity.XXXXXX)
trap 'rm -rf "$RUNTIME"' EXIT
mkdir "$RUNTIME/services"
cp "$ROOT/services/WallpaperActivity.qml" "$RUNTIME/services/"
cp "$ROOT/tests/wallpaper-activity.qml" "$RUNTIME/"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qmltestrunner -input "$RUNTIME/wallpaper-activity.qml"
