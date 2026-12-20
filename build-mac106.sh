#!/bin/bash
###############################################################################
# build-mac106.sh
#
# Build the xt7a (LiveCode 7.4.1 fork) engine for 32-bit Intel macOS,
# targeting Mac OS X 10.6 (Snow Leopard) as the minimum version.
#
# Runs INSIDE the Snow Leopard QEMU VM (Mac OS X 10.6.8 / Xcode 3.2 /
# GCC 4.2). This is the "canary" build: the codebase has gained C++11
# usage since the original 10.6-era sources, and this build exists to
# find and log every incompatibility so it can be fixed upstream.
#
# Differences from build-mac32.sh (which targets 10.9+/libc++ on 10.13):
#   - MACOSX_DEPLOYMENT_TARGET=10.6, SDKROOT=macosx10.6
#   - GCC 4.2 only (no clang, no libc++, no -std=c++11 flag)
#   - xcodebuild -target (Xcode 3.2 has no -scheme)
#   - Full build log to _build/mac106/build-engine.log, errors echoed
#
# Usage:
#   bash build-mac106.sh              # Release build
#   bash build-mac106.sh debug        # Debug build
#   bash build-mac106.sh --list       # Just list available targets
###############################################################################
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONFIGURATION="${1:-Release}"
case "$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')" in
    release)   CONFIGURATION="Release" ;;
    debug)     CONFIGURATION="Debug" ;;
    --list|-l) LIST_ONLY=1 ;;
    *) echo "ERROR: Invalid configuration '$CONFIGURATION'. Use 'Release' or 'Debug'."; exit 1 ;;
esac

TARGET_ARCH="i386"
DEPLOYMENT_TARGET="10.6"
SDK_NAME="macosx10.6"
BUILD_DIR="_build/mac106"
CACHE_DIR="_cache/mac106"
APP_PATH="${BUILD_DIR}/${CONFIGURATION}/xt7a.app"
XCODE_PROJECT="build-mac/livecode/livecode.xcodeproj"

log() { echo ""; echo "=== $1 ==="; echo ""; }

# ---------------------------------------------------------------------------
log "STEP 1: Environment"
echo "Script dir:      $SCRIPT_DIR"
echo "Configuration:   $CONFIGURATION"
echo "Arch:            $TARGET_ARCH"
echo "Deployment:      $DEPLOYMENT_TARGET"
echo "macOS:           $(sw_vers -productVersion)"
echo "Xcode:           $(xcodebuild -version 2>&1 | head -1)"
echo ""
echo "SDKs available:"
xcodebuild -showsdks 2>/dev/null | sed 's/^/  /'
echo ""
echo "Available project targets:"
xcodebuild -list -project "$XCODE_PROJECT" 2>&1 | sed 's/^/  /'

if [ "${LIST_ONLY:-0}" = "1" ]; then exit 0; fi

# ---------------------------------------------------------------------------
log "STEP 1.5: Prebuilt libraries (OpenSSL/ICU/curl, i386)"
# The engine and externals link against prebuilt/lib/mac/*.a — the sync
# excludes the host's x86_64+arm64 set, so build the i386 set here.
bash "${SCRIPT_DIR}/build-mac106-prebuilts.sh" || {
    echo "ERROR: prebuilt library build failed"
    exit 1
}

