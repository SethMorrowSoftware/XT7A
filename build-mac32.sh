#!/bin/bash
###############################################################################
# build-mac32.sh
#
# Build the xt7a (LiveCode 7.4.1 fork) engine for 32-bit Intel (i386) macOS.
# Target: macOS 10.9 (Mavericks) and later.
# (10.6-10.8 are not reachable: the projects link libc++, and libc++
#  requires a 10.7+ deployment target — 10.9 is the safe C++11 floor.)
#
# This script is designed to run on macOS 10.13 (High Sierra) with Xcode 9.4+
# (last i386-capable toolchain family; verified against Xcode 10.1).
# It builds EVERYTHING from source — no prebuilts required on the machine.
#
# IMPORTANT — 32-BIT ISOLATION:
# This script must only run inside the DEDICATED 32-bit tree
# (~/Desktop/Livecode-Community-7.4.1-mac32-build on the build Mac).
# It writes i386 .a files into prebuilt/lib/mac/, overwriting the
# x86_64+arm64 libraries — inside that dedicated tree this is safe and
# intended, but it must never be run in the main source-of-truth tree.
#
# What this script does:
#   1. Builds OpenSSL, ICU, and curl from downloaded source (i386)
#   2. Places the .a files in prebuilt/lib/mac/ (inside the dedicated tree)
#   3. Builds the engine + all thirdparty libraries via Xcode (i386)
#   4. Builds all externals (i386)
#   5. Assembles the xt7a.app bundle
#   6. Copies IDE Tools and signs the bundle
#
# Usage:
#   bash build-mac32.sh              # Release build
#   bash build-mac32.sh debug        # Debug build
#   bash build-mac32.sh --skip-prebuilts  # Skip building OpenSSL/ICU/curl
#                                          # (if already built)
###############################################################################
set -u

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONFIGURATION="${1:-Release}"
SKIP_PREBUILTS=false
if [ "$CONFIGURATION" = "--skip-prebuilts" ]; then
    SKIP_PREBUILTS=true
    CONFIGURATION="Release"
fi
if [ "${2:-}" = "--skip-prebuilts" ]; then
    SKIP_PREBUILTS=true
fi

case "$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')" in
    release) CONFIGURATION="Release" ;;
    debug)   CONFIGURATION="Debug" ;;
    *) echo "ERROR: Invalid configuration '$CONFIGURATION'. Use 'Release' or 'Debug'."; exit 1 ;;
esac

# Target architecture and deployment target
TARGET_ARCH="i386"
DEPLOYMENT_TARGET="10.9"

# Paths
PREBUILT_DIR="thirdparty/intel-x32-mac"
PREBUILT_LIB_DIR="prebuilt/lib/mac"
BUILD_DIR="_build/mac32"
CACHE_DIR="_cache/mac32"
APP_PATH="${BUILD_DIR}/${CONFIGURATION}/xt7a.app"

# Xcode project
XCODE_WORKSPACE="build-mac/livecode/livecode.xcodeproj"
ENGINE_PROJECT="build-mac/livecode/engine/engine.xcodeproj"

# ---------------------------------------------------------------------------
# Helper functions
# ---------------------------------------------------------------------------
log() { echo ""; echo "=== $1 ==="; echo ""; }

fail() { echo "ERROR: $1"; exit 1; }

check_file() {
    if [ ! -f "$1" ]; then fail "Required file not found: $1"; fi
}

check_dir() {
    if [ ! -d "$1" ]; then fail "Required directory not found: $1"; fi
}

# ---------------------------------------------------------------------------
# Step 1: Environment checks
# ---------------------------------------------------------------------------
log "STEP 1: Environment checks"

echo "Script directory: $SCRIPT_DIR"
echo "Configuration: $CONFIGURATION"
echo "Target arch: $TARGET_ARCH"
echo "Deployment target: macOS $DEPLOYMENT_TARGET"
echo "Build output: $BUILD_DIR"
echo ""

echo "macOS version: $(sw_vers -productVersion 2>/dev/null || echo 'unknown')"
echo "Xcode version: $(xcodebuild -version 2>/dev/null | head -1 || echo 'not found')"
echo "Architecture: $(uname -m)"
echo "SDK: $(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo 'unknown')"
echo ""

