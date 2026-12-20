#!/bin/bash
###############################################################################
# build-standalones-win.sh
#
# Build LiveCode 7.1.4 standalone engine for Windows:
#   - Windows x64 (x86_64)
#
# This script must be run on a Windows machine (or under Wine) with Visual
# Studio 2010+ and Perl installed.
#
# The standalone engine is what gets deployed into ide/Tools/Runtime/
# and used by the IDE's "Save as Standalone" feature.
#
# Usage:
#   bash build-standalones-win.sh              # Release build (default)
#   bash build-standalones-win.sh debug        # Debug build
###############################################################################

set -eu

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

BUILDTYPE="${1:-Release}"
case "$(echo "$BUILDTYPE" | tr '[:upper:]' '[:lower:]')" in
    release) BUILDTYPE="Release" ;;
    debug)   BUILDTYPE="Debug" ;;
    *)
        echo "ERROR: Invalid build type '$BUILDTYPE'. Use 'Release' or 'Debug'."
        exit 1
        ;;
esac

# Path to the 9.6.3 project (source for borrowing prebuilt Windows libs).
# Override with the LIVECODE_963 env var if the 9.6.3 checkout lives elsewhere.
# Default: sibling directory next to this project.
LIVECODE_963="${LIVECODE_963:-${SCRIPT_DIR}/../livecode}"

# Runtime output directory
RUNTIME_WIN="ide/Tools/Runtime/Windows"
RUNTIME_X86_64="${RUNTIME_WIN}/x86-64"

# Build output directory
BUILD_DIR="build-win-x86_64"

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
# Pre-flight checks
# ---------------------------------------------------------------------------
log "PRE-FLIGHT CHECKS"

# On Windows under Git Bash, check for msbuild
if command -v msbuild >/dev/null 2>&1; then
    echo "msbuild: $(msbuild /version 2>&1 | head -1)"
elif command -v wine >/dev/null 2>&1; then
    echo "wine: $(wine --version 2>&1)"
    echo "Build will use Wine + make.cmd"
else
    echo "WARNING: Neither msbuild nor wine found in PATH."
    echo "  On native Windows: ensure Visual Studio is installed and in PATH"
    echo "  On Linux/macOS:   ensure Wine is installed"
fi

echo "Perl:    $(perl -e 'print $];' 2>/dev/null || echo 'not found')"
echo "Arch:    $(uname -m)"
echo "Build:   ${BUILDTYPE}"
echo ""

# ---------------------------------------------------------------------------
# Set up prebuilt Windows x86_64 libraries
# ---------------------------------------------------------------------------
log "SETTING UP PREBUILT WINDOWS x86_64 LIBRARIES"

PREBUILT_WIN_DIR="${SCRIPT_DIR}/prebuilt/lib/win/x86_64"

NEEDS_COPY=0
if [ ! -d "${PREBUILT_WIN_DIR}" ]; then
    NEEDS_COPY=1
else
    for lib in libcustomcrypto.a libcustomssl.a libcurl.a libicudata.a libicui18n.a libicuuc.a; do
        if [ ! -f "${PREBUILT_WIN_DIR}/${lib}" ]; then
            NEEDS_COPY=1
            break
        fi
    done
fi

if [ "${NEEDS_COPY}" -eq 1 ]; then
    echo "Copying prebuilt Windows x86_64 libraries from 9.6.3 project..."

    if [ ! -d "${LIVECODE_963}/prebuilt/lib/win/x86_64" ]; then
        echo "ERROR: 9.6.3 prebuilt Windows x86_64 libs not found at:"
        echo "  ${LIVECODE_963}/prebuilt/lib/win/x86_64"
        echo ""
        echo "Set LIVECODE_963 environment variable to the 9.6.3 project path."
        exit 1
    fi

    mkdir -p "${PREBUILT_WIN_DIR}"

    for lib in \
        libcurl.a \
        libcustomcrypto.a \
        libcustomssl.a \
        libicudata.a \
        libicui18n.a \
        libicuio.a \
        libicutu.a \
        libicuuc.a \
        libssl.a \
        libcrypto.a
    do
        if [ -f "${LIVECODE_963}/prebuilt/lib/win/x86_64/${lib}" ]; then
            cp "${LIVECODE_963}/prebuilt/lib/win/x86_64/${lib}" "${PREBUILT_WIN_DIR}/"
            echo "  Copied: ${lib}"
        else
            echo "  WARNING: ${lib} not found in 9.6.3 prebuilts"
        fi
    done

    # ICU 67.1 removed layout engine libs - create empty stubs
    for stublib in libicule.a libiculx.a; do
        if [ ! -f "${PREBUILT_WIN_DIR}/${stublib}" ]; then
            echo "  Creating empty stub: ${stublib}"
            ar rcs "${PREBUILT_WIN_DIR}/${stublib}"
        fi
    done

    echo "Prebuilt libraries setup complete."