# ---------------------------------------------------------------------------
log "STEP 2: Compile engine sources missing from generated project"
# Same trick as build-mac32.sh — but with GCC 4.2. No -std=c++11 (GCC 4.2
# doesn't know it); -std=c++98 is the maximum. C++11 usages in these files
# will surface here as compile errors — that is the point of the canary.
mkdir -p "${BUILD_DIR}/${CONFIGURATION}"
EXTRA_LIB="${SCRIPT_DIR}/${BUILD_DIR}/${CONFIGURATION}/libextraengine.a"
EXTRA_OBJS=""
rm -f "$EXTRA_LIB"
EXTRA_FAILED=0
for src in engine/src/respring.cpp engine/src/mediaexport.cpp engine/src/webdownload.cpp; do
    [ -f "$src" ] || { echo "  SKIP: $src (not present)"; continue; }
    obj="/tmp/$(basename "$src" .cpp)_mac106.o"
    g++-4.2 -arch i386 -x c++ \
        -fno-exceptions -fno-rtti -fpascal-strings \
        -D_MACOSX -DTARGET_PLATFORM_MACOS_X -D_RELEASE -DNDEBUG -DU_STATIC_IMPLEMENTATION \
        -isysroot "$(xcodebuild -version -sdk "$SDK_NAME" 2>/dev/null | sed -n 's/^[[:space:]]*Path: *//p')" \
        -mmacosx-version-min=${DEPLOYMENT_TARGET} \
        -I engine/include -I engine/src -I prebuilt/include \
        -I libfoundation/include -I libgraphics/include -I libcore/include \
        -I thirdparty/libgif/include -I thirdparty/libjpeg/include \
        -I thirdparty/libopenssl/include -I thirdparty/libpcre/include \
        -I thirdparty/libpng/include -I thirdparty/libz/include \
        -c "$src" -o "$obj" 2>&1 | tee "/tmp/$(basename "$src")_err.log" | head -30
    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        echo "  FAILED: $src (see /tmp/$(basename "$src")_err.log)"
        EXTRA_FAILED=1
    else
        EXTRA_OBJS="$EXTRA_OBJS $obj"
        echo "  Compiled: $src"
    fi
done
[ -n "$EXTRA_OBJS" ] && ar rcs "$EXTRA_LIB" $EXTRA_OBJS && echo "Created: $EXTRA_LIB"

# The 'server' target also pulls the archive (its newobj.o references the
# webDownload classes), but it links OpenSSL statically — the weak-link
# initialiser calls don't exist there. webdownload.cpp already skips them
# under -D_SERVER, so build a server-mode copy into its own archive.
SRV_LIB="${SCRIPT_DIR}/${BUILD_DIR}/${CONFIGURATION}/libextraengine-server.a"
SRV_OBJ="/tmp/webdownload_mac106_server.o"
rm -f "$SRV_LIB"
if [ -f engine/src/webdownload.cpp ]; then
    g++-4.2 -arch i386 -x c++ \
        -fno-exceptions -fno-rtti -fpascal-strings \
        -D_MACOSX -DTARGET_PLATFORM_MACOS_X -D_RELEASE -DNDEBUG -DU_STATIC_IMPLEMENTATION \
        -D_SERVER \
        -isysroot "$(xcodebuild -version -sdk "$SDK_NAME" 2>/dev/null | sed -n 's/^[[:space:]]*Path: *//p')" \
        -mmacosx-version-min=${DEPLOYMENT_TARGET} \
        -I engine/include -I engine/src -I prebuilt/include \
        -I libfoundation/include -I libgraphics/include -I libcore/include \
        -I thirdparty/libgif/include -I thirdparty/libjpeg/include \
        -I thirdparty/libopenssl/include -I thirdparty/libpcre/include \
        -I thirdparty/libpng/include -I thirdparty/libz/include \
        -c engine/src/webdownload.cpp -o "$SRV_OBJ" 2>&1 | tee "/tmp/webdownload_server_err.log" | head -30
    if [ ${PIPESTATUS[0]} -eq 0 ]; then
        ar rcs "$SRV_LIB" "$SRV_OBJ" && echo "Created: $SRV_LIB"
    else
        echo "  FAILED: webdownload.cpp server variant (see /tmp/webdownload_server_err.log)"
    fi
fi

# ---------------------------------------------------------------------------
log "STEP 2.5: Link shims for the 10.6 SDK"
# The generated projects assume a modern SDK layout. On 10.6:
#   * CoreGraphics/CoreText exist but are nested inside ApplicationServices
#     (top-level frameworks only in later releases) and ld refuses to link
#     them directly — the umbrella supplies the symbols, so stub dylibs
#     carrying the real install_name satisfy '-framework X' resolution.
#   * CoreMedia/AVFoundation never existed on 10.6 — empty stubs satisfy the
#     link flags; nothing on the <=10.6 code path references their symbols.
STUB_FW="${SCRIPT_DIR}/${BUILD_DIR}/frameworks"
AS_FW="/Developer/SDKs/MacOSX10.6.sdk/System/Library/Frameworks/ApplicationServices.framework/Frameworks"
mkdir -p "$STUB_FW"

