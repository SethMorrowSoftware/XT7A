#!/bin/bash
###############################################################################
# package-mac32.sh
#
# Package the built LiveCode-Community.app into a DMG for distribution.
#
# Usage:
#   bash package-mac32.sh              # Package Release build
#   bash package-mac32.sh debug        # Package Debug build
###############################################################################
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONFIGURATION="${1:-Release}"
BUILD_DIR="_build/mac32"
APP_PATH="${BUILD_DIR}/${CONFIGURATION}/LiveCode-Community.app"
DMG_NAME="LiveCodeCommunity-7_1_4-Mac-32bit.dmg"
DMG_PATH="${BUILD_DIR}/${DMG_NAME}"

if [ ! -d "$APP_PATH" ]; then
    echo "ERROR: App bundle not found at $APP_PATH"
    echo "Run build-mac32.sh first."
    exit 1
fi

echo "=== Packaging ${CONFIGURATION} build into DMG ==="
echo "  App: $APP_PATH"
echo "  DMG: $DMG_PATH"
echo ""

# Clear extended attributes
xattr -cr "$APP_PATH" 2>/dev/null || true

# Create a temporary DMG folder
DMG_STAGING="${BUILD_DIR}/dmg-staging"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"

# Copy the app into the staging folder
cp -R "$APP_PATH" "$DMG_STAGING/"

# Create a symlink to /Applications for drag-and-drop install
ln -s /Applications "$DMG_STAGING/Applications"

# Create the DMG
rm -f "$DMG_PATH"
hdiutil create \
    -volname "LiveCode Community 7.1.4" \
    -srcfolder "$DMG_STAGING" \
    -ov \
    -format UDZO \
    "$DMG_PATH"

if [ $? -ne 0 ]; then
    echo "ERROR: DMG creation failed"
    rm -rf "$DMG_STAGING"
    exit 1
fi

# Clean up staging
rm -rf "$DMG_STAGING"

echo ""
echo "=== DMG created ==="
echo "  Path: $DMG_PATH"
echo "  Size: $(du -h "$DMG_PATH" | cut -f1)"
echo ""
echo "Verify:"
hdiutil verify "$DMG_PATH" 2>&1
