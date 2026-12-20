#!/bin/bash
###############################################################################
# build-standalones-mac.sh
#
# Build LiveCode 7.1.4 standalone engines for macOS:
#   - Mac Intel x86_64
#   - Mac ARM64 (Apple Silicon)
#
# The standalone engine is what gets deployed into ide/Tools/Runtime/
# and used by the IDE's "Save as Standalone" feature.
#
# Usage:
#   bash build-standalones-mac.sh              # Release build (default)
#   bash build-standalones-mac.sh debug        # Debug build
###############################################################################

set -u

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONFIGURATION="${1:-Release}"
case "$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')" in
    release) CONFIGURATION="Release" ;;
    debug)   CONFIGURATION="Debug" ;;
    *)
        echo "ERROR: Invalid configuration '$CONFIGURATION'. Use 'Release' or 'Debug'."
        exit 1
        ;;
esac

# Source for ARM64 prebuilt libraries
ARM_LIBS_SOURCE="thirdparty/ARM-libraries-arm64"

# Build directories (absolute paths for Xcode to prevent cross-project cache confusion)
BUILD_DIR_X86="_build/mac"
BUILD_DIR_ARM="_build/mac-arm64"
CACHE_DIR_ARM="_cache/mac-arm64"
ABS_BUILD_ARM="${SCRIPT_DIR}/${BUILD_DIR_ARM}"
ABS_CACHE_ARM="${SCRIPT_DIR}/${CACHE_DIR_ARM}"

# Xcode projects
ENGINE_PROJECT="build-mac/livecode/engine/engine.xcodeproj"
LIBOPENSSL_PROJECT="build-mac/livecode/thirdparty/libopenssl/libopenssl.xcodeproj"
LIB_PROJECTS="build-mac/livecode/libfoundation/libfoundation.xcodeproj build-mac/livecode/libgraphics/libgraphics.xcodeproj"
THIRDPARTY_PROJECTS="build-mac/livecode/thirdparty/libskia/libskia.xcodeproj build-mac/livecode/thirdparty/libgif/libgif.xcodeproj build-mac/livecode/thirdparty/libjpeg/libjpeg.xcodeproj build-mac/livecode/thirdparty/libpcre/libpcre.xcodeproj build-mac/livecode/thirdparty/libpng/libpng.xcodeproj build-mac/livecode/thirdparty/libz/libz.xcodeproj"

# ARM64 source overrides
ARM_SRC_DIR="engine/src-arm64"
SRC_DIR="engine/src"
ARM_SRC_FILES="mac-core.mm mac-window.mm deploy_macosx.cpp dskmac.cpp desktop-menu.cpp"

# Skia opts files to swap
SKIA_OPTS_DIR="thirdparty/libskia/src/opts"
SKIA_OPTS_ARM64_DIR="thirdparty/libskia/src/opts-arm64"
SKIA_OPTS_FILES="opts_check_mac.cpp morphology_opts_check_mac.cpp opts_check_arm.cpp SkBitmapFilter_opts_SSE2.cpp SkBitmapProcState_opts_SSE2.cpp SkBlitRect_opts_SSE2.cpp SkBlitRow_opts_SSE2.cpp SkBlurImage_opts_SSE2.cpp SkMorphology_opts_SSE2.cpp SkUtils_opts_SSE2.cpp"

# Runtime output directories
RUNTIME_MAC="ide/Tools/Runtime/Mac OS X"
RUNTIME_X86_64="${RUNTIME_MAC}/x86-64"
RUNTIME_ARM64="${RUNTIME_MAC}/arm64"

# Backup locations for ARM64 build
PREBUILT_BACKUP="_prebuilt_backup_standalone_$(date +%s)"
SRC_BACKUP="_src_backup_standalone_$(date +%s)"

# ---------------------------------------------------------------------------
# Helper functions
# ---------------------------------------------------------------------------
log() { echo ""; echo "=== $1 ==="; echo ""; }

check_tool() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "ERROR: Required tool '$1' not found in PATH."
        exit 1
    fi
}

