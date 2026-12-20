#!/bin/bash
###############################################################################
# build-old-xcode.sh
#
# Build LiveCode 7.1.4 engine on macOS 10.15 with Xcode 11.3.1 (x86_64).
#
# This script is designed to run on a machine that may have no dependencies
# beyond macOS 10.15 and Xcode 11.3.1 installed. Everything the build needs
# is sourced from within the project folder. Any external tools that cannot
# be sourced from the project should be placed in thirdparty/legacy/.
#
# This script does NOT interfere with the current build process — it uses
# separate build output directories (_build/mac-legacy, _cache/mac-legacy).
#
# Usage:
#   bash build-old-xcode.sh              # Release build
#   bash build-old-xcode.sh debug        # Debug build
#
# Xcode selection: searches $XCODE_APP, xcode-select, /Applications,
# ~/Applications and Spotlight, preferring Xcode 11.x. Override with:
#   XCODE_APP=/path/to/Xcode.app bash build-old-xcode.sh
#
# Full verbose output is produced so you can see every step and diagnose
# any missing dependencies.
###############################################################################

set -u  # Error on undefined variables (but not -e, so we can report errors)

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CONFIGURATION="${1:-Release}"
# Normalize: accept any case (release, RELEASE, debug, Debug, etc.)
case "$(echo "$CONFIGURATION" | tr '[:upper:]' '[:lower:]')" in
    release) CONFIGURATION="Release" ;;
    debug)   CONFIGURATION="Debug" ;;
    *)
        echo "ERROR: Invalid configuration '$CONFIGURATION'. Use 'Release' or 'Debug'."
        exit 1
        ;;
esac

# Use separate build/cache dirs so we don't interfere with the current build
BUILD_DIR="_build/mac-legacy"
CACHE_DIR="_cache/mac-legacy"
APP_PATH="${BUILD_DIR}/${CONFIGURATION}/xt7a.app"

# Xcode project
XCODE_PROJECT="build-mac/livecode/livecode.xcodeproj"
SCHEME="development"

# Legacy third-party folder (for any external deps that need manual install)
LEGACY_DIR="thirdparty/legacy"

# ---------------------------------------------------------------------------
# Helper functions
# ---------------------------------------------------------------------------
log() { echo ""; echo "=== $1 ==="; echo ""; }

check_tool() {
    local tool="$1"
    local path
    path="$(which "$tool" 2>/dev/null)"
    if [ -z "$path" ]; then
        echo "  MISSING: $tool (not found in PATH)"
        return 1
    else
        echo "  FOUND: $tool -> $path"
        return 0
    fi
}

# ---------------------------------------------------------------------------
# Step 1: Locate Xcode
# ---------------------------------------------------------------------------
log "STEP 1: Locating Xcode"

xcode_version() {
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1/Contents/Info.plist" 2>/dev/null
}

xcode_has_macos_sdk() {
    local sdks="$1/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs"
    [ -d "$sdks" ] && ls "$sdks"/MacOSX*.sdk >/dev/null 2>&1
}

check_dev_tool() {
    # Resolve via xcrun so the check honors DEVELOPER_DIR
    local tool="$1" path
    path="$(xcrun -f "$tool" 2>/dev/null)"
    if [ -z "$path" ]; then
        echo "  MISSING: $tool (not found in selected Xcode)"
        return 1
    else
        echo "  FOUND: $tool -> $path"
        return 0
    fi
}

# Collect candidate Xcode installs, in priority order:
#   1. $XCODE_APP environment variable (explicit override)
#   2. Whatever xcode-select currently points at
#   3. /Applications/Xcode*.app and ~/Applications/Xcode*.app
#   4. Spotlight, if enabled (covers non-standard install locations)
#   5. Launch Services registry — knows every app the system has ever seen,
#      works even when Spotlight is disabled
#   6. A shallow glob over common install dirs as a last resort
XCODE_CANDIDATES=()

if [ -n "${XCODE_APP:-}" ]; then
    [ -d "$XCODE_APP" ] || echo "  WARNING: XCODE_APP='$XCODE_APP' does not exist"
    XCODE_CANDIDATES+=("$XCODE_APP")
fi

