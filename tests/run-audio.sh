#!/bin/sh
# Private PipeWire/PulseAudio servers and virtual devices only.
set -eu
exec sh "$(dirname "$0")/fixture.sh" fixture audio
