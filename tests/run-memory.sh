#!/bin/sh
# Production UI with private services and a software renderer; no host actions.
set -eu
SOURCE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
FIXTURE=$(mktemp /tmp/vela-memory-fixture.XXXXXX.qml)
IMAGE=$(mktemp /tmp/vela-memory-image.XXXXXX.png)
trap 'rm -f "$FIXTURE" "$IMAGE"' EXIT
sh "$SOURCE/tests/fixture.sh" prepare memory "$FIXTURE" "$IMAGE"
VELA_MEMORY_IMAGE="$IMAGE" VELA_UI_FIXTURE="$FIXTURE" VELA_SETTINGS_ROUTES=1 VELA_UI_TIMEOUT=90 sh "$SOURCE/tests/run-ui.sh"