SELECTED_DIR="$(xcode-select -p 2>/dev/null || true)"
case "$SELECTED_DIR" in
    */Contents/Developer)
        XCODE_CANDIDATES+=("${SELECTED_DIR%/Contents/Developer}") ;;
    *CommandLineTools*)
        echo "  NOTE: xcode-select points at Command Line Tools — a full Xcode is required" ;;
esac

for app in /Applications/Xcode*.app "$HOME"/Applications/Xcode*.app; do
    [ -d "$app" ] && XCODE_CANDIDATES+=("$app")
done

# Spotlight — silently returns nothing when indexing is disabled
if command -v mdfind >/dev/null 2>&1; then
    while IFS= read -r app; do
        [ -n "$app" ] && [ -d "$app" ] && XCODE_CANDIDATES+=("$app")
    done <<EOF
$(mdfind "kMDItemCFBundleIdentifier == 'com.apple.dt.Xcode'" 2>/dev/null)
EOF
fi

# Launch Services registry — works with Spotlight disabled. Every Xcode that
# has ever been opened (or even just copied to an indexed volume and seen by
# Finder) is registered here.
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister"
if [ -x "$LSREGISTER" ]; then
    while IFS= read -r app; do
        [ -n "$app" ] && [ -d "$app" ] && XCODE_CANDIDATES+=("$app")
    done <<EOF
$("$LSREGISTER" -dump 2>/dev/null | sed -n 's/^.*path:[[:space:]]*\(.*Xcode[^\/]*\.app\).*/\1/p')
EOF
fi

