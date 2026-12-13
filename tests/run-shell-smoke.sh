#!/bin/sh
# Full composition, disconnected host services, no saved preferences or hardware actions.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE=${VELA_SMOKE_SOURCE:-$SOURCE}
TEST_RUNTIME=$(mktemp -d /tmp/vela-smoke.XXXXXX)
trap 'rm -rf "$TEST_RUNTIME"' EXIT
cp -r "$SOURCE/launcher" "$SOURCE/services" "$SOURCE/notifications" "$SOURCE/osd" "$SOURCE/icons" "$TEST_RUNTIME/"
cp "$SOURCE/shell.qml" "$SOURCE/Theme.qml" "$SOURCE/State.qml" "$SOURCE/SharedPalette.qml" "$SOURCE/ParticleWallpaper.qml" "$TEST_RUNTIME/"
sh "$(dirname "$0")/fixture.sh" prepare shell-smoke "$TEST_RUNTIME"
sh "$(dirname "$0")/fixture.sh" stage-backend "$TEST_RUNTIME"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export HOME="$TEST_RUNTIME/home" XDG_CONFIG_HOME="$TEST_RUNTIME/config" XDG_STATE_HOME="$TEST_RUNTIME/state" XDG_DATA_HOME="$TEST_RUNTIME/data" XDG_CACHE_HOME="$TEST_RUNTIME/cache"
export XDG_RUNTIME_DIR="$TEST_RUNTIME" XDG_CONFIG_HOME="$TEST_RUNTIME/config" QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= NO_AT_BRIDGE=1
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/tmp/vela-no-system-bus PIPEWIRE_REMOTE=vela-no-pipewire
if ! WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 dbus-run-session --config-file="$(dirname "$0")/private-session.conf" -- timeout 8 cage -s -- qs -p "$TEST_RUNTIME/shell.qml" > "$TEST_RUNTIME/log" 2>&1; then cat "$TEST_RUNTIME/log";exit 1;fi
cat "$TEST_RUNTIME/log"
grep -q ROOT_SMOKE_PASS "$TEST_RUNTIME/log"
if grep -q 'Reloading configuration' "$TEST_RUNTIME/log"; then exit 1; fi
if grep -E 'TypeError|ReferenceError|Unable to assign|Error loading|Failed to load configuration|Binding loop' "$TEST_RUNTIME/log";then exit 1;fi
