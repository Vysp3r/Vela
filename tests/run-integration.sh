#!/bin/sh
# Only the copied notification store and snapshot run here; no live session access.
set -eu
TEST_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
TEST_RUNTIME=$(mktemp -d /tmp/vela-tests.XXXXXX)
trap 'rm -rf "$TEST_RUNTIME"' EXIT
cat > "$TEST_RUNTIME/bus.conf" <<'BUS'
<busconfig><type>session</type><listen>unix:tmpdir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
BUS
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export XDG_RUNTIME_DIR="$TEST_RUNTIME" QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= NO_AT_BRIDGE=1 VELA_ISOLATED_TEST=1
export DBUS_SYSTEM_BUS_ADDRESS=unix:path=/tmp/vela-no-system-bus PIPEWIRE_REMOTE=vela-no-pipewire
WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 timeout --kill-after=5s 120s dbus-run-session --config-file="$TEST_RUNTIME/bus.conf" -- cage -s -- sh "$TEST_DIR/fixture.sh" fixture integration || { tail -30 "$TEST_RUNTIME/integration.log"; exit 1; }
