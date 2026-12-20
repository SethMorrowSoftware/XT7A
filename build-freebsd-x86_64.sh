#!/bin/bash
# OXT Lite 7's FreeBSD build script. The build now lives in tools/build-freebsd.sh
# (see BUILDING.md); this runs it (see its --help).
exec "$(dirname "${BASH_SOURCE[0]}")/tools/build-freebsd.sh" "$@"
