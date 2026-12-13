#!/bin/sh
# Reuse Vela's package/development binary locations without a runtime Python worker.
set -eu
source_root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)
if [ "$source_root" = /usr/share/quickshell/vela ]; then
    binary=/usr/lib/vela/vela-backend
else
    key=$(printf %s "$source_root" | sha256sum | cut -c 1-16)
    binary="${XDG_DATA_HOME:-$HOME/.local/share}/vela/development/$key/vela-backend"
    [ -x "$binary" ] || binary="$source_root/.local/bin/vela-backend"
fi
exec "$binary" xwayland-scale "$@"