# Check Xcode is available
if ! xcodebuild -version >/dev/null 2>&1; then
    fail "Xcode not found. Please install Xcode and run xcode-select --install."
fi

# Check for required directories
check_dir "build-mac/livecode"
check_dir "engine/src"
check_dir "thirdparty"
check_dir "prebuilt/include"

# Check for prebuilt build scripts
check_file "${PREBUILT_DIR}/versions.sh"
check_file "${PREBUILT_DIR}/build-openssl.sh"
check_file "${PREBUILT_DIR}/build-icu.sh"
check_file "${PREBUILT_DIR}/build-curl.sh"

echo "All checks passed."

# ---------------------------------------------------------------------------
# Step 2: Build prebuilts (OpenSSL, ICU, curl) from source
# ---------------------------------------------------------------------------
log "STEP 2: Build prebuilt libraries from source (i386)"

# Make prebuilt lib directory writable
mkdir -p "${PREBUILT_LIB_DIR}"
chmod -R u+w "${PREBUILT_LIB_DIR}" 2>/dev/null || true

# Function to check if a prebuilt already exists and is i386
check_prebuilt() {
    local lib="$1"
    local path="${PREBUILT_LIB_DIR}/${lib}"
    if [ -f "$path" ]; then
        local archs=$(lipo -info "$path" 2>&1 | sed 's/.*: //')
        if echo "$archs" | grep -q "i386"; then
            return 0  # Already has i386
        fi
    fi
    return 1  # Need to build
}

if [ "$SKIP_PREBUILTS" = "true" ]; then
    echo "Skipping prebuilt builds (--skip-prebuilts)"
else
    # --- OpenSSL ---
    NEED_OPENSSL=false
    for lib in libssl.a libcrypto.a libcustomssl.a libcustomcrypto.a; do
        if ! check_prebuilt "$lib"; then NEED_OPENSSL=true; break; fi
    done

    if [ "$NEED_OPENSSL" = "true" ]; then
        echo ""
        echo "Building OpenSSL..."
        bash "${PREBUILT_DIR}/build-openssl.sh"
        if [ $? -ne 0 ]; then fail "OpenSSL build failed"; fi
    else
        echo "OpenSSL prebuilts already exist (i386)"
    fi

    # --- ICU ---
    NEED_ICU=false
    for lib in libicudata.a libicui18n.a libicuio.a libicutu.a libicuuc.a; do
        if ! check_prebuilt "$lib"; then NEED_ICU=true; break; fi
    done

    if [ "$NEED_ICU" = "true" ]; then
        echo ""
        echo "Building ICU..."
        bash "${PREBUILT_DIR}/build-icu.sh"
        if [ $? -ne 0 ]; then fail "ICU build failed"; fi
    else
        echo "ICU prebuilts already exist (i386)"
    fi

    # --- curl ---
    NEED_CURL=false
    if ! check_prebuilt "libcurl.a"; then NEED_CURL=true; fi

    if [ "$NEED_CURL" = "true" ]; then
        echo ""
        echo "Building curl..."
        bash "${PREBUILT_DIR}/build-curl.sh"
        if [ $? -ne 0 ]; then fail "curl build failed"; fi
    else
        echo "curl prebuilts already exist (i386)"
    fi
fi

# Verify all prebuilts exist
echo ""
echo "Verifying prebuilts..."
PREBUILT_OK=1
for lib in libssl.a libcrypto.a libcustomssl.a libcustomcrypto.a \
           libicudata.a libicui18n.a libicuio.a libicutu.a libicuuc.a \
           libcurl.a; do
    if [ -f "${PREBUILT_LIB_DIR}/${lib}" ]; then
        echo "  OK: ${lib} ($(lipo -info "${PREBUILT_LIB_DIR}/${lib}" 2>&1 | sed 's/.*: //'))"
    else
        echo "  MISSING: ${lib}"
        PREBUILT_OK=0
    fi
done

if [ $PREBUILT_OK -eq 0 ]; then
    fail "Required prebuilts are missing. Build them first (remove --skip-prebuilts)."
fi

echo ""
echo "All prebuilts ready."

