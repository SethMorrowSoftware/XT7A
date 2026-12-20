#!/bin/bash
# OXT Lite 7's Haiku build script. The build now lives in tools/build-haiku.sh
# (see BUILDING.md); this runs it (see its --help).
exec "$(dirname "${BASH_SOURCE[0]}")/tools/build-haiku.sh" "$@"