# ---------------------------------------------------------------------------
# Cleanup for ARM64 build (restores swapped files)
# ---------------------------------------------------------------------------
cleanup() {
    if [ -d "${SRC_BACKUP}" ]; then
        log "RESTORING engine/src/ from backup"
        for f in $ARM_SRC_FILES; do
            if [ -f "${SRC_BACKUP}/${f}" ]; then
                cp "${SRC_BACKUP}/${f}" "${SRC_DIR}/${f}"
            fi
        done
        rm -rf "${SRC_BACKUP}"
    fi

    if [ -d "${SRC_BACKUP}_skia" ]; then
        log "RESTORING Skia opts from backup"
        for f in $SKIA_OPTS_FILES; do
            if [ -f "${SRC_BACKUP}_skia/${f}" ]; then
                cp "${SRC_BACKUP}_skia/${f}" "${SKIA_OPTS_DIR}/${f}"
            fi
        done
        rm -rf "${SRC_BACKUP}_skia"
    fi

    if [ -d "${PREBUILT_BACKUP}" ]; then
        log "RESTORING prebuilt/lib/mac/ from backup"
        chmod -R u+w prebuilt/lib/mac/ 2>/dev/null || true
        rm -f prebuilt/lib/mac/*.a 2>/dev/null
        cp "${PREBUILT_BACKUP}"/*.a prebuilt/lib/mac/ 2>/dev/null
        rm -rf "${PREBUILT_BACKUP}"
    fi
}

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
log "PRE-FLIGHT CHECKS"

check_tool xcodebuild
check_tool clang++

echo "macOS version: $(sw_vers -productVersion 2>/dev/null || echo 'unknown')"
echo "Xcode version: $(xcodebuild -version 2>/dev/null | head -1 || echo 'not found')"
echo "Architecture:  $(uname -m)"
echo "Configuration: ${CONFIGURATION}"
echo ""

# ---------------------------------------------------------------------------
# PART 0: Compile engine sources missing from the generated engine.xcodeproj
# (the project was never regenerated after these files were added). Same
# workaround as build-release.sh / build-arm64.sh — they go into
# libextraengine.a per architecture and are injected into the links below.
# ---------------------------------------------------------------------------
log "PART 0: Compiling engine sources missing from generated project"

EXTRA_SOURCES="engine/src/respring.cpp engine/src/mediaexport.cpp engine/src/webdownload.cpp"

for arch in x86_64 arm64; do
    if [ "$arch" = "x86_64" ]; then
        EXTRA_LIB_DIR="${SCRIPT_DIR}/${BUILD_DIR_X86}/${CONFIGURATION}"
        MINVER="10.15"
    else
        EXTRA_LIB_DIR="${SCRIPT_DIR}/${BUILD_DIR_ARM}/${CONFIGURATION}"
        MINVER="11.0"
    fi
    EXTRA_LIB="${EXTRA_LIB_DIR}/libextraengine.a"
    mkdir -p "$EXTRA_LIB_DIR"
    rm -f "$EXTRA_LIB"
    EXTRA_OBJS=""
    for src in $EXTRA_SOURCES; do
        if [ ! -f "$src" ]; then
            echo "  SKIP: $src (not present)"
            continue
        fi
        obj="/tmp/$(basename "$src" .cpp)_standalone_${arch}.o"
        clang++ -arch "$arch" -x c++ -std=c++11 -stdlib=libc++ \
            -fno-exceptions -fno-rtti -fpascal-strings -fno-threadsafe-statics \
            -D_MACOSX -DTARGET_PLATFORM_MACOS_X -D_RELEASE -DNDEBUG -DU_STATIC_IMPLEMENTATION \
            -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
            -mmacosx-version-min="$MINVER" \
            -I engine/include -I engine/src -I prebuilt/include \
            -I libfoundation/include -I libgraphics/include -I libcore/include \
            -I thirdparty/libgif/include -I thirdparty/libjpeg/include \
            -I thirdparty/libopenssl/include -I thirdparty/libpcre/include \
            -I thirdparty/libpng/include -I thirdparty/libz/include \
            -I "${EXTRA_LIB_DIR}/../DerivedSources/${CONFIGURATION}/include" \
            -I "${EXTRA_LIB_DIR}/../DerivedSources/${CONFIGURATION}/src" \
            -c "$src" -o "$obj" || { echo "ERROR: Failed to compile $src for $arch"; exit 1; }
        EXTRA_OBJS="$EXTRA_OBJS $obj"
        echo "  Compiled ($arch): $src"
    done
    [ -n "$EXTRA_OBJS" ] && ar rcs "$EXTRA_LIB" $EXTRA_OBJS && echo "Created: $EXTRA_LIB"
done

# ---------------------------------------------------------------------------
# PART 1: Build x86_64 standalone
# ---------------------------------------------------------------------------
log "PART 1: Building x86_64 standalone engine"

echo "Building standalone target for x86_64 via xcodebuild..."

xcodebuild \
    -project "$ENGINE_PROJECT" \
    -scheme standalone \
    -configuration "$CONFIGURATION" \
    -arch x86_64 \
    ARCHS=x86_64 \
    ONLY_ACTIVE_ARCH=NO \
    "OTHER_LDFLAGS=-weak_framework AVFoundation ${SCRIPT_DIR}/${BUILD_DIR_X86}/${CONFIGURATION}/libextraengine.a" \
    2>&1

X86_RESULT=$?

if [ $X86_RESULT -ne 0 ]; then
    echo ""
    echo "ERROR: x86_64 standalone build failed (exit $X86_RESULT)"
    echo "Continuing to ARM64 build..."
else
    echo ""
    echo "x86_64 standalone build succeeded."

    X86_APP="${BUILD_DIR_X86}/${CONFIGURATION}/Standalone-Community.app"
    X86_BINARY="${X86_APP}/Contents/MacOS/Standalone-Community"

    if [ -f "$X86_BINARY" ]; then
        echo "Binary: ${X86_BINARY}"
        echo "Architecture: $(lipo -info "$X86_BINARY" 2>/dev/null || file "$X86_BINARY")"
        echo "Size: $(du -h "$X86_BINARY" | cut -f1)"
    else
        echo "WARNING: Standalone binary not found at ${X86_BINARY}"
    fi
fi

# ---------------------------------------------------------------------------
# PART 2: Build ARM64 standalone
# ---------------------------------------------------------------------------
log "PART 2: Building ARM64 standalone engine"

# Check ARM64 prerequisites
if [ ! -d "$ARM_LIBS_SOURCE" ]; then
    echo "ERROR: ARM64 libraries not found at: $ARM_LIBS_SOURCE"
    echo "  Please ensure the LiveCode 9.6.3 project is at:"
    echo "    thirdparty/ARM-libraries-arm64"
    exit 1
fi

echo "Checking required ARM64 libraries:"
ARM_LIBS_NEEDED="libskia.a libgif.a libjpeg.a libpcre.a libpng.a libz.a libssl.a libcrypto.a libicudata.a libicui18n.a libicuio.a libicutu.a libicuuc.a"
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
    echo "ERROR: Required ARM64 libraries are missing."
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
    echo "ERROR: Required ARM64 source overrides are missing."
    exit 1
fi

# Set trap for cleanup
trap cleanup EXIT

# Step 2a: Swap source files for ARM64
log "STEP 2a: Swap source files for ARM64 build"

echo "Backing up original source files to ${SRC_BACKUP}"
mkdir -p "${SRC_BACKUP}"
for f in $ARM_SRC_FILES; do
    if [ -f "${SRC_DIR}/${f}" ]; then
        cp "${SRC_DIR}/${f}" "${SRC_BACKUP}/${f}"
    fi
done

echo "Swapping in ARM64 source files from ${ARM_SRC_DIR}/"
for f in $ARM_SRC_FILES; do
    if [ -f "${ARM_SRC_DIR}/${f}" ]; then
        cp "${ARM_SRC_DIR}/${f}" "${SRC_DIR}/${f}"
        echo "  Swapped: ${f}"
    fi
done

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
    fi
done

# Step 2b: Swap prebuilt libraries
echo ""
echo "Backing up current prebuilt/lib/mac/*.a to ${PREBUILT_BACKUP}"
mkdir -p "${PREBUILT_BACKUP}"
cp prebuilt/lib/mac/*.a "${PREBUILT_BACKUP}/" 2>/dev/null

echo "Copying ARM64 SSL/crypto libraries to prebuilt/lib/mac/..."
chmod -R u+w prebuilt/lib/mac/ 2>/dev/null || true
for lib in libssl.a libcrypto.a; do
    if [ -f "${ARM_LIBS_SOURCE}/${lib}" ]; then
        cp "${ARM_LIBS_SOURCE}/${lib}" prebuilt/lib/mac/
        echo "  Replaced: ${lib}"
    fi
done

# Step 2c: Build engine targets for ARM64
log "STEP 2c: Building standalone engine targets for ARM64"

# Targets needed for standalone (no encode_environment_stack - standalones don't embed IDE)
ENGINE_TARGETS="kernel kernel-standalone encode_errors encode_version security-community quicktime_stubs libopenssl_stubs"
LIB_TARGETS="libfoundation libgraphics"
THIRDPARTY_TARGETS="libskia libgif libjpeg libpcre libpng libz"

BUILD_OK=1

# Build engine targets
for target in $ENGINE_TARGETS; do
    echo ""
    echo "--- Building target: ${target} ---"
    if [ "$target" = "libopenssl_stubs" ]; then
        TARGET_PROJECT="$LIBOPENSSL_PROJECT"
    else
        TARGET_PROJECT="$ENGINE_PROJECT"
    fi
    xcodebuild \
        -project "$TARGET_PROJECT" \
        -target "$target" \
        -configuration "$CONFIGURATION" \
        -arch arm64 \
        ARCHS=arm64 \
        ONLY_ACTIVE_ARCH=NO \
        SDKROOT=macosx \
        SYMROOT="$ABS_BUILD_ARM" \
        OBJROOT="$ABS_CACHE_ARM" \
        2>&1
    RESULT=$?
    if [ $RESULT -ne 0 ]; then
        echo "ERROR: Target '${target}' failed to build"
        BUILD_OK=0
        break
    fi
done

if [ $BUILD_OK -ne 1 ]; then
    echo "BUILD FAILED — engine target failed"
    exit 1
fi

# Build library targets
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
        SYMROOT="$ABS_BUILD_ARM" \
        OBJROOT="$ABS_CACHE_ARM" \
        2>&1
    RESULT=$?
    if [ $RESULT -ne 0 ]; then
        echo "ERROR: Library target '${target}' failed to build"
        BUILD_OK=0
        break
    fi
done

if [ $BUILD_OK -ne 1 ]; then
    echo "BUILD FAILED — library target failed"
    exit 1
fi

# Build thirdparty targets
TP_IDX=0
for target in $THIRDPARTY_TARGETS; do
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
        SYMROOT="$ABS_BUILD_ARM" \
        OBJROOT="$ABS_CACHE_ARM" \
        2>&1
    RESULT=$?
    if [ $RESULT -ne 0 ]; then
        echo "ERROR: Thirdparty target '${target}' failed to build"
        BUILD_OK=0
        break
    fi
done

if [ $BUILD_OK -ne 1 ]; then
    echo "BUILD FAILED — thirdparty target failed"
    exit 1
fi

echo ""
echo "All targets built successfully."

# Compile OpenSSL stubs
echo ""
echo "Compiling OpenSSL stubs..."
STUBS_CPP="${BUILD_DIR_ARM}/DerivedSources/${CONFIGURATION}/src/ssl.mac.stubs.cpp"
STUBS_OBJ="/tmp/ssl_stubs_standalone_arm64.o"
STUBS_LIB="${BUILD_DIR_ARM}/${CONFIGURATION}/libopenssl_stubs.a"
if [ -f "$STUBS_CPP" ]; then
    clang++ -arch arm64 -stdlib=libc++ -c \
        -D_MACOSX \
        -isysroot $(xcrun --sdk macosx --show-sdk-path) \
        -mmacosx-version-min=11.0 \
        -I prebuilt/include \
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

# Step 2d: Link ARM64 standalone binary
log "STEP 2d: Linking ARM64 standalone binary"

BUILT_DIR="${BUILD_DIR_ARM}/${CONFIGURATION}"
ARM_APP_PATH="${BUILD_DIR_ARM}/${CONFIGURATION}/Standalone-Community.app"
ARM_BINARY="${ARM_APP_PATH}/Contents/MacOS/Standalone-Community"

# Create app bundle structure
echo "Creating standalone app bundle structure..."
mkdir -p "${ARM_APP_PATH}/Contents/MacOS"
mkdir -p "${ARM_APP_PATH}/Contents/Resources"

# Libraries for standalone (no libstartupstack - standalones don't embed IDE)
BUILT_LIBS="${BUILT_DIR}/libkernel-standalone.a ${BUILT_DIR}/libkernel.a ${BUILT_DIR}/libsecurity-community.a ${BUILT_DIR}/libfoundation.a ${BUILT_DIR}/libgraphics.a ${BUILT_DIR}/libopenssl_stubs.a ${BUILT_DIR}/libextraengine.a"

# Thirdparty libs built from source for arm64
THIRDPARTY_LIBS="${BUILT_DIR}/libskia.a ${BUILT_DIR}/libgif.a ${BUILT_DIR}/libjpeg.a ${BUILT_DIR}/libpcre.a ${BUILT_DIR}/libpng.a ${BUILT_DIR}/libz.a"

# SSL/crypto from 9.6.3 prebuilt
SSL_LIBS="prebuilt/lib/mac/libssl.a prebuilt/lib/mac/libcrypto.a"

# Universal prebuilt libs (already have arm64 slice)
UNIVERSAL_LIBS="prebuilt/lib/mac/libicui18n.a prebuilt/lib/mac/libicuio.a prebuilt/lib/mac/libicutu.a prebuilt/lib/mac/libicuuc.a prebuilt/lib/mac/libicudata.a prebuilt/lib/mac/libcustomcrypto.a prebuilt/lib/mac/libcustomssl.a"
PREBUILT_LIBS="${THIRDPARTY_LIBS} ${SSL_LIBS} ${UNIVERSAL_LIBS}"

# System frameworks (same as development, minus AVFoundation which is optional)
FRAMEWORKS="-framework Cocoa -framework Carbon -framework Foundation -framework CoreFoundation -framework CoreGraphics -framework CoreText -framework ApplicationServices -framework Quartz -framework AudioToolbox -framework CoreMedia -framework IOKit -framework Security -framework SystemConfiguration -weak_framework AVFoundation"

DYLIBS="-lcups"

echo "Linking standalone with clang++..."

clang++ \
    -arch arm64 \
    -stdlib=libc++ \
    -mmacosx-version-min=11.0 \
    -isysroot $(xcrun --sdk macosx --show-sdk-path) \
    -o "$ARM_BINARY" \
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
    echo "ERROR: Standalone linking failed (exit $LINK_EXIT)"
    exit $LINK_EXIT
fi

echo ""
echo "Standalone linking succeeded."
echo "Binary: $ARM_BINARY"
echo "Architecture: $(lipo -info "$ARM_BINARY" 2>/dev/null || file "$ARM_BINARY")"
echo "Size: $(du -h "$ARM_BINARY" | cut -f1)"

# Step 2e: Assemble standalone app bundle
log "STEP 2e: Assemble ARM64 standalone app bundle"

echo "Copying and processing Info.plist..."
INFOPLIST_SRC="engine/rsrc/Standalone-Info.plist"
INFOPLIST_DST="${ARM_APP_PATH}/Contents/Info.plist"
sed -e 's/\$(PRODUCT_NAME)/Standalone-Community/g' \
    -e 's/\$(BUILD_LONG_VERSION)/7.1.4 (Build 15517)/g' \
    "${INFOPLIST_SRC}" > "${INFOPLIST_DST}"
plutil -convert binary1 "${INFOPLIST_DST}" 2>/dev/null || true
echo "Processed Info.plist"

echo "Copying resources..."
if [ -d "engine/rsrc" ]; then
    for res in engine/rsrc/Standalone.icns engine/rsrc/StandaloneDoc.icns; do
        if [ -e "$res" ]; then
            cp -R "$res" "${ARM_APP_PATH}/Contents/Resources/"
        fi
    done
    for res in engine/rsrc/*.lproj; do
        if [ -e "$res" ]; then
            cp -R "$res" "${ARM_APP_PATH}/Contents/Resources/" 2>/dev/null
        fi
    done
fi

# PkgInfo
echo "APPLRevo" > "${ARM_APP_PATH}/Contents/PkgInfo"

# Step 2f: Code signing
log "STEP 2f: Code signing"

echo "Applying ad-hoc code signing..."
codesign --force --sign - "$ARM_BINARY" 2>&1
codesign --force --sign - "$ARM_APP_PATH" 2>&1
echo "Standalone app signed"

# ---------------------------------------------------------------------------
# PART 3: Copy standalone engines to Runtime directories
# ---------------------------------------------------------------------------
log "PART 3: Copy standalone engines to Runtime directories"

# Copy x86_64 standalone
X86_APP="${BUILD_DIR_X86}/${CONFIGURATION}/Standalone-Community.app"
if [ -d "$X86_APP" ]; then
    echo "Copying x86_64 standalone to ${RUNTIME_X86_64}/"
    mkdir -p "${RUNTIME_X86_64}"
    if [ -d "${RUNTIME_X86_64}/Standalone.app" ]; then
        chmod -R u+w "${RUNTIME_X86_64}/Standalone.app" 2>/dev/null || true
        rm -rf "${RUNTIME_X86_64}/Standalone.app"
    fi
    cp -R "$X86_APP" "${RUNTIME_X86_64}/Standalone.app"
    codesign --remove-signature "${RUNTIME_X86_64}/Standalone.app/Contents/MacOS/Standalone-Community" 2>/dev/null || true
    plutil -convert xml1 "${RUNTIME_X86_64}/Standalone.app/Contents/Info.plist" 2>/dev/null || true
    echo "  Copied x86_64 Standalone.app (signature stripped, plist converted to XML)"
else
    echo "WARNING: x86_64 standalone not found at ${X86_APP}"
fi

# Copy ARM64 standalone
if [ -d "$ARM_APP_PATH" ]; then
    echo "Copying ARM64 standalone to ${RUNTIME_ARM64}/"
    mkdir -p "${RUNTIME_ARM64}"
    if [ -d "${RUNTIME_ARM64}/Standalone.app" ]; then
        chmod -R u+w "${RUNTIME_ARM64}/Standalone.app" 2>/dev/null || true
        rm -rf "${RUNTIME_ARM64}/Standalone.app"
    fi
    cp -R "$ARM_APP_PATH" "${RUNTIME_ARM64}/Standalone.app"
    # Strip code signature from the standalone engine binary so the deploy code
    # can modify it (inject stack data) without invalidating the signature
    codesign --remove-signature "${RUNTIME_ARM64}/Standalone.app/Contents/MacOS/Standalone-Community" 2>/dev/null || true
    plutil -convert xml1 "${RUNTIME_ARM64}/Standalone.app/Contents/Info.plist" 2>/dev/null || true
    echo "  Copied ARM64 Standalone.app (signature stripped, plist converted to XML)"
else
    echo "WARNING: ARM64 standalone not found at ${ARM_APP_PATH}"
fi

# Copy externals from existing x86-32 if new dirs don't have them
for ARCH_DIR in "$RUNTIME_X86_64" "$RUNTIME_ARM64"; do
    if [ -d "$ARCH_DIR" ] && [ ! -d "$ARCH_DIR/Externals" ]; then
        if [ -d "${RUNTIME_MAC}/x86-32/Externals" ]; then
            echo "Copying externals to ${ARCH_DIR}/"
            cp -R "${RUNTIME_MAC}/x86-32/Externals" "$ARCH_DIR/Externals"
        fi
    fi
    if [ -d "$ARCH_DIR" ] && [ ! -d "$ARCH_DIR/Support" ]; then
        if [ -d "${RUNTIME_MAC}/x86-32/Support" ]; then
            echo "Copying support files to ${ARCH_DIR}/"
            cp -R "${RUNTIME_MAC}/x86-32/Support" "$ARCH_DIR/Support"
        fi
    fi
done

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

echo "Standalone engines built:"
echo ""
if [ -f "${RUNTIME_X86_64}/Standalone.app/Contents/MacOS/Standalone-Community" ]; then
    echo "  x86_64: ${RUNTIME_X86_64}/Standalone.app"
    echo "    Arch: $(lipo -info "${RUNTIME_X86_64}/Standalone.app/Contents/MacOS/Standalone-Community" 2>/dev/null || echo 'unknown')"
    echo "    Size: $(du -h "${RUNTIME_X86_64}/Standalone.app/Contents/MacOS/Standalone-Community" | cut -f1)"
fi
if [ -f "${RUNTIME_ARM64}/Standalone.app/Contents/MacOS/Standalone-Community" ]; then
    echo "  arm64:  ${RUNTIME_ARM64}/Standalone.app"
    echo "    Arch: $(lipo -info "${RUNTIME_ARM64}/Standalone.app/Contents/MacOS/Standalone-Community" 2>/dev/null || echo 'unknown')"
    echo "    Size: $(du -h "${RUNTIME_ARM64}/Standalone.app/Contents/MacOS/Standalone-Community" | cut -f1)"
fi
echo ""
echo "Runtime directory structure:"
ls -la "${RUNTIME_MAC}/" 2>/dev/null
echo ""
echo "=== build-standalones-mac.sh finished ==="