# IMPORTANT: there must be NO CoreGraphics.framework / CoreText.framework
# dirs under $STUB_FW. When ld processes ApplicationServices' re-exported
# sub-frameworks it resolves them by name through the framework search
# paths — a stub named the same shadows the REAL nested dylib and nothing
# links. Delete any left over from earlier runs.
rm -rf "$STUB_FW/CoreGraphics.framework" "$STUB_FW/CoreText.framework"

# Empty stubs satisfy -framework resolution for frameworks that simply do
# not exist on 10.6 (no umbrella conflict possible). install_name is set to
# libSystem — always loaded anyway — so the recorded load command is a
# runtime no-op.
make_stub_fw() {  # $1 = name, $2 = install_name
    local fw="$1" iname="$2"
    mkdir -p "$STUB_FW/$fw.framework"
    # rm any previous entry first — if it were a symlink, gcc -o would
    # truncate through it into the real SDK dylib.
    rm -f "$STUB_FW/$fw.framework/$fw"
    printf 'void __xt7a_%s_stub(void){}\n' "$(echo "$fw" | tr '[:upper:]' '[:lower:]')" > "/tmp/${fw}stub.c"
    gcc-4.2 -arch i386 -dynamiclib "/tmp/${fw}stub.c" \
        -install_name "$iname" \
        -o "$STUB_FW/$fw.framework/$fw" || \
        echo "  WARNING: $fw stub failed to build"
}
make_stub_fw CoreMedia    "/usr/lib/libSystem.B.dylib"

# The explicit '-framework CoreGraphics/CoreText/CoreMedia' fileRefs still
# get injected by the generated projects — ld dedupes frameworks by bundle
# name, so they must be removed entirely, letting the ApplicationServices
# umbrella supply the symbols. The removal is applied to the VM's copies of
# the generated pbxprojs only — the host files stay correct for modern SDKs,
# where -framework CoreGraphics/CoreText/CoreMedia are still required.
for proj in build-mac/livecode/engine/engine.xcodeproj/project.pbxproj \
            build-mac/livecode/revpdfprinter/revpdfprinter.xcodeproj/project.pbxproj; do
    sed -i '' -e '/CoreGraphics\.framework in Frameworks/d' \
              -e '/CoreText\.framework in Frameworks/d' \
              -e '/CoreMedia\.framework in Frameworks/d' "$proj"
done

# Inject libextraengine.a (STEP 2's archive of engine sources missing from the
# generated project) into the executable targets' links. The mac32 script does
# this via a command-line OTHER_LDFLAGS override, but on Xcode 3.2 that
# setting also reaches libtool archive steps — so it is patched per-config
# here instead. Every OTHER_LDFLAGS in this project is on an executable
# target (archive targets have none).
sed -i '' "s|-weak_framework AVFoundation\"|-weak_framework AVFoundation ${EXTRA_LIB}\"|" \
    build-mac/livecode/engine/engine.xcodeproj/project.pbxproj

