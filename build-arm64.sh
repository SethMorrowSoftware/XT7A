#!/bin/bash
###############################################################################
# build-arm64.sh
#
# Build LiveCode 7.1.4 engine for ARM64 (Apple Silicon) macOS.
#
# This script runs on an ARM Mac (macOS 11+) with a modern Xcode.
# It uses prebuilt ARM64 thirdparty libraries from the LiveCode 9.6.3
# project (copied locally to thirdparty/ARM-libraries-arm64)
#
# This script does NOT interfere with other build processes:
#   - Uses separate build dirs: _build/mac-arm64, _cache/mac-arm64
#   - Backs up and restores engine/src/ and prebuilt/lib/mac/ after build
#   - Does not modify any project files permanently
#
# Approach:
#   The thirdparty sub-projects (libskia, libgif, etc.) are hardcoded to
#   ARCHS=x86_64 and contain x86 assembly. We cannot build them for arm64.
#   Instead, we:
#   1. Build only the non-thirdparty targets (kernel, etc.) for arm64
#   2. Use prebuilt arm64 .a files from 9.6.3 for thirdparty libraries
#   3. Manually link the app binary with clang++
#   4. Manually assemble the app bundle
#
# Usage:
#   bash build-arm64.sh              # Release build
#   bash build-arm64.sh debug        # Debug build
###############################################################################

set -u

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONFIGURATION="${1:-Release}"
USE_ASAN=false
case "$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')" in
    release) CONFIGURATION="Release" ;;
    debug)   CONFIGURATION="Debug" ;;
    sanitize) CONFIGURATION="Debug"; USE_ASAN=true ;;
    *)
        echo "ERROR: Invalid configuration '$CONFIGURATION'. Use 'Release', 'Debug', or 'sanitize'."
        exit 1
        ;;
esac

if [ "$USE_ASAN" = true ]; then
    ASAN_FLAGS="OTHER_CFLAGS='-fsanitize=address -fno-omit-frame-pointer' OTHER_CPLUSPLUSFLAGS='-fsanitize=address -fno-omit-frame-pointer' OTHER_LDFLAGS='-fsanitize=address'"
    ASAN_LINK="-fsanitize=address -fno-omit-frame-pointer"
    echo "*** AddressSanitizer enabled ***"
else
    ASAN_FLAGS=""
    ASAN_LINK=""
fi

# Source for ARM64 prebuilt libraries
ARM_LIBS_SOURCE="thirdparty/ARM-libraries-arm64"
ARM_BUNDLES_SOURCE="thirdparty/ARM-libraries-arm64/ARM bundles"

# Separate build/cache dirs (absolute paths for Xcode to prevent cross-project cache confusion)
BUILD_DIR="_build/mac-arm64"
CACHE_DIR="_cache/mac-arm64"
ABS_BUILD_DIR="${SCRIPT_DIR}/${BUILD_DIR}"
ABS_CACHE_DIR="${SCRIPT_DIR}/${CACHE_DIR}"
APP_PATH="${BUILD_DIR}/${CONFIGURATION}/xt7a.app"

# Xcode project
XCODE_PROJECT="build-mac/livecode/engine/engine.xcodeproj"

# Backup locations
PREBUILT_BACKUP="_prebuilt_backup_$(date +%s)"
SRC_BACKUP="_src_backup_$(date +%s)"

# ARM64 source overrides (files with ARM-specific changes)
ARM_SRC_DIR="engine/src-arm64"
SRC_DIR="engine/src"

# Files to swap from src-arm64/ -> src/ during build
ARM_SRC_FILES="mac-core.mm mac-window.mm deploy_macosx.cpp dskmac.cpp desktop-menu.cpp"

# Skia opts files to swap (x86 SSE2 -> arm64 NEON/none)
SKIA_OPTS_DIR="thirdparty/libskia/src/opts"
SKIA_OPTS_ARM64_DIR="thirdparty/libskia/src/opts-arm64"
SKIA_OPTS_FILES="opts_check_mac.cpp morphology_opts_check_mac.cpp opts_check_arm.cpp SkBitmapFilter_opts_SSE2.cpp SkBitmapProcState_opts_SSE2.cpp SkBlitRect_opts_SSE2.cpp SkBlitRow_opts_SSE2.cpp SkBlurImage_opts_SSE2.cpp SkMorphology_opts_SSE2.cpp SkUtils_opts_SSE2.cpp"