# Last resort: shallow scan of common install locations (covers machines where
# the Xcode copy was never launched/registered, e.g. freshly un-xip'd).
# Globs, not find — BSD find on macOS has no -maxdepth. Unmatched globs expand
# literally and are skipped by the -d test.
for dir in /Applications "$HOME/Applications" "$HOME/Downloads" "$HOME/Desktop" /opt; do
    [ -d "$dir" ] || continue
    for app in "$dir"/Xcode*.app "$dir"/*/Xcode*.app; do
        [ -d "$app" ] && XCODE_CANDIDATES+=("$app")
    done
done

# Pick the first usable candidate, preferring Xcode 11.x (the toolchain this
# script targets on 10.15). A candidate is usable if it has xcodebuild and a
# macOS SDK.
XCODE=""
XCODE_VERSION=""
SEEN=" "
for app in "${XCODE_CANDIDATES[@]}"; do
    case "$SEEN" in *" $app "*) continue ;; esac
    SEEN="${SEEN}${app} "
    [ -d "$app" ] || continue
    if [ ! -x "$app/Contents/Developer/usr/bin/xcodebuild" ]; then
        echo "  skipping: $app (not a usable Xcode)"
        continue
    fi
    ver="$(xcode_version "$app")"
    if ! xcode_has_macos_sdk "$app"; then
        echo "  skipping: $app (Xcode ${ver:-?}, no macOS SDK)"
        continue
    fi
    echo "  found: $app (Xcode ${ver:-?})"
    case "$ver" in
        11.*) XCODE="$app"; XCODE_VERSION="$ver"; break ;;
        *)    [ -z "$XCODE" ] && { XCODE="$app"; XCODE_VERSION="${ver:-unknown}"; } ;;
    esac
done

if [ -z "$XCODE" ]; then
    echo ""
    echo "ERROR: No usable Xcode with a macOS SDK found."
    echo "Install Xcode 11.3.1 in /Applications, or point this script at it:"
    echo "  XCODE_APP=/path/to/Xcode.app bash build-old-xcode.sh"
    exit 1
fi

if [ "${XCODE_VERSION%%.*}" != "11" ]; then
    echo ""
    echo "WARNING: Selected Xcode $XCODE_VERSION — this script is intended"
    echo "for Xcode 11.3.1 on macOS 10.15. Continuing anyway."
fi

# DEVELOPER_DIR makes every tool (xcodebuild, xcrun, clang via the /usr/bin
# shims) use this Xcode for the rest of the script — no sudo/xcode-select.
export DEVELOPER_DIR="$XCODE/Contents/Developer"

echo ""
echo "Selected: $XCODE (Xcode $XCODE_VERSION)"
echo "DEVELOPER_DIR=$DEVELOPER_DIR"

# Warn about the two most common fresh-install gotchas (non-fatal)
if ! xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    echo "NOTE: Xcode may need first-launch component installation:"
    echo "  sudo \"$DEVELOPER_DIR/usr/bin/xcodebuild\" -runFirstLaunch"
fi
if ! xcodebuild -license check >/dev/null 2>&1; then
    echo "NOTE: Xcode license may not be accepted — run 'sudo xcodebuild -license accept' or open Xcode once"
fi

# ---------------------------------------------------------------------------
# Step 2: Environment checks
# ---------------------------------------------------------------------------
log "STEP 2: Environment checks"

echo "Script directory: $SCRIPT_DIR"
echo "Configuration: $CONFIGURATION"
echo "Build output: $BUILD_DIR"
echo "Cache output: $CACHE_DIR"
echo ""
echo "macOS version: $(sw_vers -productVersion 2>/dev/null || echo 'unknown')"
echo "Xcode version: $(xcodebuild -version 2>/dev/null | head -1 || echo 'not found')"
echo ""

echo "Checking required tools:"
TOOL_MISSING=0

check_tool "perl" || TOOL_MISSING=1
check_dev_tool "xcodebuild" || TOOL_MISSING=1
check_dev_tool "clang" || TOOL_MISSING=1
check_dev_tool "ar" || TOOL_MISSING=1
check_tool "tar" || TOOL_MISSING=1
check_tool "curl" || check_tool "wget" || TOOL_MISSING=1

# Python 2 is needed by gyp/gyp script (only if xcodeproj needs regenerating)
# The xcodeproj is pre-generated, so python2 is not strictly required for building.
# But some build phases might use it.
check_tool "python2" 2>/dev/null && echo "  (python2 available for gyp)" || echo "  NOTE: python2 not found — not needed if xcodeproj is pre-generated"
check_tool "python3" 2>/dev/null && echo "  (python3 available)" || echo "  NOTE: python3 not found"

if [ $TOOL_MISSING -eq 1 ]; then
    echo ""
    echo "ERROR: Required tools are missing."
    echo "On macOS 10.15, install Xcode 11.3.1 and Command Line Tools:"
    echo "  xcode-select --install"
    echo ""
    echo "If a tool is unavailable, you can place a standalone binary in:"
    echo "  ${LEGACY_DIR}/bin/"
    echo "and this script will add it to PATH."
    exit 1
fi

echo ""
echo "All required tools found."

# ---------------------------------------------------------------------------
# Step 3: Add legacy third-party to PATH if it exists
# ---------------------------------------------------------------------------
log "STEP 3: Legacy third-party setup"

if [ -d "${LEGACY_DIR}/bin" ]; then
    export PATH="${SCRIPT_DIR}/${LEGACY_DIR}/bin:${PATH}"
    echo "Added ${LEGACY_DIR}/bin to PATH"
else
    echo "No ${LEGACY_DIR}/bin directory (OK if not needed)"
fi

if [ -d "${LEGACY_DIR}/lib" ]; then
    export LIBRARY_PATH="${LEGACY_DIR}/lib:${LIBRARY_PATH:-}"
    echo "Added ${LEGACY_DIR}/lib to LIBRARY_PATH"
fi

if [ -d "${LEGACY_DIR}/include" ]; then
    export C_INCLUDE_PATH="${LEGACY_DIR}/include:${C_INCLUDE_PATH:-}"
    export CPLUS_INCLUDE_PATH="${LEGACY_DIR}/include:${CPLUS_INCLUDE_PATH:-}"
    echo "Added ${LEGACY_DIR}/include to include paths"
fi

# ---------------------------------------------------------------------------
# Step 4: Check prebuilt libraries
# ---------------------------------------------------------------------------
log "STEP 4: Checking prebuilt libraries"

PREBUILT_OK=1

echo "Checking prebuilt/lib/mac/:"
for lib in libcurl.a libicudata.a libicui18n.a libicuio.a libicutu.a libicuuc.a libcustomcrypto.a libcustomssl.a; do
    if [ -f "prebuilt/lib/mac/${lib}" ]; then
        echo "  FOUND: ${lib}"
    else
        echo "  MISSING: prebuilt/lib/mac/${lib}"
        PREBUILT_OK=0
    fi
done

echo ""
echo "Checking prebuilt/include/:"
for inc in openssl curl unicode; do
    if [ -d "prebuilt/include/${inc}" ]; then
        echo "  FOUND: prebuilt/include/${inc}/"
    else
        echo "  MISSING: prebuilt/include/${inc}/"
        PREBUILT_OK=0
    fi
done

if [ $PREBUILT_OK -eq 0 ]; then
    echo ""
    echo "Prebuilt libraries are missing. Attempting to fetch them..."
    echo ""
    if [ -f "prebuilt/fetch-libraries.sh" ]; then
        cd prebuilt
        bash ./fetch-libraries.sh mac 2>&1
        FETCH_RESULT=$?
        cd "$SCRIPT_DIR"
        if [ $FETCH_RESULT -ne 0 ]; then
            echo ""
            echo "WARNING: fetch-libraries.sh failed (exit $FETCH_RESULT)."
            echo "NOTE: downloads.livecode.com is defunct. The reliable fix is to copy"
            echo "prebuilt/lib/mac/ and prebuilt/include/ from a machine that already"
            echo "has them (they are gitignored, so a fresh clone will not)."
            echo ""
            echo "Required files for mac:"
            echo "  OpenSSL-1.1.1w-mac-Universal.tar.bz2"
            echo "  ICU-67.1-mac-Universal.tar.bz2"
            echo "  CEF-3.2062.1796-mac-Universal.tar.bz2"
            echo "  OpenSSL-1.1.1w-All-Universal-Headers.tar.bz2"
            echo "  ICU-67.1-All-Universal-Headers.tar.bz2"
            echo ""
            echo "Download and extract into prebuilt/"
            echo ""
            echo "Continuing anyway — build may fail if libraries are truly missing..."
        else
            echo "Prebuilt libraries fetched successfully."
        fi
    else
        echo "ERROR: prebuilt/fetch-libraries.sh not found."
        echo "Cannot fetch prebuilt libraries."
        exit 1
    fi
else
    echo ""
    echo "All prebuilt libraries present."
fi

# ---------------------------------------------------------------------------
# Step 5: Restore executable bits on scripts
# ---------------------------------------------------------------------------
log "STEP 5: Fixing script permissions"

# If the tree was copied via zip/Finder/USB, exec bits are lost and build
# phases that exec scripts directly (e.g. prebuilt/fetch-libraries.sh,
# tools/make_more_helpers.sh, tools/extract-debug-symbols.sh) fail with
# "Permission denied". Restore +x on every script before building.
FIXED_COUNT=0
while IFS= read -r f; do
    if [ -f "$f" ] && [ ! -x "$f" ]; then
        chmod +x "$f" 2>/dev/null && FIXED_COUNT=$((FIXED_COUNT+1))
    fi
done <<EOF
$(find . \( -name '*.sh' -o -name '*.pl' -o -name '*.py' \) -type f -not -path './.git/*' 2>/dev/null)
EOF

echo "Restored exec bit on ${FIXED_COUNT} script(s)"

# ---------------------------------------------------------------------------
# Step 6: SDK detection
# ---------------------------------------------------------------------------
log "STEP 6: SDK detection"

SDK_DIR="${DEVELOPER_DIR}/Platforms/MacOSX.platform/Developer/SDKs"

echo "macOS SDKs in selected Xcode:"
ls -1 "$SDK_DIR" 2>/dev/null | sed 's/^/  /'
echo ""

# Newest versioned SDK, via a portable numeric sort (BSD sort on 10.15 has
# no -V): strip "MacOSX"/".sdk", sort each dotted component numerically
LATEST_SDK="$(ls -1 "$SDK_DIR" 2>/dev/null \
    | sed -n 's/^MacOSX\([0-9][0-9.]*\)\.sdk$/\1/p' \
    | sort -t. -k1,1n -k2,2n -k3,3n \
    | tail -n 1)"

# Prefer the unversioned "macosx" alias; fall back to an explicit version
if [ -e "$SDK_DIR/MacOSX.sdk" ]; then
    OVERRIDE_SDKROOT="macosx"
elif [ -n "$LATEST_SDK" ]; then
    OVERRIDE_SDKROOT="macosx${LATEST_SDK}"
else
    echo "ERROR: no macOS SDK found in $SDK_DIR"
    exit 1
fi

# Prove the SDKROOT resolves under the selected toolchain before building —
# the generated project files bake in SDKROOT=macosx12.1, which does not
# exist on Xcode 11.3.1.
RESOLVED_SDK="$(xcodebuild -version -sdk "$OVERRIDE_SDKROOT" 2>/dev/null | sed -n 's/^[[:space:]]*Path: *//p')"
if [ -z "$RESOLVED_SDK" ] || [ ! -d "$RESOLVED_SDK" ]; then
    echo "ERROR: SDKROOT '$OVERRIDE_SDKROOT' did not resolve to an SDK on disk"
    exit 1
