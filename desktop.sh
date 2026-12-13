#!/bin/sh
set -eu
root=$(dirname "$(readlink -f "$0")")
exec "$root/.local/bin/vela-backend" desktop "$root" "$@"
