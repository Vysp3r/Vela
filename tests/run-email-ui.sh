#!/usr/bin/env bash
set -euo pipefail
: "${TMPDIR:?use disposable storage}" "${VELA_TEST_BACKEND:?build Vela first}"
stage="$TMPDIR/mail-ui"
mkdir -m700 -p "$stage/.local/bin" "$stage/home" "$stage/run"
cp -r launcher services icons osd Theme.qml SharedPalette.qml ParticleWallpaper.qml State.qml "$stage/"
ln -s "$VELA_TEST_BACKEND" "$stage/.local/bin/vela-backend"
# Stub only the child. No real Secret Service, account or network request.
cat > "$stage/.local/bin/vela-email-notifier" <<'STUB'
#!/bin/sh
while read -r line; do
    case "$line" in *"save"*|*"remove"*) echo '{"reply":true,"error":null}' ;; esac
done
STUB
chmod +x "$stage/.local/bin/vela-email-notifier"
VELA_SETTINGS_ROUTES=1 sh tests/fixture.sh prepare launcher "$stage/launcher/LauncherWindow.qml"
sed '/    property bool checking: false/,$d' tests/ui.qml > "$stage/shell.qml"
cat tests/email.inc >> "$stage/shell.qml"
unset DISPLAY WAYLAND_DISPLAY HYPRLAND_INSTANCE_SIGNATURE GNOME_KEYRING_CONTROL
export HOME="$stage/home" XDG_CONFIG_HOME="$stage/config" XDG_DATA_HOME="$stage/data" XDG_STATE_HOME="$stage/state" XDG_CACHE_HOME="$stage/cache" XDG_RUNTIME_DIR="$stage/run"
export QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software QT_QPA_PLATFORMTHEME= NO_AT_BRIDGE=1
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$stage/none" PIPEWIRE_REMOTE=vela-no-pipewire
export WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1
dbus-run-session --config-file=tests/private-session.conf -- timeout 28 cage -s -- qs -p "$stage/shell.qml" > "$stage/log" 2>&1 || { tail -60 "$stage/log"; exit 1; }
grep -E 'MAIL_|TypeError|ReferenceError|Unable to assign|Error loading|Binding loop|Email' "$stage/log" || true
grep -q MAIL_PASS "$stage/log"
if grep -Eq 'MAIL_FAIL|TypeError|ReferenceError|Unable to assign|Error loading|Binding loop' "$stage/log"; then exit 1; fi
jq -e '.email.accounts | length == 2 and all(.[]; has("password")|not)' "$stage/config/vela/preferences.json"
if [[ -n ${1:-} ]]; then cp "$stage"/{panel,popup,preferences,editor}.png "$1/"; fi