# Non-thirdparty targets to build (these don't depend on x86-only code)
ENGINE_TARGETS="kernel kernel-development encode_environment_stack encode_errors encode_version security-community quicktime_stubs libopenssl_stubs"
LIBOPENSSL_PROJECT="build-mac/livecode/thirdparty/libopenssl/libopenssl.xcodeproj"

# Separate library targets (in their own sub-projects)
LIB_TARGETS="libfoundation libgraphics"
LIB_PROJECTS="build-mac/livecode/libfoundation/libfoundation.xcodeproj build-mac/livecode/libgraphics/libgraphics.xcodeproj"

# Thirdparty targets to build from source for arm64 (override ARCHS=x86_64)
THIRDPARTY_TARGETS="libskia libgif libjpeg libpcre libpng libz"
THIRDPARTY_PROJECTS="build-mac/livecode/thirdparty/libskia/libskia.xcodeproj build-mac/livecode/thirdparty/libgif/libgif.xcodeproj build-mac/livecode/thirdparty/libjpeg/libjpeg.xcodeproj build-mac/livecode/thirdparty/libpcre/libpcre.xcodeproj build-mac/livecode/thirdparty/libpng/libpng.xcodeproj build-mac/livecode/thirdparty/libz/libz.xcodeproj"

# ---------------------------------------------------------------------------
# Helper functions
# ---------------------------------------------------------------------------
log() { echo ""; echo "=== $1 ==="; echo ""; }

