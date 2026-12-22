#!/usr/bin/env bash
# Run from the checkout in disposable scratch storage. No desktop bus or activation.
set -euo pipefail
: "${TMPDIR:?set a private temporary directory}"
export CARGO_TARGET_DIR="$TMPDIR/build"
cargo test ${PROFILE_FLAG:-} --locked --manifest-path backend/Cargo.toml -p vela-email-notifier
MONITOR_TEST=$(cargo test ${PROFILE_FLAG:-} --locked --manifest-path backend/Cargo.toml -p vela-email-notifier --test monitor --no-run --message-format=json | jq -r 'select(.target.name=="monitor" and .executable).executable')
export MONITOR_TEST
unset DISPLAY WAYLAND_DISPLAY DBUS_SESSION_BUS_ADDRESS GNOME_KEYRING_CONTROL HYPRLAND_INSTANCE_SIGNATURE
export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data" XDG_CACHE_HOME="$TMPDIR/cache" XDG_RUNTIME_DIR="$TMPDIR/run"
export DBUS_SYSTEM_BUS_ADDRESS="unix:path=$TMPDIR/none"
mkdir -m700 -p "$HOME" "$XDG_RUNTIME_DIR" "$XDG_DATA_HOME"
openssl req -x509 -newkey rsa:2048 -nodes -subj /CN=localhost -addext subjectAltName=DNS:localhost -days 1 -keyout "$TMPDIR/key" -out "$TMPDIR/cert" 2>/dev/null
export SSL_CERT_FILE="$TMPDIR/cert"
dbus-run-session --config-file=tests/private-session.conf -- bash -ec '
    printf "synthetic" | gnome-keyring-daemon --foreground --unlock --components=secrets --control-directory="$XDG_RUNTIME_DIR/keyring" &
    daemon=$!
    trap "kill $daemon 2>/dev/null || true; wait $daemon || true" EXIT
    sleep 0.5
    kill -0 "$daemon"
    export VELA_PRIVATE_MAIL_TEST=yes
    "$MONITOR_TEST" --ignored --nocapture
'