else
    echo "Prebuilt Windows x86_64 libraries already present."
fi

echo ""
echo "Contents of ${PREBUILT_WIN_DIR}/:"
ls -la "${PREBUILT_WIN_DIR}/" 2>/dev/null || echo "  (directory not found)"

# ---------------------------------------------------------------------------
# Patch fetch-libraries.sh to skip download if libs already present
# ---------------------------------------------------------------------------
log "CHECKING fetch-libraries.sh"

FETCH_LIBS="${SCRIPT_DIR}/prebuilt/fetch-libraries.sh"
FETCH_PATCH_MARKER="# LOCAL-PATCH: skip-download-if-present"

if ! grep -q "${FETCH_PATCH_MARKER}" "${FETCH_LIBS}" 2>/dev/null; then
    echo "Patching fetch-libraries.sh to skip downloads when libs are already present..."

    PATCH_SCRIPT=$(cat <<'PATCH_EOF'
# LOCAL-PATCH: skip-download-if-present
# If libraries for the requested platforms are already present locally,
# skip the download entirely (the online prebuilt URLs are no longer available).
SKIP_ALL=1
for PLATFORM_ARG in "$@"; do
    PLATFORM_ARG=$(basename "$PLATFORM_ARG")
    LIB_DIR="${EXTRACT_DIR}/lib/${PLATFORM_ARG}"
    if [ ! -d "${LIB_DIR}" ] || [ -z "$(ls -A "${LIB_DIR}" 2>/dev/null)" ]; then
        SKIP_ALL=0
    fi
done
if [ "${SKIP_ALL}" -eq 1 ]; then
    echo "All requested prebuilt libraries already present locally. Skipping fetch."
    exit 0
fi
PATCH_EOF
)

    TEMP_FILE=$(mktemp)
    AWK_INSERTED=0
    while IFS= read -r line; do
        echo "${line}" >> "${TEMP_FILE}"
        if [ "${AWK_INSERTED}" -eq 0 ] && echo "${line}" | grep -q '^fi$'; then
            if grep -q 'PREBUILT_CACHE_DIR' "${TEMP_FILE}" 2>/dev/null; then
                echo "${PATCH_SCRIPT}" >> "${TEMP_FILE}"
                AWK_INSERTED=1
            fi
        fi
    done < "${FETCH_LIBS}"

    if [ "${AWK_INSERTED}" -eq 1 ]; then
        cp "${TEMP_FILE}" "${FETCH_LIBS}"
        chmod +x "${FETCH_LIBS}"
        echo "fetch-libraries.sh patched successfully."
    else
        echo "WARNING: Could not patch fetch-libraries.sh."
    fi
    rm -f "${TEMP_FILE}"
else
    echo "fetch-libraries.sh already patched."
fi

# ---------------------------------------------------------------------------
# Configure the build with GYP
# ---------------------------------------------------------------------------
log "CONFIGURING BUILD (GYP)"

echo "Running: ./config.sh --platform win-x86_64 --generator-output ${BUILD_DIR}/livecode"
echo ""

./config.sh --platform win-x86_64 --generator-output "${BUILD_DIR}/livecode"

echo ""
echo "GYP configuration complete."

# ---------------------------------------------------------------------------
# Build the standalone target
# ---------------------------------------------------------------------------
log "BUILDING STANDALONE"

# On native Windows, use msbuild directly
# Under Wine, use make.cmd
if command -v msbuild >/dev/null 2>&1; then
    echo "Building with msbuild (native Windows)..."
    echo ""

    cd "${BUILD_DIR}"
    if [ -f "livecode/livecode.sln" ]; then
        msbuild "livecode/livecode.sln" \
            /fl /flp:Verbosity=normal /nologo \
            /p:Configuration="${BUILDTYPE}" \
            /t:standalone \
            /m:1
    else
        echo "ERROR: Solution file not found at ${BUILD_DIR}/livecode/livecode.sln"
        cd "$SCRIPT_DIR"
        exit 1
    fi
    cd "$SCRIPT_DIR"