fi

echo "Using SDKROOT=${OVERRIDE_SDKROOT} -> ${RESOLVED_SDK}"
echo "This overrides the SDKROOT baked into the generated project files."

# The generated project targets macOS 10.15+ — override down to 10.9 so this
# build still produces an engine that runs on macOS 10.9 and later.
OVERRIDE_DEPLOYMENT="10.9"
echo "Using MACOSX_DEPLOYMENT_TARGET=${OVERRIDE_DEPLOYMENT} (project default is 10.15)"

# ---------------------------------------------------------------------------
# Step 7: Clear extended attributes on existing app bundle
# ---------------------------------------------------------------------------
log "STEP 7: Clear extended attributes"

if [ -d "$APP_PATH" ]; then
    echo "Clearing xattrs on existing $APP_PATH"
    xattr -cr "$APP_PATH" 2>/dev/null || true
    # Remove stale Tools symlink — unsealed root contents break codesigning
    if [ -L "$APP_PATH/Tools" ]; then
        rm "$APP_PATH/Tools"
    fi
else
    echo "No existing app bundle to clean"
fi

# ---------------------------------------------------------------------------
# Step 8: Build
# ---------------------------------------------------------------------------
log "STEP 8: Building (full verbose output)"

# Compile engine sources that are listed in engine-sources.gypi but missing
# from the generated Xcode project (never regenerated after they were added).
# Inject them into the final link via OTHER_LDFLAGS below.
EXTRA_LIB="${SCRIPT_DIR}/${BUILD_DIR}/${CONFIGURATION}/libextraengine.a"
echo "Compiling engine sources missing from generated project"
echo "  (x86_64, SDK ${OVERRIDE_SDKROOT}, min ${OVERRIDE_DEPLOYMENT})..."
mkdir -p "${BUILD_DIR}/${CONFIGURATION}"
if [ "$CONFIGURATION" = "Debug" ]; then
    EXTRA_DEFS="-D_DEBUG"
