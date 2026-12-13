#!/bin/sh
# Reuse disconnected composition mocks, but keep production route normalization.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FIXTURE=$(mktemp /tmp/vela-settings-fixture.XXXXXX.qml)
trap 'rm -f "$FIXTURE"' EXIT
sh "$SOURCE/tests/fixture.sh" prepare settings-navigation "$FIXTURE"
VELA_UI_FIXTURE="$FIXTURE" VELA_SETTINGS_ROUTES=1 VELA_UI_TIMEOUT=90 sh "$SOURCE/tests/run-ui.sh"