# ---------------------------------------------------------------------------
# Step 3: Build the engine and all thirdparty libraries
# ---------------------------------------------------------------------------
log "STEP 3: Build engine for i386 (macOS $DEPLOYMENT_TARGET+)"

# Clear extended attributes on existing app bundle
if [ -d "$APP_PATH" ]; then
    xattr -cr "$APP_PATH" 2>/dev/null || true
fi

# SDK with i386 support: Xcode 10's MacOSX10.14 SDK dropped i386 slices,
# so prefer an installed MacOSX10.13 SDK in ~/SDKs when present.
SDK_PATH="${SDK_PATH:-}"
if [ -z "$SDK_PATH" ]; then
    if [ -d "$HOME/SDKs/MacOSX10.13.sdk" ]; then
        SDK_PATH="$HOME/SDKs/MacOSX10.13.sdk"
    else
        SDK_PATH="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo 'macosx')"
    fi
fi
export SDK_PATH   # inherited by the thirdparty/intel-x32-mac prebuilt scripts
echo "Using SDK: ${SDK_PATH}"

# Build settings to override (projects are hardcoded to x86_64 / 10.9).
# -UseNewBuildSystem=NO: the new build system cannot resolve the legacy
# 10.13 SDK; the old build system works fine with it.
BUILD_OVERRIDES="ARCHS=${TARGET_ARCH} MACOSX_DEPLOYMENT_TARGET=${DEPLOYMENT_TARGET} SDKROOT=${SDK_PATH} ONLY_ACTIVE_ARCH=NO -UseNewBuildSystem=NO"

echo "Building with overrides: ${BUILD_OVERRIDES}"
echo ""

# Compile engine sources that are listed in engine-sources.gypi but missing
# from the generated Xcode project (never regenerated after they were added).
# Inject them into the final link via OTHER_LDFLAGS (same trick as
# build-release.sh uses for x86_64).
echo "Compiling engine sources missing from generated project..."
mkdir -p "${BUILD_DIR}/${CONFIGURATION}"
EXTRA_LIB="${SCRIPT_DIR}/${BUILD_DIR}/${CONFIGURATION}/libextraengine.a"
EXTRA_OBJS=""
rm -f "$EXTRA_LIB"
for src in engine/src/respring.cpp engine/src/mediaexport.cpp engine/src/webdownload.cpp; do
    if [ ! -f "$src" ]; then
        echo "  SKIP: $src (not present)"
        continue
    fi
    obj="/tmp/$(basename "$src" .cpp)_i386.o"
    clang++ -arch i386 -x c++ -std=c++11 -stdlib=libc++ \
        -fno-exceptions -fno-rtti -fpascal-strings -fno-threadsafe-statics \
        -D_MACOSX -DTARGET_PLATFORM_MACOS_X -D_RELEASE -DNDEBUG -DU_STATIC_IMPLEMENTATION \
        -isysroot "$SDK_PATH" \
        -mmacosx-version-min=${DEPLOYMENT_TARGET} \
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

# Build the engine using the development scheme (builds engine + all deps)
echo "Running xcodebuild (this may take a while)..."
xcodebuild \
    -project "$XCODE_WORKSPACE" \
    -scheme development \
    -configuration "$CONFIGURATION" \
    -arch ${TARGET_ARCH} \
    ${BUILD_OVERRIDES} \
    "OTHER_LDFLAGS=-weak_framework AVFoundation $EXTRA_LIB" \
    SYMROOT="$SCRIPT_DIR/${BUILD_DIR}" \
    OBJROOT="$SCRIPT_DIR/${CACHE_DIR}" \
    2>&1 | tee "${BUILD_DIR}/build-engine.log" | grep -E "error:|BUILD SUCCEEDED|BUILD FAILED|Undefined|warning:.*linker" | head -50

BUILD_RESULT=${PIPESTATUS[0]}

if [ $BUILD_RESULT -ne 0 ]; then
    echo ""
    echo "BUILD FAILED — check ${BUILD_DIR}/build-engine.log for details"
    exit 1
fi

echo ""
echo "Engine build succeeded."

# Verify the binary
BINARY="${APP_PATH}/Contents/MacOS/xt7a"
if [ -f "$BINARY" ]; then
    echo "Binary: $(lipo -info "$BINARY" 2>&1 | sed 's/.*: //')"
    echo "Size: $(du -h "$BINARY" | cut -f1)"
