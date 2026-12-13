#!/usr/bin/env bash
set -euo pipefail
VELA_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec "$VELA_ROOT/scripts/vela-tools" uninstall "$@"