# The 'server' target has no OTHER_LDFLAGS in its configs, so the sed above
# does not reach it — insert one into each of its three config blocks
# (Debug/Fast/Release), identified by their stable UUIDs. It gets the
# _SERVER-compiled archive (no weak-link OpenSSL symbols).
awk -v lib="$SRV_LIB" '
    $0 ~ /(AC3DAEC3B6186C2175524DC7|261527090D70F1CE72894A26|661DEDD027D629F49B17E2B4) \/\* [A-Za-z]+ \*\/ = \{/ { srv=1 }
    srv && /buildSettings = \{/ {
        print
        print "\t\t\t\tOTHER_LDFLAGS = \"" lib "\";"
        srv=0
        next
    }
    { print }
' build-mac/livecode/engine/engine.xcodeproj/project.pbxproj \
    > /tmp/engineproj.tmp && mv /tmp/engineproj.tmp \
    build-mac/livecode/engine/engine.xcodeproj/project.pbxproj

# AVFoundation likewise never existed on 10.6. The engine targets link it via
# '-weak_framework AVFoundation', so an empty stub resolves the flag at link
# time and the recorded load command stays weak — dyld ignores it at runtime.
mkdir -p "$STUB_FW/AVFoundation.framework"
if [ ! -f "$STUB_FW/AVFoundation.framework/AVFoundation" ]; then
    printf 'void __xt7a_avf_stub(void){}\n' > /tmp/avfstub.c
    gcc-4.2 -arch i386 -dynamiclib /tmp/avfstub.c \
        -install_name /System/Library/Frameworks/AVFoundation.framework/Versions/A/AVFoundation \
        -o "$STUB_FW/AVFoundation.framework/AVFoundation" || \
        echo "  WARNING: AVFoundation stub failed to build"
fi

# CEF was never released for 10.6 and the framework binary is a downloaded
# artifact absent from this tree. external-revbrowser's copy phase only needs
# the directory to exist; revbrowser falls back to the WebKit browser at
# runtime, which is the intended 10.6 behaviour.
mkdir -p "prebuilt/lib/mac/Chromium Embedded Framework.framework/Versions/A"
touch "prebuilt/lib/mac/Chromium Embedded Framework.framework/Versions/A/Chromium Embedded Framework"

# ---------------------------------------------------------------------------
log "STEP 3: Engine build via xcodebuild"
echo "xcodebuild -project $XCODE_PROJECT -target LiveCode-all \\"
echo "    -configuration $CONFIGURATION ARCHS=$TARGET_ARCH \\"
echo "    SDKROOT=$SDK_NAME MACOSX_DEPLOYMENT_TARGET=$DEPLOYMENT_TARGET"
echo ""

# WARNING_CFLAGS=... : the generated projects bake in clang-only warning
# flags (-Werror=tautological-compare, -Wno-c++11-narrowing) which GCC 4.2
# rejects. Command-line settings override every target; warnings-as-errors
# would only drown the real canary signal anyway.
#
# NOTE: OTHER_LDFLAGS must NOT be overridden on the command line — it feeds
# libtool -static archive steps as well as links, and libtool rejects
# -framework/-l flags. AVFoundation is handled by the STEP 2.5 stub; the
# Foundation/libobjc gaps in reviphoneproxy / external-reviphone /
# osx-installer-stub are fixed by per-target OTHER_LDFLAGS in the pbxprojs.
# FRAMEWORK_SEARCH_PATHS: points ld at the STEP 2.5 shims for SDK gaps.
xcodebuild \
    -project "$XCODE_PROJECT" \
    -target "LiveCode-all" \
    -configuration "$CONFIGURATION" \
    ARCHS="$TARGET_ARCH" \
    WARNING_CFLAGS= \
    WARNING_CPLUSPLUSFLAGS= \
    GCC_TREAT_WARNINGS_AS_ERRORS=NO \
    FRAMEWORK_SEARCH_PATHS="$STUB_FW" \
    SDKROOT="$SDK_NAME" \
    MACOSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
    ONLY_ACTIVE_ARCH=NO \
    SYMROOT="$SCRIPT_DIR/${BUILD_DIR}" \
    OBJROOT="$SCRIPT_DIR/${CACHE_DIR}" \
    2>&1 | tee "${BUILD_DIR}/build-engine.log" | grep -E "error:|BUILD SUCCEEDED|BUILD FAILED|warning:.*(not found|deprecated)" | head -80

BUILD_RESULT=${PIPESTATUS[0]}
echo ""
echo "xcodebuild exit: $BUILD_RESULT"
echo "Error summary:"
grep -c "error:" "${BUILD_DIR}/build-engine.log" | sed 's/^/  error count: /'
grep "error:" "${BUILD_DIR}/build-engine.log" | sort -u | head -40

exit "$BUILD_RESULT"
