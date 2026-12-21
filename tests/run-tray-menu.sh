#!/bin/sh
# Real Qt DBusMenu exporter and Quickshell watcher on a private Wayland session.
set -eu
cd "$(dirname "$0")/.."
base=$(mktemp -d)
trap 'rm -rf "$base"' EXIT
cp -r launcher services icons Theme.qml SharedPalette.qml tests/fixtures/tray-app.qml "$base/"
cp tests/tray-menu.qml "$base/shell.qml"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export HOME="$base" XDG_RUNTIME_DIR="$base" XDG_CONFIG_HOME="$base/config" XDG_CACHE_HOME="$base/cache" XDG_DATA_HOME="$base/data"
export QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= NO_AT_BRIDGE=1
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/tmp/vela-no-system-bus
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
dbus-run-session --config-file=tests/private-session.conf -- timeout -k 2 15 cage -s -- qs -p "$base/shell.qml" >"$base/log" 2>&1 || { cat "$base/log"; exit 1; }
cat "$base/log"
grep -q TRAY_MENU_PASS "$base/log"
if grep -E 'TypeError|ReferenceError|Unable to assign|Binding loop|Error:' "$base/log"; then exit 1; fi
