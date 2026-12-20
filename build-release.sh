#!/bin/bash
# Build the LiveCode engine (Release, x86_64) for macOS
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Clear extended attributes on existing app bundle so CodeSign succeeds
APP_PATH="_build/mac/Release/xt7a.app"
if [ -d "$APP_PATH" ]; then
    xattr -cr "$APP_PATH" 2>/dev/null || true
fi
# Remove stale Tools symlink — unsealed root contents break codesigning
if [ -L "$APP_PATH/Tools" ]; then
    rm "$APP_PATH/Tools"
fi

# Compile engine sources that are listed in engine-sources.gypi but missing
# from the generated Xcode project (never regenerated after they were added).
# Inject them into the final link via OTHER_LDFLAGS below.
echo "Compiling engine sources missing from generated project..."
mkdir -p "_build/mac/Release"
EXTRA_LIB="${SCRIPT_DIR}/_build/mac/Release/libextraengine.a"
EXTRA_OBJS=""
rm -f "$EXTRA_LIB"
for src in engine/src/respring.cpp engine/src/mediaexport.cpp engine/src/webdownload.cpp; do
    if [ ! -f "$src" ]; then
        echo "  SKIP: $src (not present)"
        continue
    fi
    obj="/tmp/$(basename "$src" .cpp)_x86_64.o"
    clang++ -arch x86_64 -x c++ -std=c++11 -stdlib=libc++ \
        -fno-exceptions -fno-rtti -fpascal-strings -fno-threadsafe-statics \
        -D_MACOSX -DTARGET_PLATFORM_MACOS_X -D_RELEASE -DNDEBUG -DU_STATIC_IMPLEMENTATION \
        -isysroot "$(xcrun --sdk macosx12.1 --show-sdk-path 2>/dev/null || xcrun --sdk macosx --show-sdk-path)" \
        -mmacosx-version-min=10.15 \
        -I engine/include -I engine/src -I prebuilt/include \
        -I libfoundation/include -I libgraphics/include -I libcore/include \
        -I thirdparty/libgif/include -I thirdparty/libjpeg/include \
        -I thirdparty/libopenssl/include -I thirdparty/libpcre/include \
        -I thirdparty/libpng/include -I thirdparty/libz/include \
        -c "$src" -o "$obj" || { echo "ERROR: Failed to compile $src"; exit 1; }
    EXTRA_OBJS="$EXTRA_OBJS $obj"
    echo "  Compiled: $src"
done
[ -n "$EXTRA_OBJS" ] && ar rcs "$EXTRA_LIB" $EXTRA_OBJS && echo "Created: $EXTRA_LIB"

# Build the engine
xcodebuild -project build-mac/livecode/livecode.xcodeproj \
    -scheme development \
    -configuration Release \
    -arch x86_64 \
    "OTHER_LDFLAGS=-weak_framework AVFoundation $EXTRA_LIB" \
    2>&1 | grep -A2 "error:\|Undefined\|undefined\|BUILD SUCCEEDED\|BUILD FAILED" | grep -v "printf\|Fatal error\|warning" | head -50

# Copy IDE Tools into the app bundle
APP_DIR="${APP_PATH}/Contents"
if [ -d "ide/Tools" ]; then
    if [ -d "$APP_DIR/Tools" ]; then
        chmod -R u+w "$APP_DIR/Tools" 2>/dev/null || true
        rm -rf "$APP_DIR/Tools"
    fi
    cp -R ide/Tools "$APP_DIR/Tools"
    echo "Copied IDE Tools to Release app bundle"
fi

# Generate a proper .icns from the xt7a icon PNG and replace the old-format
# icons (engine/rsrc/LiveCode.icns is icp4-type and renders mangled on modern macOS)
ICON_PNG="${ICON_PNG:-${SCRIPT_DIR}/branding/xt7a-icon.png}"
if [ -f "$ICON_PNG" ]; then
    echo "Generating LiveCode.icns from $ICON_PNG..."
    ICONSET_DIR=$(mktemp -d "${TMPDIR:-/tmp}/xt7a-icon.XXXXXX")/icon.iconset
    mkdir -p "$ICONSET_DIR"
    icon_ok=1
    for s in 16 32 128 256 512; do
        sips -z $s $s "$ICON_PNG" --out "$ICONSET_DIR/icon_${s}x${s}.png" >/dev/null || icon_ok=0
        sips -z $((s*2)) $((s*2)) "$ICON_PNG" --out "$ICONSET_DIR/icon_${s}x${s}@2x.png" >/dev/null || icon_ok=0
    done
    if [ $icon_ok -eq 1 ] && iconutil -c icns "$ICONSET_DIR" -o "${APP_PATH}/Contents/Resources/LiveCode.icns"; then
        cp "${APP_PATH}/Contents/Resources/LiveCode.icns" "${APP_PATH}/Contents/Resources/Standalone.icns"
        echo "Installed generated LiveCode.icns and Standalone.icns"
    else
        echo "WARNING: icon generation failed; keeping existing icns files"
    fi
    rm -rf "$(dirname "$ICONSET_DIR")"
else
    echo "WARNING: icon source not found at $ICON_PNG; keeping existing icns files"
fi

# NOTE: no Tools symlink at app bundle root — unsealed root contents break codesigning

# Re-sign the app bundle so Tools and replaced icons are inside the seal
if [ -d "$APP_PATH" ]; then
    codesign --force --sign - "$APP_PATH" 2>&1 || true
fi

echo "Build and packaging complete"
