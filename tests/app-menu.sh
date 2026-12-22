#!/usr/bin/env bash
set -euo pipefail
runner=${QMLTESTRUNNER:-/usr/lib/qt6/bin/qmltestrunner}
fixture=$(mktemp -d)
trap 'rm -rf "$fixture"' EXIT
export XDG_DATA_HOME="$fixture/user" XDG_DATA_DIRS="$fixture/system" QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=generic QT_QUICK_BACKEND=software
mkdir -p "$fixture/bin" "$XDG_DATA_HOME/applications" "$XDG_DATA_DIRS/applications"
for dir in "$XDG_DATA_HOME" "$XDG_DATA_DIRS"; do
    touch "$dir/applications/Vela's 100% #fixture.desktop"
done
touch "$XDG_DATA_DIRS/applications/vela-system-fixture.desktop"
PATH="$fixture/bin" "$runner" -input tests/tst_app_menu.qml
ln -s /usr/bin/false "$fixture/bin/exo-desktop-item-edit"
ln -s /usr/bin/false "$fixture/bin/vela-editor-fixture"
PATH="$fixture/bin" "$runner" -input tests/tst_app_menu.qml