else
    fail "Engine binary not found at $BINARY"
fi

# ---------------------------------------------------------------------------
# Step 4: Build externals for i386
# ---------------------------------------------------------------------------
log "STEP 4: Build externals for i386"

EXTERNALS_BUILD_OK=1

# Function to build an external
build_external() {
    local project="$1"
    local target="$2"
    local name="$3"
    local extra_overrides="${4:-}"

    echo ""
    echo "--- Building external: ${name} ---"
    xcodebuild \
        -project "$project" \
        -target "$target" \
        -configuration "$CONFIGURATION" \
        -arch ${TARGET_ARCH} \
        ${BUILD_OVERRIDES} \
        ${extra_overrides} \
        SYMROOT="$SCRIPT_DIR/${BUILD_DIR}" \
        OBJROOT="$SCRIPT_DIR/${CACHE_DIR}" \
        2>&1 | grep -E "error:|BUILD SUCCEEDED|BUILD FAILED" | head -10

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        echo "  FAILED: ${name}"
        rm -rf "$SCRIPT_DIR/${BUILD_DIR}/${CONFIGURATION}/${name}.bundle"
        rm -rf "$SCRIPT_DIR/${BUILD_DIR}/${CONFIGURATION}/external-${name}.bundle"
        EXTERNALS_BUILD_OK=0
    else
        echo "  OK: ${name}"
    fi
}

# Regular externals
build_external "build-mac/livecode/revzip/revzip.xcodeproj" "external-revzip" "revzip"
build_external "build-mac/livecode/revxml/revxml.xcodeproj" "external-revxml" "revxml"
build_external "build-mac/livecode/revfont/revfont.xcodeproj" "external-revfont" "revfont"
build_external "build-mac/livecode/revspeech/revspeech.xcodeproj" "external-revspeech" "revspeech"
build_external "build-mac/livecode/revvideograbber/revvideograbber.xcodeproj" "external-revvideograbber" "revvideograbber"
build_external "build-mac/livecode/revdb/revdb.xcodeproj" "external-revdb" "revdb"

# Database drivers (in revdb project)
# dbmysql must compile against the locally built OpenSSL 1.0.1s headers (the
# tree's thirdparty/libopenssl headers are 1.1.x). It also references
# initialise_weak_link_ssl/crypto; on macOS these normally come from the
# ssl.mac.stubs object in libopenssl.a, but that object also stubs every real
# OpenSSL symbol, which collides with libcustomssl/libcustomcrypto. Since we
# link the real OpenSSL statically, a no-op stubs object is sufficient.
DBMYSQL_STUBS="${SCRIPT_DIR}/${BUILD_DIR}/dbmysql-ssl-stubs.o"
mkdir -p "${SCRIPT_DIR}/${BUILD_DIR}"
printf 'int initialise_weak_link_crypto(void) { return 1; }\nint initialise_weak_link_ssl(void) { return 1; }\n' | \
    clang -x c -arch ${TARGET_ARCH} -isysroot "$SDK_PATH" -mmacosx-version-min=${DEPLOYMENT_TARGET} -c -o "$DBMYSQL_STUBS" -

DBMYSQL_INCLUDES="\
${SCRIPT_DIR}/_build/prebuilts/openssl/install/i386/include \
${SCRIPT_DIR}/revdb/src \
${SCRIPT_DIR}/libexternal/include \
${SCRIPT_DIR}/thirdparty/libmysql/include \
${SCRIPT_DIR}/thirdparty/libmysql/src \
${SCRIPT_DIR}/thirdparty/libz/include \
${SCRIPT_DIR}/thirdparty/libz/src"
xcodebuild \
    -project "build-mac/livecode/revdb/revdb.xcodeproj" \
    -target "dbmysql" \
    -configuration "$CONFIGURATION" \
    -arch ${TARGET_ARCH} \
    ${BUILD_OVERRIDES} \
    "HEADER_SEARCH_PATHS=${DBMYSQL_INCLUDES}" \
    "OTHER_LDFLAGS=${DBMYSQL_STUBS}" \
    SYMROOT="$SCRIPT_DIR/${BUILD_DIR}" \
    OBJROOT="$SCRIPT_DIR/${CACHE_DIR}" \
    2>&1 | grep -E "error:|BUILD SUCCEEDED|BUILD FAILED" | head -10

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    echo "  FAILED: dbmysql"
    rm -rf "$SCRIPT_DIR/${BUILD_DIR}/${CONFIGURATION}/dbmysql.bundle"
    EXTERNALS_BUILD_OK=0
