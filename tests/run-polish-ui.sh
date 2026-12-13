#!/bin/sh
# Task-focused responsiveness and UI regression checks with private mock services.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FIXTURE=$(mktemp /tmp/vela-polish-fixture.XXXXXX.qml)
trap 'rm -f "$FIXTURE"' EXIT
sh "$SOURCE/tests/fixture.sh" prepare polish "$FIXTURE"
VELA_UI_FIXTURE="$FIXTURE" VELA_SETTINGS_ROUTES=1 VELA_UI_TIMEOUT=90 sh "$SOURCE/tests/run-ui.sh"
