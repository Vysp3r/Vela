#!/bin/sh
# Render only notification presentation in a private compositor and bus.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
TEST_RUNTIME=$(mktemp -d /tmp/vela-notification-ui.XXXXXX)
trap 'rm -rf "$TEST_RUNTIME"' EXIT
mkdir "$TEST_RUNTIME/notifications"
cp "$SOURCE/notifications/NotificationCard.qml" "$TEST_RUNTIME/notifications/"
mkdir "$TEST_RUNTIME/launcher"
cp "$SOURCE/launcher/StatusButton.qml" "$SOURCE/launcher/AppIcon.qml" "$SOURCE/launcher/ShellToolTip.qml" "$TEST_RUNTIME/launcher/"
cp -r "$SOURCE/icons" "$TEST_RUNTIME/"
cp "$SOURCE/Theme.qml" "$SOURCE/SharedPalette.qml" "$TEST_RUNTIME/"
cp "$SOURCE/tests/notification-ui.qml" "$TEST_RUNTIME/shell.qml"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export XDG_RUNTIME_DIR="$TEST_RUNTIME" QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= NO_AT_BRIDGE=1
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/tmp/vela-no-system-bus PIPEWIRE_REMOTE=vela-no-pipewire
if ! WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 dbus-run-session --config-file="$(dirname "$0")/private-session.conf" -- timeout 15 cage -s -- qs -p "$TEST_RUNTIME/shell.qml" > "$TEST_RUNTIME/log" 2>&1; then cat "$TEST_RUNTIME/log"; exit 1; fi
cat "$TEST_RUNTIME/log"
grep -q NOTIFICATION_UI_PASS "$TEST_RUNTIME/log"
if grep -E 'UI_FAIL|TypeError|ReferenceError|Unable to assign|Error loading|Binding loop' "$TEST_RUNTIME/log"; then exit 1; fi
mkdir -p /tmp/vela-ui-evidence
cp "$TEST_RUNTIME"/notification-*.png /tmp/vela-ui-evidence/
