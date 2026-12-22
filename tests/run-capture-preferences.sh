#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
RUNTIME=$(mktemp -d /tmp/vela-capture-prefs.XXXXXX)
trap 'rm -rf "$RUNTIME"' EXIT
mkdir "$RUNTIME/services"
cp "$ROOT/services/Email.js" "$ROOT/services/Preferences.qml" "$ROOT/services/CaptureService.qml" "$ROOT/services/PopupMonitor.qml" "$RUNTIME/services/"
cp "$ROOT/services/Backend.qml" "$ROOT/services/ProcessSupervisor.qml" "$ROOT/services/qmldir" "$RUNTIME/services/"
mkdir "$RUNTIME/launcher" "$RUNTIME/osd"
cp "$ROOT/launcher/StatusButton.qml" "$ROOT/launcher/AppIcon.qml" "$ROOT/launcher/ShellToolTip.qml" "$ROOT/launcher/FadeVisibility.qml" "$RUNTIME/launcher/"
# Offscreen Qt has no layer-shell backend. Keep the popup's controls and bindings.
sed -E -e 's/^PanelWindow \{/FloatingWindow {/' -e '/WlrLayershell\./d' \
    -e '/^    (aboveWindows:|exclusionMode:|anchors \{)/d' \
    "$ROOT/osd/CaptureOsd.qml" > "$RUNTIME/osd/CaptureOsd.qml"
cp "$ROOT/Theme.qml" "$ROOT/SharedPalette.qml" "$RUNTIME/"
mkdir "$RUNTIME/icons"
cp "$ROOT/icons/application-fallback.svg" "$RUNTIME/icons/"
cp "$ROOT/tests/capture-preferences.qml" "$RUNTIME/shell.qml"
mkdir -p "$RUNTIME/.local/bin"
VELA_CAPTURE_FIXTURE_BACKEND=$(sh "$ROOT/tests/fixture.sh" backend-artifact)
export VELA_CAPTURE_FIXTURE_BACKEND
cat > "$RUNTIME/.local/bin/vela-backend" <<'FIXTURE'
#!/bin/sh
if [ "$1" = preferences ]; then
    if [ "${VELA_TEST_LOADER_FAILURE:-}" = true ]; then
        echo '/SECRET/vela-backend: error while loading shared libraries: libexample.so.3: cannot open shared object file' >&2
        exit 127
    fi
    exec "$VELA_CAPTURE_FIXTURE_BACKEND" "$@"
fi
IFS= read -r request
case "$request" in
    *'"capabilities"'*) echo '{"capabilities":{"grim":true}}' ;;
    *)
        if [ "$VELA_TEST_SAVE" = true ]; then
            echo '{"path":"/mount/WebDAV share #1/Screenshot.png","copied":false}'
        else
            echo '{"cancelled":true}'
        fi
        ;;
esac
FIXTURE
chmod +x "$RUNTIME/.local/bin/vela-backend"
unset WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE
export XDG_RUNTIME_DIR="$RUNTIME" XDG_CONFIG_HOME="$RUNTIME/config" XDG_STATE_HOME="$RUNTIME/state"
export QT_QPA_PLATFORM=offscreen QT_QPA_PLATFORMTHEME=
VELA_TEST_LOADER_FAILURE=true timeout 5 qs -p "$RUNTIME/shell.qml" > "$RUNTIME/log" 2>&1 || { cat "$RUNTIME/log"; exit 1; }
grep -q PREFERENCES_LOADER_PASS "$RUNTIME/log" || { cat "$RUNTIME/log"; exit 1; }
test ! -e "$XDG_CONFIG_HOME/vela/preferences.json"
for choice in true false; do
    for saving in true false; do
        VELA_TEST_COPY="$choice" VELA_TEST_SAVE="$saving" timeout 5 qs -p "$RUNTIME/shell.qml" > "$RUNTIME/log" 2>&1 || { cat "$RUNTIME/log"; exit 1; }
        cat "$RUNTIME/log"
        grep -q CAPTURE_PREFERENCES_PASS "$RUNTIME/log"
        test "$(stat -c '%a' "$XDG_CONFIG_HOME/vela/preferences.json")" = 600
        ! grep -E 'TypeError|ReferenceError|Unable to assign|Binding loop|FAIL' "$RUNTIME/log"
    done
done