else
    EXTRA_DEFS="-D_RELEASE -DNDEBUG"
fi
EXTRA_OBJS=""
rm -f "$EXTRA_LIB"
for src in engine/src/respring.cpp engine/src/mediaexport.cpp engine/src/webdownload.cpp; do
    if [ ! -f "$src" ]; then
        echo "  SKIP: $src (not present)"
        continue
    fi
    obj="/tmp/$(basename "$src" .cpp)_legacy_x86_64.o"
    clang++ -arch x86_64 -x c++ -std=c++11 -stdlib=libc++ \
        -fno-exceptions -fno-rtti -fpascal-strings -fno-threadsafe-statics \
        -D_MACOSX -DTARGET_PLATFORM_MACOS_X ${EXTRA_DEFS} -DU_STATIC_IMPLEMENTATION \
        -isysroot "$RESOLVED_SDK" \
        -mmacosx-version-min="${OVERRIDE_DEPLOYMENT}" \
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

echo "xcodebuild command:"
echo "  xcodebuild \\"
echo "    -project ${XCODE_PROJECT} \\"
echo "    -scheme ${SCHEME} \\"
echo "    -configuration ${CONFIGURATION} \\"
echo "    -arch x86_64 \\"
echo "    SDKROOT=${OVERRIDE_SDKROOT} \\"
echo "    MACOSX_DEPLOYMENT_TARGET=${OVERRIDE_DEPLOYMENT} \\"
echo "    SYMROOT=\$(SOLUTION_DIR)/${BUILD_DIR} \\"
echo "    OBJROOT=\$(SOLUTION_DIR)/${CACHE_DIR} \\"
echo "    OTHER_LDFLAGS=-weak_framework AVFoundation ${EXTRA_LIB}"
echo ""