else
    echo "  OK: dbmysql"
fi

build_external "build-mac/livecode/revdb/revdb.xcodeproj" "dbodbc" "dbodbc"
build_external "build-mac/livecode/revdb/revdb.xcodeproj" "dbpostgresql" "dbpostgresql"
build_external "build-mac/livecode/revdb/revdb.xcodeproj" "dbsqlite" "dbsqlite"

# Mobile externals
build_external "build-mac/livecode/revmobile/revmobile.xcodeproj" "external-revandroid" "revandroid"
build_external "build-mac/livecode/revmobile/revmobile.xcodeproj" "external-reviphone" "reviphone"
build_external "build-mac/livecode/revmobile/revmobile.xcodeproj" "reviphoneproxy" "reviphoneproxy"

# Browser external (may fail if CEF is not available for i386 — non-fatal)
# Stage the i386 CEF framework (shipped inside ide/Tools) into
# prebuilt/lib/mac where the revbrowser project looks for it. This lives
# only inside this dedicated 32-bit tree and is a build artifact.
echo ""
echo "--- Building external: revbrowser (may fail if CEF unavailable) ---"
if [ ! -d "${PREBUILT_LIB_DIR}/Chromium Embedded Framework.framework" ] && \
   [ -d "ide/Tools/Externals/CEF/Chromium Embedded Framework.framework" ]; then
    cp -R "ide/Tools/Externals/CEF/Chromium Embedded Framework.framework" "${PREBUILT_LIB_DIR}/"
    echo "  Staged i386 CEF framework into ${PREBUILT_LIB_DIR}"
fi
xcodebuild \
    -project "build-mac/livecode/revbrowser/revbrowser.xcodeproj" \
    -target "external-revbrowser" \
    -configuration "$CONFIGURATION" \
    -arch ${TARGET_ARCH} \
    ${BUILD_OVERRIDES} \
    SYMROOT="$SCRIPT_DIR/${BUILD_DIR}" \
    OBJROOT="$SCRIPT_DIR/${CACHE_DIR}" \
    2>&1 | grep -E "error:|BUILD SUCCEEDED|BUILD FAILED" | head -10

if [ ${PIPESTATUS[0]} -ne 0 ]; then
    echo "  WARNING: revbrowser build failed (CEF may not be available for i386) — skipping"
else
    echo "  OK: revbrowser"
fi

if [ $EXTERNALS_BUILD_OK -ne 1 ]; then
    echo ""
    echo "WARNING: Some externals failed to build — continuing with what succeeded"
fi

echo ""
echo "Externals build phase complete."

# ---------------------------------------------------------------------------
# Step 5: Copy externals into app bundle
# ---------------------------------------------------------------------------
log "STEP 5: Copy externals into app bundle"

BUILT_EXTERNALS="${BUILD_DIR}/${CONFIGURATION}"
BUNDLE_EXTERNALS="${APP_PATH}/Contents/Tools/Externals"

# Copy IDE Tools first (includes Externals folder structure)
if [ -d "ide/Tools" ]; then
    if [ -d "${APP_PATH}/Contents/Tools" ]; then
        chmod -R u+w "${APP_PATH}/Contents/Tools" 2>/dev/null || true
        rm -rf "${APP_PATH}/Contents/Tools"
    fi
    cp -R ide/Tools "${APP_PATH}/Contents/Tools"
    echo "Copied IDE Tools to app bundle"
fi

# Create Tools symlink at app bundle root
if [ -d "${APP_PATH}/Contents/Tools" ] && [ ! -e "${APP_PATH}/Tools" ]; then
    ln -s Contents/Tools "${APP_PATH}/Tools"
    echo "Created Tools symlink"
fi

