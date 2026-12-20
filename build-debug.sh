#!/bin/bash
# Build the LiveCode engine (Debug, x86_64) for macOS
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Clear extended attributes on existing app bundle so CodeSign succeeds
APP_PATH="_build/mac/Debug/xt7a.app"
if [ -d "$APP_PATH" ]; then
    xattr -cr "$APP_PATH" 2>/dev/null || true
fi

# Build the engine
xcodebuild -project build-mac/livecode/livecode.xcodeproj \
    -scheme development \
    -configuration Debug \
    -arch x86_64 \
    2>&1 | grep "error:\|Undefined\|undefined\|BUILD SUCCEEDED\|BUILD FAILED" | grep -v "printf\|Fatal error\|warning" | head -30

# Copy IDE Tools into the app bundle
APP_DIR="${APP_PATH}/Contents"
if [ -d "ide/Tools" ]; then
    if [ -d "$APP_DIR/Tools" ]; then
        chmod -R u+w "$APP_DIR/Tools" 2>/dev/null || true
        rm -rf "$APP_DIR/Tools"
    fi
    cp -R ide/Tools "$APP_DIR/Tools"
    echo "Copied IDE Tools to Debug app bundle"
fi

# Create symlink at app bundle root for startup stack path resolution
# (the embedded Environment.rev expects Tools at app.app/Tools, not app.app/Contents/Tools)
APP_ROOT="${APP_PATH}"
if [ -d "$APP_DIR/Tools" ] && [ ! -e "$APP_ROOT/Tools" ]; then
    ln -s Contents/Tools "$APP_ROOT/Tools"
    echo "Created Tools symlink at app bundle root"
fi

echo "Build and packaging complete"
