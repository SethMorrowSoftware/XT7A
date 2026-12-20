#!/bin/bash
# Resolve project root (this script lives in <root>/prebuilt/)
SCRIPT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SRV_PROJ="${SCRIPT_DIR}/build-win-x86/livecode/engine/server.vcxproj"
sed -i 's|ws2_32.lib;|ws2_32.lib;wldap32.lib;|g' "$SRV_PROJ"
echo "Added wldap32.lib to server.vcxproj"
grep 'wldap32' "$SRV_PROJ" | head -2