# Replace externals with freshly built i386 versions
echo ""
echo "Replacing externals with freshly built i386 versions..."

copy_external() {
    local name="$1"
    local src_dir="${BUILT_EXTERNALS}/${name}.bundle"
    local dst_dir="${BUNDLE_EXTERNALS}/${name}.bundle"

    if [ -d "$src_dir" ] && ls "$src_dir/Contents/MacOS/"* >/dev/null 2>&1; then
        rm -rf "$dst_dir"
        cp -R "$src_dir" "$dst_dir"
        echo "  Copied: ${name}.bundle"
    else
        rm -rf "$dst_dir"
        echo "  SKIP: ${name}.bundle (not built)"
    fi
}

# Regular externals
for name in revzip revxml revfont revspeech revvideograbber revdb revbrowser; do
    copy_external "$name"
done

# Mobile externals
for name in revandroid reviphone; do
    copy_external "$name"
done

# Database drivers
echo ""
echo "Database drivers..."
DRIVERS_SRC="${BUILT_EXTERNALS}"
DRIVERS_DST="${BUNDLE_EXTERNALS}/Database Drivers"
mkdir -p "$DRIVERS_DST"

for name in dbmysql dbodbc dbpostgresql dbsqlite; do
    drv_src="${DRIVERS_SRC}/${name}.bundle"
    drv_dst="${DRIVERS_DST}/${name}.bundle"
    if [ -d "$drv_src" ] && ls "$drv_src/Contents/MacOS/"* >/dev/null 2>&1; then
        rm -rf "$drv_dst"
        cp -R "$drv_src" "$drv_dst"
        echo "  Copied: ${name}.bundle"
    else
        rm -rf "$drv_dst"
        echo "  SKIP: ${name}.bundle (not built)"
    fi
done

echo ""
echo "Externals copied."

# ---------------------------------------------------------------------------
# Step 6: Verify and sign
# ---------------------------------------------------------------------------
log "STEP 6: Verify and code sign"

# Verify binary architecture
echo "Binary architecture:"
lipo -info "$BINARY" 2>&1

# Verify externals
echo ""
echo "Externals architectures:"
if [ -d "$BUNDLE_EXTERNALS" ]; then
    for b in "$BUNDLE_EXTERNALS"/*.bundle; do
        for f in "$b/Contents/MacOS/"*; do
            [ -f "$f" ] && printf "  %-20s %s\n" "$(basename "$f")" "$(lipo -info "$f" 2>&1 | sed 's/.*: //')"
        done
    done
fi

# Code signing
echo ""
echo "Applying ad-hoc code signing..."
xattr -cr "$APP_PATH" 2>/dev/null || true

# Sign externals first
if [ -d "$BUNDLE_EXTERNALS" ]; then
    for bundle in "$BUNDLE_EXTERNALS"/*.bundle; do
        [ -d "$bundle" ] && codesign --force --sign - "$bundle" 2>/dev/null
    done
    for bundle in "$BUNDLE_EXTERNALS/Database Drivers"/*.bundle; do
        [ -d "$bundle" ] && codesign --force --sign - "$bundle" 2>/dev/null
    done
fi

# Sign the app bundle
codesign --force --sign - "$APP_PATH" 2>&1 || echo "  (signing failed — non-fatal)"

# ---------------------------------------------------------------------------
# Step 7: Summary
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

echo "App bundle: $APP_PATH"
echo "Binary architecture: $(lipo -info "$BINARY" 2>/dev/null | sed 's/.*: //')"
echo "Binary size: $(du -h "$BINARY" | cut -f1)"
echo "Bundle size: $(du -sh "$APP_PATH" | cut -f1)"
echo ""
echo "App bundle contents:"
ls -la "${APP_PATH}/Contents/" 2>/dev/null
echo ""
echo "To run: Copy ${APP_PATH} to a location outside the project folder"
echo "        (e.g. Desktop) and double-click it."
echo ""
echo "Note: This is a 32-bit (i386) build targeting macOS ${DEPLOYMENT_TARGET}+."
echo "      It will run on macOS 10.9 through 10.14 (Mojave)."
echo "      macOS 10.15+ (Catalina) dropped 32-bit app support."
echo ""
echo "=== build-mac32.sh finished ==="
