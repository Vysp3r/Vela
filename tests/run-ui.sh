#!/bin/sh
# Staged UI and fake services only. No live compositor, bus, audio, or actions.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TEST_RUNTIME=$(mktemp -d /tmp/vela-ui.XXXXXX)
trap 'rm -rf "$TEST_RUNTIME"' EXIT
cp -r "$SOURCE/launcher" "$SOURCE/icons" "$SOURCE/osd" "$TEST_RUNTIME/"
# Cage has no layer-shell protocol: host the unchanged card in a test-only
# floating window so geometry, rendering, and keyboard events are meaningful.
sh "$SOURCE/tests/fixture.sh" prepare launcher "$TEST_RUNTIME/launcher/LauncherWindow.qml"
mkdir "$TEST_RUNTIME/services"
mkdir -p "$TEST_RUNTIME/data/applications"
cat > "$TEST_RUNTIME/data/applications/c.desktop" <<'DESKTOP'
[Desktop Entry]
Type=Application
Name=Some audio
Categories=AudioVideo;Audio;
Icon=audio-volume-high
Exec=/bin/true
DESKTOP
cp "$SOURCE"/services/*.qml "$SOURCE"/services/*.js "$SOURCE/services/qmldir" "$TEST_RUNTIME/services/"
sh "$SOURCE/tests/fixture.sh" stage-backend "$TEST_RUNTIME"
cp "$SOURCE/Theme.qml" "$SOURCE/SharedPalette.qml" "$SOURCE/State.qml" "$SOURCE/ParticleWallpaper.qml" "$TEST_RUNTIME/"
cp "${VELA_UI_FIXTURE:-$SOURCE/tests/ui.qml}" "$TEST_RUNTIME/shell.qml"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export HOME="$TEST_RUNTIME/home" XDG_CONFIG_HOME="$TEST_RUNTIME/config" XDG_STATE_HOME="$TEST_RUNTIME/state" XDG_DATA_HOME="$TEST_RUNTIME/data" XDG_CACHE_HOME="$TEST_RUNTIME/cache"
export XDG_RUNTIME_DIR="$TEST_RUNTIME" QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= NO_AT_BRIDGE=1
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/tmp/vela-no-system-bus PIPEWIRE_REMOTE=vela-no-pipewire
if ! WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 dbus-run-session --config-file="$(dirname "$0")/private-session.conf" -- timeout "${VELA_UI_TIMEOUT:-75}" cage -s -- qs -p "$TEST_RUNTIME/shell.qml" > "$TEST_RUNTIME/log" 2>&1; then cat "$TEST_RUNTIME/log"; exit 1; fi
cat "$TEST_RUNTIME/log"
mkdir -p /tmp/vela-ui-evidence
cp "$TEST_RUNTIME"/ui-*.png /tmp/vela-ui-evidence/
grep -q UI_PASS "$TEST_RUNTIME/log"
if grep -E 'UI_FAIL|TypeError|ReferenceError|Unable to assign|Error loading|Binding loop' "$TEST_RUNTIME/log"; then exit 1; fi
[ -z "${VELA_SETTINGS_ROUTES:-}" ] || exit 0
sh "$SOURCE/tests/fixture.sh" prepare ui-check "$TEST_RUNTIME/config/vela/preferences.json" "$TEST_RUNTIME/data/applications"