# Build with full verbose output — no output filtering
# Override SDKROOT to use available SDK and MACOSX_DEPLOYMENT_TARGET for 10.9
# Override SYMROOT and OBJROOT to use separate directories (don't interfere with current build)
xcodebuild \
    -project "$XCODE_PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -arch x86_64 \
    SDKROOT="${OVERRIDE_SDKROOT}" \
    MACOSX_DEPLOYMENT_TARGET="${OVERRIDE_DEPLOYMENT}" \
    SYMROOT='$(SOLUTION_DIR)/_build/mac-legacy' \
    OBJROOT='$(SOLUTION_DIR)/_cache/mac-legacy' \
    "OTHER_LDFLAGS=-weak_framework AVFoundation ${EXTRA_LIB}" \
    2>&1

BUILD_EXIT=$?

echo ""
echo "xcodebuild exit code: $BUILD_EXIT"

if [ $BUILD_EXIT -ne 0 ]; then
    echo ""
    echo "BUILD FAILED (exit $BUILD_EXIT)"
    echo ""
    echo "Common issues on macOS 10.15 / Xcode 11.3.1:"
    echo "  1. Missing SDK — ensure Xcode 11.3.1 is properly installed"
    echo "  2. API availability — some macOS 14 APIs may not exist in 10.15 SDK"
    echo "  3. Missing prebuilt libraries — see Step 4 above"
    echo "  4. Code signing failures — usually non-fatal, check if binary was produced"
    echo ""
    echo "Check the full output above for the specific error."
    echo ""
    echo "If the binary was produced despite signing errors, check:"
    echo "  ${APP_PATH}/Contents/MacOS/xt7a"
    exit $BUILD_EXIT
fi

# ---------------------------------------------------------------------------
# Step 9: Copy IDE Tools into app bundle
# ---------------------------------------------------------------------------
log "STEP 9: Copy IDE Tools"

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
# Step 10: Generate icon and re-sign app bundle
# ---------------------------------------------------------------------------
log "STEP 10: Icon and code signing"

# NOTE: no Tools symlink at app bundle root — unsealed root contents break codesigning

# Install a proper .icns — the icons in engine/rsrc are old icp4-type files
# that render mangled on modern macOS. Prefer the prebuilt icns shipped in
# the repo (engine/rsrc/OLD-MAC-RSRC); fall back to generating one from a PNG.
ICON_RSRC="engine/rsrc/OLD-MAC-RSRC"
ICON_PNG="${ICON_PNG:-${ICON_RSRC}/xt7a-icon.png}"
if [ ! -f "$ICON_PNG" ]; then
    ICON_PNG="branding/xt7a-icon.png"
fi
if [ -f "${ICON_RSRC}/xt7a-icon.icns" ]; then
    cp "${ICON_RSRC}/xt7a-icon.icns" "${APP_PATH}/Contents/Resources/LiveCode.icns"
    cp "${ICON_RSRC}/xt7a-icon.icns" "${APP_PATH}/Contents/Resources/Standalone.icns"
    echo "Installed LiveCode.icns and Standalone.icns from ${ICON_RSRC}"
elif [ -f "$ICON_PNG" ]; then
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
    echo "WARNING: no icon source found; keeping existing icns files"
fi

# Re-sign the app bundle so Tools/externals/icons are inside the seal
if [ -d "$APP_PATH" ]; then
    codesign --force --sign - "$APP_PATH" 2>&1 || true
fi

# ---------------------------------------------------------------------------
# Step 11: Verify build output
# ---------------------------------------------------------------------------
log "STEP 11: Verify build output"

BINARY="${APP_DIR}/MacOS/xt7a"
if [ -f "$BINARY" ]; then
    echo "Binary exists: $BINARY"
    echo "Binary type: $(file "$BINARY")"
    echo "Binary size: $(du -h "$BINARY" | cut -f1)"
    echo ""
    echo "App bundle contents:"
    ls -la "$APP_DIR/" 2>/dev/null
    echo ""
    echo "BUILD COMPLETE"
    echo ""
    echo "To run: Copy ${APP_PATH} to a location outside the project folder"
    echo "        (e.g. Desktop) and double-click it."
    echo ""
    echo "Or run directly:"
    echo "  ${BINARY}"
else
    echo "ERROR: Binary not found at $BINARY"
    echo "The build may have failed silently. Check the output above."
    exit 1
fi

echo ""
echo "=== build-old-xcode.sh finished ==="
