#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
if [ -n "${VELA_TEST_TOOLS:-}" ]; then
    exec "$VELA_TEST_TOOLS" --root "$ROOT" "$@"
fi
exec "$ROOT/scripts/vela-tools" "$@"
