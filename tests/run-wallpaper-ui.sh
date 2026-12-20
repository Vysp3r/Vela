#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME=$(mktemp -d /tmp/vela-wallpaper-ui.XXXXXX)
trap 'rm -rf "$RUNTIME"' EXIT
cp -r "$ROOT/launcher" "$ROOT/icons" "$RUNTIME/"
mkdir "$RUNTIME/services"
cp "$ROOT/services/WallpaperService.qml" "$RUNTIME/services/"
cp "$ROOT/services/Backend.qml" "$ROOT/services/ProcessSupervisor.qml" "$ROOT/services/qmldir" "$RUNTIME/services/"
sh "$ROOT/tests/fixture.sh" stage-backend "$RUNTIME"
cp "$ROOT/ParticleWallpaper.qml" "$ROOT/Theme.qml" "$ROOT/SharedPalette.qml" "$RUNTIME/"
sh "$ROOT/tests/fixture.sh" prepare wallpaper-image "$RUNTIME/fixture.png"
sed 's|import "../launcher"|import "launcher"|; s|import "../services"|import "services"|; s|import ".."|import "."|' "$ROOT/tests/wallpaper-ui.qml" > "$RUNTIME/shell.qml"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export XDG_RUNTIME_DIR="$RUNTIME" QT_QPA_PLATFORM=wayland QT_QPA_PLATFORMTHEME= QT_QUICK_BACKEND=software
export XDG_CONFIG_HOME="$RUNTIME/config" XDG_STATE_HOME="$RUNTIME/state" XDG_DATA_HOME="$RUNTIME/data" XDG_CACHE_HOME="$RUNTIME/cache"
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/tmp/vela-no-system-bus
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 dbus-run-session --config-file="$(dirname "$0")/private-session.conf" -- timeout 20 cage -s -- qs -p "$RUNTIME/shell.qml" > "$RUNTIME/log" 2>&1 || { cat "$RUNTIME/log"; exit 1; }
cat "$RUNTIME/log"
grep -q WALLPAPER_UI_PASS "$RUNTIME/log"
! grep -E 'FATAL|FAIL!|TypeError|ReferenceError|Unable to assign|Binding loop' "$RUNTIME/log"