cleanup() {
    # Restore engine source files if backup exists
    if [ -d "${SRC_BACKUP}" ]; then
        log "RESTORING engine/src/ from backup"
        for f in $ARM_SRC_FILES; do
            if [ -f "${SRC_BACKUP}/${f}" ]; then
                cp "${SRC_BACKUP}/${f}" "${SRC_DIR}/${f}"
                echo "  Restored: ${f}"
            fi
        done
        rm -rf "${SRC_BACKUP}"
        echo "Restored original source files"
    fi

    # Restore Skia opts files if backup exists
    if [ -d "${SRC_BACKUP}_skia" ]; then
        log "RESTORING Skia opts from backup"
        for f in $SKIA_OPTS_FILES; do
            if [ -f "${SRC_BACKUP}_skia/${f}" ]; then
                cp "${SRC_BACKUP}_skia/${f}" "${SKIA_OPTS_DIR}/${f}"
                echo "  Restored: ${f}"
            fi
        done
        rm -rf "${SRC_BACKUP}_skia"
        echo "Restored original Skia opts files"
    fi

    # Restore prebuilt libs if backup exists
    if [ -d "${PREBUILT_BACKUP}" ]; then
        log "RESTORING prebuilt/lib/mac/ from backup"
        chmod -R u+w prebuilt/lib/mac/ 2>/dev/null || true
        rm -f prebuilt/lib/mac/*.a 2>/dev/null
        cp "${PREBUILT_BACKUP}"/*.a prebuilt/lib/mac/ 2>/dev/null
        rm -rf "${PREBUILT_BACKUP}"
        echo "Restored original prebuilt libraries"
    fi
}

trap cleanup EXIT

# ---------------------------------------------------------------------------
# Step 1: Environment checks
# ---------------------------------------------------------------------------
log "STEP 1: Environment checks"

echo "Script directory: $SCRIPT_DIR"
echo "Configuration: $CONFIGURATION"
echo "Build output: $BUILD_DIR"
echo ""

echo "macOS version: $(sw_vers -productVersion 2>/dev/null || echo 'unknown')"
echo "Xcode version: $(xcodebuild -version 2>/dev/null | head -1 || echo 'not found')"
echo "Architecture: $(uname -m)"
echo ""

echo "Checking ARM64 prebuilt libraries source:"
if [ ! -d "$ARM_LIBS_SOURCE" ]; then
    echo "  ERROR: ARM64 libraries not found at:"
    echo "    $ARM_LIBS_SOURCE"
    echo ""
    echo "  Please ensure the LiveCode 9.6.3 project is at:"
    echo "    thirdparty/ARM-libraries-arm64"
    exit 1
fi
echo "  FOUND: $ARM_LIBS_SOURCE"

echo ""
echo "Checking required ARM64 libraries:"
ARM_LIBS_NEEDED="libskia.a libgif.a libjpeg.a libpcre.a libpng.a libz.a libssl.a libcrypto.a libcustomcrypto.a libcustomssl.a libicudata.a libicui18n.a libicuio.a libicutu.a libicuuc.a"
ARM_LIBS_OK=1
for lib in $ARM_LIBS_NEEDED; do
    if [ -f "${ARM_LIBS_SOURCE}/${lib}" ]; then
        echo "  FOUND: ${lib}"
    else
        echo "  MISSING: ${ARM_LIBS_SOURCE}/${lib}"
        ARM_LIBS_OK=0
    fi
done

if [ $ARM_LIBS_OK -eq 0 ]; then
    echo ""
    echo "ERROR: Required ARM64 libraries are missing from 9.6.3 project."
    exit 1
fi

echo ""
echo "Checking ARM64 source overrides:"
for f in $ARM_SRC_FILES; do
    if [ -f "${ARM_SRC_DIR}/${f}" ]; then
        echo "  FOUND: ${ARM_SRC_DIR}/${f}"
    else
        echo "  MISSING: ${ARM_SRC_DIR}/${f}"
        ARM_LIBS_OK=0
    fi
done

if [ $ARM_LIBS_OK -eq 0 ]; then
    echo ""
    echo "ERROR: Required ARM64 source overrides are missing."
    exit 1
fi

echo ""
echo "All required ARM64 resources found."

# ---------------------------------------------------------------------------
# Step 2: Swap in ARM64 source files and prebuilt libraries
# ---------------------------------------------------------------------------
log "STEP 2: Swap source files and prebuilt libraries for ARM64 build"

# 2a: Swap source files
echo "Backing up original source files to ${SRC_BACKUP}"
mkdir -p "${SRC_BACKUP}"
for f in $ARM_SRC_FILES; do
    if [ -f "${SRC_DIR}/${f}" ]; then
        cp "${SRC_DIR}/${f}" "${SRC_BACKUP}/${f}"
    fi
done
echo "Backed up $(ls "${SRC_BACKUP}"/ 2>/dev/null | wc -l | tr -d ' ') source files"

echo ""
echo "Swapping in ARM64 source files from ${ARM_SRC_DIR}/"
for f in $ARM_SRC_FILES; do
    if [ -f "${ARM_SRC_DIR}/${f}" ]; then
        cp "${ARM_SRC_DIR}/${f}" "${SRC_DIR}/${f}"
        echo "  Swapped: ${f}"
    else
        echo "  WARNING: ${ARM_SRC_DIR}/${f} not found — using original"
    fi
done

# 1b: Swap Skia opts files
echo ""
echo "Backing up Skia opts files to ${SRC_BACKUP}_skia"
mkdir -p "${SRC_BACKUP}_skia"
for f in $SKIA_OPTS_FILES; do
    if [ -f "${SKIA_OPTS_DIR}/${f}" ]; then
        cp "${SKIA_OPTS_DIR}/${f}" "${SRC_BACKUP}_skia/${f}"
    fi
done

echo "Swapping in ARM64 Skia opts from ${SKIA_OPTS_ARM64_DIR}/"
for f in $SKIA_OPTS_FILES; do
    if [ -f "${SKIA_OPTS_ARM64_DIR}/${f}" ]; then
        cp "${SKIA_OPTS_ARM64_DIR}/${f}" "${SKIA_OPTS_DIR}/${f}"
        echo "  Swapped: ${f}"
    else
        echo "  WARNING: ${SKIA_OPTS_ARM64_DIR}/${f} not found — using original"
    fi
done

# 2b: Swap prebuilt libraries
echo ""
echo "Backing up current prebuilt/lib/mac/*.a to ${PREBUILT_BACKUP}"
mkdir -p "${PREBUILT_BACKUP}"
cp prebuilt/lib/mac/*.a "${PREBUILT_BACKUP}/" 2>/dev/null
echo "Backed up $(ls "${PREBUILT_BACKUP}"/*.a 2>/dev/null | wc -l | tr -d ' ') files"

echo ""
echo "Copying ARM64 SSL/crypto libraries to prebuilt/lib/mac/..."
chmod -R u+w prebuilt/lib/mac/ 2>/dev/null || true

# Only copy SSL and crypto from 9.6.3 (other thirdparty libs are built from source)
# ICU and custom SSL libs are already universal (x86_64+arm64) in the original prebuilt
for lib in libssl.a libcrypto.a; do
    if [ -f "${ARM_LIBS_SOURCE}/${lib}" ]; then
        cp "${ARM_LIBS_SOURCE}/${lib}" prebuilt/lib/mac/
        echo "  Replaced: ${lib}"
    fi
done

# Keep original universal prebuilt: ICU, custom SSL, curl
echo "Kept original universal prebuilt: ICU, custom SSL, curl"

# ---------------------------------------------------------------------------
# Step 3: Build non-thirdparty targets
# ---------------------------------------------------------------------------
log "STEP 3: Building engine targets for ARM64 (full verbose output)"

BUILD_OK=1
for target in $ENGINE_TARGETS; do
    echo ""
    echo "--- Building target: ${target} ---"
    # libopenssl_stubs is in a different sub-project
    if [ "$target" = "libopenssl_stubs" ]; then
        TARGET_PROJECT="$LIBOPENSSL_PROJECT"
    else
        TARGET_PROJECT="$XCODE_PROJECT"
    fi
    xcodebuild \
        -project "$TARGET_PROJECT" \
        -target "$target" \
        -configuration "$CONFIGURATION" \
        -arch arm64 \
        ARCHS=arm64 \
        ONLY_ACTIVE_ARCH=NO \
        SDKROOT=macosx \
        SYMROOT="$ABS_BUILD_DIR" \
        OBJROOT="$ABS_CACHE_DIR" \
        $ASAN_FLAGS \
        2>&1
    RESULT=$?

    if [ $RESULT -ne 0 ]; then
        echo ""
        echo "ERROR: Target '${target}' failed to build"
        BUILD_OK=0
        break
    fi
done

if [ $BUILD_OK -ne 1 ]; then
    echo ""
    echo "BUILD FAILED — one or more engine targets failed"
    exit 1
fi

echo ""
echo "All engine targets built successfully."

# Build separate library targets (libfoundation, libgraphics)
echo ""
echo "--- Building library targets for ARM64 ---"
LIB_IDX=0
for target in $LIB_TARGETS; do
    LIB_IDX=$((LIB_IDX + 1))
    LIB_PROJECT=$(echo $LIB_PROJECTS | cut -d' ' -f${LIB_IDX})
    echo ""
    echo "--- Building library target: ${target} ---"
    xcodebuild \
        -project "$LIB_PROJECT" \
        -target "$target" \
        -configuration "$CONFIGURATION" \
        -arch arm64 \
        ARCHS=arm64 \
        ONLY_ACTIVE_ARCH=NO \
        SDKROOT=macosx \
        SYMROOT="$ABS_BUILD_DIR" \
        OBJROOT="$ABS_CACHE_DIR" \
        $ASAN_FLAGS \
        2>&1
    RESULT=$?
    if [ $RESULT -ne 0 ]; then
        echo ""
        echo "ERROR: Library target '${target}' failed to build"
        BUILD_OK=0
        break
    fi
done

if [ $BUILD_OK -ne 1 ]; then
    echo ""
    echo "BUILD FAILED — one or more library targets failed"
    exit 1
fi

# Build thirdparty targets from source for arm64
echo ""
echo "--- Building thirdparty targets for ARM64 ---"
TP_IDX=0
for target in $THIRDPARTY_TARGETS; do
    # Get the corresponding project path
    TP_IDX=$((TP_IDX + 1))
    TP_PROJECT=$(echo $THIRDPARTY_PROJECTS | cut -d' ' -f${TP_IDX})
    echo ""
    echo "--- Building thirdparty target: ${target} ---"
    xcodebuild \
        -project "$TP_PROJECT" \
        -target "$target" \
        -configuration "$CONFIGURATION" \
        -arch arm64 \
        ARCHS=arm64 \
        ONLY_ACTIVE_ARCH=NO \
        SDKROOT=macosx \
        SYMROOT="$ABS_BUILD_DIR" \
        OBJROOT="$ABS_CACHE_DIR" \
        $ASAN_FLAGS \
        2>&1
    RESULT=$?
    if [ $RESULT -ne 0 ]; then
        echo ""
        echo "ERROR: Thirdparty target '${target}' failed to build"
        BUILD_OK=0
        break
    fi
done

if [ $BUILD_OK -ne 1 ]; then
    echo ""
    echo "BUILD FAILED — thirdparty target failed"
    exit 1
fi
echo ""
echo "All thirdparty targets built successfully."

# Compile the generated OpenSSL stubs (the target only generates the .cpp, doesn't compile it)
echo ""
echo "Compiling OpenSSL stubs..."
STUBS_CPP="${BUILD_DIR}/DerivedSources/${CONFIGURATION}/src/ssl.mac.stubs.cpp"
STUBS_OBJ="/tmp/ssl_stubs_arm64.o"
STUBS_LIB="${BUILD_DIR}/${CONFIGURATION}/libopenssl_stubs.a"
if [ -f "$STUBS_CPP" ]; then
    clang++ -arch arm64 -stdlib=libc++ -c \
        -D_MACOSX \
        -isysroot $(xcrun --sdk macosx --show-sdk-path) \
        -mmacosx-version-min=11.0 \
        -I prebuilt/include \
        $ASAN_LINK \
        "$STUBS_CPP" \
        -o "$STUBS_OBJ" 2>&1
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to compile OpenSSL stubs"
        exit 1
    fi
    ar rcs "$STUBS_LIB" "$STUBS_OBJ"
    echo "Created: $STUBS_LIB"
else
    echo "ERROR: Stubs source not found at $STUBS_CPP"
    exit 1
fi

# Compile the generated startup stack (embedded IDE stack data)
echo ""
echo "Compiling startup stack..."
STARTUP_CPP="${BUILD_DIR}/DerivedSources/${CONFIGURATION}/src/startupstack.cpp"
STARTUP_OBJ="/tmp/startupstack_arm64.o"
if [ -f "$STARTUP_CPP" ]; then
    clang++ -arch arm64 -stdlib=libc++ -c \
        -isysroot $(xcrun --sdk macosx --show-sdk-path) \
        -mmacosx-version-min=11.0 \
        $ASAN_LINK \
        "$STARTUP_CPP" \
        -o "$STARTUP_OBJ" 2>&1
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to compile startup stack"
        exit 1
    fi
    ar rcs "${BUILD_DIR}/${CONFIGURATION}/libstartupstack.a" "$STARTUP_OBJ"
    echo "Created: ${BUILD_DIR}/${CONFIGURATION}/libstartupstack.a"
else
    echo "ERROR: Startup stack source not found at $STARTUP_CPP"
    exit 1
fi

# Compile engine sources that are listed in engine-sources.gypi but missing
# from the generated engine.xcodeproj (the project was never regenerated
# after these files were added). They go into libextraengine.a for the link.
echo ""
echo "Compiling engine sources missing from generated project..."
EXTRA_LIB="${BUILD_DIR}/${CONFIGURATION}/libextraengine.a"
EXTRA_OBJS=""
rm -f "$EXTRA_LIB"
for src in engine/src/respring.cpp engine/src/mediaexport.cpp engine/src/webdownload.cpp; do
    if [ ! -f "$src" ]; then
        echo "  SKIP: $src (not present)"
        continue
    fi
    obj="/tmp/$(basename "$src" .cpp)_arm64.o"
    clang++ -arch arm64 -x c++ -std=c++11 -stdlib=libc++ \
        -fno-exceptions -fno-rtti -fpascal-strings -fno-threadsafe-statics \
        -D_MACOSX -DTARGET_PLATFORM_MACOS_X -D_RELEASE -DNDEBUG -DU_STATIC_IMPLEMENTATION \
        -isysroot $(xcrun --sdk macosx --show-sdk-path) \
        -mmacosx-version-min=11.0 \
        -I engine/include -I engine/src -I prebuilt/include \
        -I libfoundation/include -I libgraphics/include -I libcore/include \
        -I thirdparty/libgif/include -I thirdparty/libjpeg/include \
        -I thirdparty/libopenssl/include -I thirdparty/libpcre/include \
        -I thirdparty/libpng/include -I thirdparty/libz/include \
        -I "${BUILD_DIR}/DerivedSources/${CONFIGURATION}/include" \
        -I "${BUILD_DIR}/DerivedSources/${CONFIGURATION}/src" \
        $ASAN_LINK \
        -c "$src" -o "$obj" 2>&1
    if [ $? -ne 0 ]; then
        echo "ERROR: Failed to compile $src"
        exit 1
    fi
    EXTRA_OBJS="$EXTRA_OBJS $obj"
    echo "  Compiled: $src"
done
if [ -n "$EXTRA_OBJS" ]; then
    ar rcs "$EXTRA_LIB" $EXTRA_OBJS
    echo "Created: $EXTRA_LIB"
fi

# ---------------------------------------------------------------------------
# Step 4: Manually link the app binary
# ---------------------------------------------------------------------------
log "STEP 4: Linking ARM64 app binary"

BUILT_DIR="${BUILD_DIR}/${CONFIGURATION}"
BINARY="${APP_PATH}/Contents/MacOS/xt7a"

# Create app bundle structure
echo "Creating app bundle structure..."
mkdir -p "${APP_PATH}/Contents/MacOS"
mkdir -p "${APP_PATH}/Contents/Resources"

# Libraries built by our targets
BUILT_LIBS="${BUILT_DIR}/libkernel-development.a ${BUILT_DIR}/libkernel.a ${BUILT_DIR}/libsecurity-community.a ${BUILT_DIR}/libfoundation.a ${BUILT_DIR}/libgraphics.a ${BUILT_DIR}/libopenssl_stubs.a ${BUILT_DIR}/libstartupstack.a ${BUILT_DIR}/libextraengine.a"

# Prebuilt ARM64 libraries
# Thirdparty libs built from source for arm64 (in BUILT_DIR)
THIRDPARTY_LIBS="${BUILT_DIR}/libskia.a ${BUILT_DIR}/libgif.a ${BUILT_DIR}/libjpeg.a ${BUILT_DIR}/libpcre.a ${BUILT_DIR}/libpng.a ${BUILT_DIR}/libz.a"
# SSL/crypto from 9.6.3 prebuilt (these are pure C and compatible)
SSL_LIBS="prebuilt/lib/mac/libssl.a prebuilt/lib/mac/libcrypto.a"
# Universal prebuilt libs (already have arm64 slice)
UNIVERSAL_LIBS="prebuilt/lib/mac/libicui18n.a prebuilt/lib/mac/libicuio.a prebuilt/lib/mac/libicutu.a prebuilt/lib/mac/libicuuc.a prebuilt/lib/mac/libicudata.a prebuilt/lib/mac/libcustomcrypto.a prebuilt/lib/mac/libcustomssl.a"
PREBUILT_LIBS="${THIRDPARTY_LIBS} ${SSL_LIBS} ${UNIVERSAL_LIBS}"

# System frameworks
FRAMEWORKS="-framework Cocoa -framework Carbon -framework Foundation -framework CoreFoundation -framework CoreGraphics -framework CoreText -framework ApplicationServices -framework Quartz -framework AudioToolbox -framework CoreMedia -framework IOKit -framework Security -framework SystemConfiguration -weak_framework AVFoundation"

# System dylibs
DYLIBS="-lcups"

echo "Linking with clang++..."
echo "  Built libs: ${BUILT_LIBS}"
echo "  Prebuilt libs: ${PREBUILT_LIBS}"
echo "  Frameworks: ${FRAMEWORKS}"
echo ""

clang++ \
    -arch arm64 \
    -stdlib=libc++ \
    -mmacosx-version-min=11.0 \
    -isysroot $(xcrun --sdk macosx --show-sdk-path) \
    $ASAN_LINK \
    -o "$BINARY" \
    ${BUILT_LIBS} \
    ${PREBUILT_LIBS} \
    ${BUILT_LIBS} \
    ${PREBUILT_LIBS} \
    ${BUILT_LIBS} \
    ${FRAMEWORKS} \
    ${DYLIBS} \
    -L"$(xcrun --sdk macosx --show-sdk-path)/System/Library/Frameworks" \
    -L"prebuilt/lib/mac" \
    -lcurl \
    2>&1

LINK_EXIT=$?

if [ $LINK_EXIT -ne 0 ]; then
    echo ""
    echo "ERROR: Linking failed (exit $LINK_EXIT)"
    exit $LINK_EXIT
fi

echo ""
echo "Linking succeeded."
echo "Binary: $BINARY"
echo "Architecture: $(lipo -info "$BINARY" 2>/dev/null || file "$BINARY")"
echo "Size: $(du -h "$BINARY" | cut -f1)"

# ---------------------------------------------------------------------------
# Step 5: Copy Info.plist and resources into app bundle
# ---------------------------------------------------------------------------
log "STEP 5: Assemble app bundle"

# Copy Info.plist and expand Xcode variables
echo "Copying and processing Info.plist..."
INFOPLIST_SRC="engine/rsrc/LiveCode-Info.plist"
INFOPLIST_DST="${APP_PATH}/Contents/Info.plist"
sed -e 's/\$(PRODUCT_NAME)/xt7a/g' \
    -e 's/\$(BUILD_LONG_VERSION)/7.1.4 (Build 15517)/g' \
    "${INFOPLIST_SRC}" > "${INFOPLIST_DST}"
plutil -convert binary1 "${INFOPLIST_DST}" 2>/dev/null || true
echo "Processed Info.plist (expanded \$(PRODUCT_NAME) -> xt7a)"

# Copy resources from engine/rsrc
echo "Copying resources..."
if [ -d "engine/rsrc" ]; then
    for res in engine/rsrc/*.icns engine/rsrc/*.lproj; do
        if [ -e "$res" ]; then
            cp -R "$res" "${APP_PATH}/Contents/Resources/" 2>/dev/null
        fi
    done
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
        # Standalone.icns was byte-identical to LiveCode.icns; keep them in sync
        cp "${APP_PATH}/Contents/Resources/LiveCode.icns" "${APP_PATH}/Contents/Resources/Standalone.icns"
        echo "Installed generated LiveCode.icns and Standalone.icns"
    else
        echo "WARNING: icon generation failed; keeping existing icns files"
    fi
    rm -rf "$(dirname "$ICONSET_DIR")"
else
    echo "WARNING: icon source not found at $ICON_PNG; keeping existing icns files"
fi

# Copy Environment.rev (embedded startup stack)
echo "Copying Environment.rev..."
if [ -f "engine/src/Environment.rev" ]; then
    cp "engine/src/Environment.rev" "${APP_PATH}/Contents/Resources/"
fi

# ---------------------------------------------------------------------------
# Step 6: Copy ARM64 externals from 9.6.3
# ---------------------------------------------------------------------------
log "STEP 6: Copy ARM64 externals"

# Externals are copied AFTER Step 7 copies ide/Tools, since the IDE's
# revInternal__SetupExternals scans Contents/Tools/Externals (filtering
# *.bundle). See the actual copy in Step 7b below.

# ---------------------------------------------------------------------------
# Step 7: Copy IDE Tools into app bundle
# ---------------------------------------------------------------------------
log "STEP 7: Copy IDE Tools"

APP_DIR="${APP_PATH}/Contents"

if [ -d "ide/Tools" ]; then
    if [ -d "$APP_DIR/Tools" ]; then
        echo "Removing old Tools directory"
        chmod -R u+w "$APP_DIR/Tools" 2>/dev/null || true
        rm -rf "$APP_DIR/Tools"
    fi
    echo "Copying ide/Tools to $APP_DIR/Tools"
    cp -R ide/Tools "$APP_DIR/Tools"
    echo "Copied IDE Tools to ${CONFIGURATION} app bundle"
else
    echo "WARNING: ide/Tools not found — app will not have its toolset"
fi

# ---------------------------------------------------------------------------
# Step 7b: Copy ARM64 externals from 9.6.3 into Tools/Externals
# (must run after Step 7 — that step wipes and re-copies ide/Tools)
# ---------------------------------------------------------------------------
log "STEP 7b: Copy ARM64 externals into Tools/Externals"

BUNDLES_DIR="${APP_PATH}/Contents/Tools/Externals"

if [ -d "$ARM_BUNDLES_SOURCE" ]; then
    mkdir -p "$BUNDLES_DIR"
    mkdir -p "$BUNDLES_DIR/Database Drivers"
    echo "Copying ARM64 bundles from 9.6.3..."
    for bundle in "$ARM_BUNDLES_SOURCE"/*.bundle; do
        if [ -d "$bundle" ]; then
            bundle_name=$(basename "$bundle")
            echo "  Copying ${bundle_name}"
            case "$bundle_name" in
                db*.bundle)
                    rm -rf "${BUNDLES_DIR}/Database Drivers/${bundle_name}"
                    cp -R "$bundle" "${BUNDLES_DIR}/Database Drivers/${bundle_name}"
                    ;;
                *)
                    rm -rf "${BUNDLES_DIR}/${bundle_name}"
                    cp -R "$bundle" "${BUNDLES_DIR}/${bundle_name}"
                    ;;
            esac
        fi
    done
    echo "Copied ARM64 externals"
else
    echo "WARNING: ARM bundles source not found at $ARM_BUNDLES_SOURCE"
fi

# ---------------------------------------------------------------------------
# Step 8: Create Tools symlink at app bundle root
# ---------------------------------------------------------------------------
log "STEP 8: Tools symlink"

# NOTE: no Tools symlink at app bundle root — unsealed root contents break
# codesigning ("unsealed contents present in the bundle root")
if [ -L "$APP_PATH/Tools" ]; then
    rm "$APP_PATH/Tools"
    echo "Removed stale Tools symlink"
fi

# ---------------------------------------------------------------------------
# Step 9: Code signing
# ---------------------------------------------------------------------------
log "STEP 9: Code signing"

echo "Applying ad-hoc code signing..."
# Sign the binary first, then the bundle
codesign --force --sign - "$BINARY" 2>&1
if [ $? -eq 0 ]; then
    echo "Binary signed"
else
    echo "Binary signing failed (non-fatal)"
fi

# Sign externals
for bundle in "$APP_PATH/Contents/Tools/Externals"/*.bundle "$APP_PATH/Contents/Tools/Externals/Database Drivers"/*.bundle; do
    if [ -d "$bundle" ]; then
        codesign --force --sign - "$bundle" 2>/dev/null
    fi
done
echo "Externals signed"

# Sign the app bundle
codesign --force --sign - "$APP_PATH" 2>&1
if [ $? -eq 0 ]; then
    echo "App bundle signed"
else
    echo "App bundle signing failed (non-fatal — app may still run)"
fi

# Verify signing
echo ""
echo "Code signing verification:"
codesign -dv "$APP_PATH" 2>&1

# ---------------------------------------------------------------------------
# Step 10: Summary
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

echo "App bundle: $APP_PATH"
echo "Binary architecture: $(lipo -info "$BINARY" 2>/dev/null || echo 'unknown')"
echo "Binary size: $(du -h "$BINARY" | cut -f1)"
echo ""
echo "App bundle contents:"
ls -la "$APP_DIR/" 2>/dev/null
echo ""
echo "Resources:"
ls "$APP_DIR/Resources/" 2>/dev/null | head -10
echo ""
echo "To run: Copy ${APP_PATH} to a location outside the project folder"
echo "        (e.g. Desktop) and double-click it."
echo ""
echo "=== build-arm64.sh finished ==="