else
    echo "Building with Wine + make.cmd..."
    echo ""

    export BUILDTYPE
    export BUILD_EDITION=community

    cd "${BUILD_DIR}"
    wine /K ../make.cmd
    BUILD_EXIT=$?
    cd "$SCRIPT_DIR"

    if [ $BUILD_EXIT -ne 0 ]; then
        echo "ERROR: Build failed (exit $BUILD_EXIT)"
        exit $BUILD_EXIT
    fi
fi

echo ""
echo "Build completed."

# ---------------------------------------------------------------------------
# Find and copy the standalone binary
# ---------------------------------------------------------------------------
log "COPYING STANDALONE TO RUNTIME"

# The standalone binary output path depends on the build system
# msbuild: build-win-x86_64/livecode/out/<Config>/standalone-community.exe
# Wine:    build-win-x86_64/livecode/Default/<Config>/standalone-community.exe
STANDALONE_BIN=""

for candidate in \
    "${BUILD_DIR}/livecode/out/${BUILDTYPE}/standalone-community.exe" \
    "${BUILD_DIR}/livecode/out/${BUILDTYPE}/standalone-community" \
    "${BUILD_DIR}/livecode/Default/${BUILDTYPE}/standalone-community.exe" \
    "${BUILD_DIR}/livecode/Default/${BUILDTYPE}/standalone-community"
do
    if [ -f "$candidate" ]; then
        STANDALONE_BIN="$candidate"
        break
    fi
done

if [ -n "$STANDALONE_BIN" ]; then
    echo "Standalone binary found: ${STANDALONE_BIN}"
    echo "Size: $(du -h "${STANDALONE_BIN}" | cut -f1)"

    # Copy to Runtime directory
    mkdir -p "${RUNTIME_X86_64}"
    cp "${STANDALONE_BIN}" "${RUNTIME_X86_64}/Standalone.exe"
    echo "  Copied: Standalone.exe"

    # Copy externals from existing x86-32 if not present
    if [ ! -d "${RUNTIME_X86_64}/Externals" ]; then
        if [ -d "${RUNTIME_WIN}/x86-32/Externals" ]; then
            cp -R "${RUNTIME_WIN}/x86-32/Externals" "${RUNTIME_X86_64}/Externals"
            echo "  Copied: Externals/"
        fi
    fi

    # Copy support files from existing x86-32 if not present
    if [ ! -d "${RUNTIME_X86_64}/Support" ]; then
        if [ -d "${RUNTIME_WIN}/x86-32/Support" ]; then
            cp -R "${RUNTIME_WIN}/x86-32/Support" "${RUNTIME_X86_64}/Support"
            echo "  Copied: Support/"
        fi
    fi

    # Copy manifest templates from existing x86-32 if not present
    for manifest in w32-manifest-template-dpiaware.xml w32-manifest-template-trustinfo.xml w32-manifest-template.xml; do
        if [ ! -f "${RUNTIME_X86_64}/${manifest}" ]; then
            if [ -f "${RUNTIME_WIN}/x86-32/${manifest}" ]; then
                cp "${RUNTIME_WIN}/x86-32/${manifest}" "${RUNTIME_X86_64}/"
                echo "  Copied: ${manifest}"
            fi
        fi
    done
else
    echo "ERROR: Standalone binary not found."
    echo "  Searched in:"
    echo "    ${BUILD_DIR}/livecode/out/${BUILDTYPE}/standalone-community.exe"
    echo "    ${BUILD_DIR}/livecode/out/${BUILDTYPE}/standalone-community"
    echo "    ${BUILD_DIR}/livecode/Default/${BUILDTYPE}/standalone-community.exe"
    echo "    ${BUILD_DIR}/livecode/Default/${BUILDTYPE}/standalone-community"
    echo ""
    echo "  Check the build output above for the actual output path."
    exit 1
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

echo "Standalone engine built:"
echo ""
if [ -f "${RUNTIME_X86_64}/Standalone.exe" ]; then
    echo "  x64: ${RUNTIME_X86_64}/Standalone.exe"
    echo "    Size: $(du -h "${RUNTIME_X86_64}/Standalone.exe" | cut -f1)"
fi
echo ""
echo "Runtime directory structure:"
ls -la "${RUNTIME_WIN}/" 2>/dev/null
echo ""

# Clean up generated IDE log (not needed after build)
rm -f "${SCRIPT_DIR}/ide/environment_log.txt" 2>/dev/null || true

echo "=== build-standalones-win.sh finished ==="
