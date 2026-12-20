#!/bin/bash
###############################################################################
# build-standalones-linux.sh
#
# Build LiveCode 7.1.4 standalone engines for Linux:
#   - Linux x64 (x86_64)
#   - Linux x32 (x86)
#
# This script must be run on a Linux machine with GCC, Python 2, and Perl.
# It uses prebuilt third-party libraries borrowed from the LiveCode 9.6.3
# project, plus third-party libraries built from source via GYP.
#
# The standalone engine is what gets deployed into ide/Tools/Runtime/
# and used by the IDE's "Save as Standalone" feature.
#
# Usage:
#   bash build-standalones-linux.sh              # Release build (default)
#   bash build-standalones-linux.sh debug        # Debug build
#   bash build-standalones-linux.sh x64          # Only build x64
#   bash build-standalones-linux.sh x32          # Only build x32
###############################################################################

set -eu

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

BUILDTYPE="${1:-Release}"
ARCH_FILTER=""

case "$(echo "$BUILDTYPE" | tr '[:upper:]' '[:lower:]')" in
    release) BUILDTYPE="Release" ;;
    debug)   BUILDTYPE="Debug" ;;
    x64)     BUILDTYPE="Release"; ARCH_FILTER="x64" ;;
    x32)     BUILDTYPE="Release"; ARCH_FILTER="x32" ;;
    *)
        echo "ERROR: Invalid argument '$BUILDTYPE'. Use 'Release', 'Debug', 'x64', or 'x32'."
        exit 1
        ;;
esac

# Path to the 9.6.3 project (source for borrowing prebuilt Linux libs).
# Override with the LIVECODE_963 env var if the 9.6.3 checkout lives elsewhere.
# Default: sibling directory next to this project.
LIVECODE_963="${LIVECODE_963:-${SCRIPT_DIR}/../livecode}"

# Runtime output directories
RUNTIME_LINUX="ide/Tools/Runtime/Linux"
RUNTIME_X86_64="${RUNTIME_LINUX}/x86-64"
RUNTIME_X86="${RUNTIME_LINUX}/x86-32"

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

check_tool python
check_tool gcc
check_tool g++
check_tool make
check_tool perl
check_tool ar

echo "Python:  $(python --version 2>&1)"
echo "GCC:     $(gcc -dumpversion)"
echo "G++:     $(g++ -dumpversion)"
echo "Make:    $(make --version 2>&1 | head -1)"
echo "Perl:    $(perl -e 'print $];' 2>/dev/null)"
echo "Arch:    $(uname -m)"
echo "Build:   ${BUILDTYPE}"
if [ -n "$ARCH_FILTER" ]; then
    echo "Filter:  only ${ARCH_FILTER}"
fi
echo ""

# ICU 67 headers require C++11
export CXX_STD=gnu++11

# ---------------------------------------------------------------------------
# Set up Python 2 (GYP requires Python 2)
# ---------------------------------------------------------------------------
PYTHON2_DIR="${SCRIPT_DIR}/thirdparty/python2/install/bin"
if [ -x "${PYTHON2_DIR}/python2" ]; then
    export PATH="${PYTHON2_DIR}:${PATH}"
    echo "Using bundled Python 2: $(python2 --version 2>&1)"
else
    if ! command -v python2 >/dev/null 2>&1; then
        echo "ERROR: Python 2 not found. Expected at ${PYTHON2_DIR}/python2"
        exit 1
    fi
    echo "Using system Python 2: $(python2 --version 2>&1)"
fi

# ---------------------------------------------------------------------------
# Set up prebuilt Linux libraries
# ---------------------------------------------------------------------------
setup_prebuilt_libs() {
    local ARCH_DIR="$1"
    local PREBUILT_DIR="$2"

    log "SETTING UP PREBUILT LINUX ${ARCH_DIR} LIBRARIES"

    NEEDS_COPY=0
    if [ ! -d "${PREBUILT_DIR}" ]; then
        NEEDS_COPY=1
    else
        for lib in libcustomcrypto.a libcustomssl.a libcurl.a libicudata.a libicui18n.a libicuuc.a; do
            if [ ! -f "${PREBUILT_DIR}/${lib}" ]; then
                NEEDS_COPY=1
                break
            fi
        done
    fi

    if [ "${NEEDS_COPY}" -eq 1 ]; then
        if [ "${ARCH_DIR}" = "x86" ]; then
            echo "Building 32-bit prebuilt libraries from source..."
            "${SCRIPT_DIR}/build-prebuilt-linux-x86.sh"
        else
            echo "Copying prebuilt Linux ${ARCH_DIR} libraries from 9.6.3 project..."

            if [ ! -d "${LIVECODE_963}/prebuilt/lib/linux/${ARCH_DIR}" ]; then
                echo "ERROR: 9.6.3 prebuilt Linux ${ARCH_DIR} libs not found at:"
                echo "  ${LIVECODE_963}/prebuilt/lib/linux/${ARCH_DIR}"
                echo ""
                echo "Set LIVECODE_963 environment variable to the 9.6.3 project path."
                exit 1
            fi

            mkdir -p "${PREBUILT_DIR}"

            for lib in \
                libcurl.a \
                libcustomcrypto.a \
                libcustomssl.a \
                libicudata.a \
                libicui18n.a \
                libicuio.a \
                libicutu.a \
                libicuuc.a
            do
                if [ -f "${LIVECODE_963}/prebuilt/lib/linux/${ARCH_DIR}/${lib}" ]; then
                    cp "${LIVECODE_963}/prebuilt/lib/linux/${ARCH_DIR}/${lib}" "${PREBUILT_DIR}/"
                    echo "  Copied: ${lib}"
                else
                    echo "  WARNING: ${lib} not found in 9.6.3 prebuilts"
                fi
            done

            # ICU 67.1 removed layout engine libs - create empty stubs
            for stublib in libicule.a libiculx.a; do
                if [ ! -f "${PREBUILT_DIR}/${stublib}" ]; then
                    echo "  Creating empty stub: ${stublib}"
                    ar rcs "${PREBUILT_DIR}/${stublib}"
                fi
            done

            echo "Prebuilt libraries setup complete."
        fi
    else
        echo "Prebuilt Linux ${ARCH_DIR} libraries already present."
    fi
}

# ---------------------------------------------------------------------------
# Patch fetch-libraries.sh to skip download if libs already present
# ---------------------------------------------------------------------------
patch_fetch_libs() {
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
}

# ---------------------------------------------------------------------------
# Build standalone for a given Linux platform
# ---------------------------------------------------------------------------
build_standalone() {
    local PLATFORM="$1"
    local ARCH_LABEL="$2"
    local BUILD_DIR="$3"
    local RUNTIME_DIR="$4"

    log "BUILDING STANDALONE: ${ARCH_LABEL} (${PLATFORM})"

    # Configure with GYP
    echo "Running: ./config.sh --platform ${PLATFORM} --generator-output ${BUILD_DIR}"
    ./config.sh --platform "$PLATFORM" --generator-output "$BUILD_DIR"

    echo ""
    echo "GYP configuration complete."

    # Build the standalone target
    log "BUILDING (make standalone)"

    echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) standalone"
    echo ""

    if [ "${PLATFORM}" = "linux-x86" ]; then
        CC="gcc -m32" CXX="g++ -m32" LD="g++ -m32" make -C "$BUILD_DIR" BUILDTYPE="${BUILDTYPE}" -j$(nproc) standalone
    else
        make -C "$BUILD_DIR" BUILDTYPE="${BUILDTYPE}" -j$(nproc) standalone
    fi

    # Find the standalone binary
    local BINARY="${BUILD_DIR}/out/${BUILDTYPE}/standalone-community"

    if [ -f "${BINARY}" ]; then
        echo ""
        echo "Standalone binary built: ${BINARY}"
        echo "Size: $(du -h "${BINARY}" | cut -f1)"
        echo "Arch: $(file "${BINARY}")"

        # Strip debug symbols for release builds
        if [ "${BUILDTYPE}" = "Release" ]; then
            log "STRIPPING DEBUG SYMBOLS (${ARCH_LABEL})"
            echo "Before: $(du -h "${BINARY}" | cut -f1)"
            ./tools/extract-debug-symbols.sh linux .debug "${BINARY}"
            echo "After:  $(du -h "${BINARY}" | cut -f1)"
            echo "Debug:  ${BINARY}.debug ($(du -h "${BINARY}.debug" | cut -f1))"
        fi

        # Copy to Runtime directory
        log "COPYING TO RUNTIME: ${RUNTIME_DIR}/"
        mkdir -p "${RUNTIME_DIR}"

        # Copy the standalone binary
        cp "${BINARY}" "${RUNTIME_DIR}/Standalone"
        chmod +x "${RUNTIME_DIR}/Standalone"
        echo "  Copied: Standalone"

        # Copy externals if not already present
        if [ ! -d "${RUNTIME_DIR}/Externals" ]; then
            local SOURCE_RUNTIME=""
            case "$ARCH_LABEL" in
                x64) SOURCE_RUNTIME="${RUNTIME_LINUX}/x86-64" ;;
                x32) SOURCE_RUNTIME="${RUNTIME_LINUX}/x86-32" ;;
            esac
            if [ -d "${SOURCE_RUNTIME}/Externals" ]; then
                cp -R "${SOURCE_RUNTIME}/Externals" "${RUNTIME_DIR}/Externals"
                echo "  Copied: Externals/"
            fi
        fi

        # Copy support files if not already present
        if [ ! -d "${RUNTIME_DIR}/Support" ]; then
            local SOURCE_RUNTIME=""
            case "$ARCH_LABEL" in
                x64) SOURCE_RUNTIME="${RUNTIME_LINUX}/x86-64" ;;
                x32) SOURCE_RUNTIME="${RUNTIME_LINUX}/x86-32" ;;
            esac
            if [ -d "${SOURCE_RUNTIME}/Support" ]; then
                cp -R "${SOURCE_RUNTIME}/Support" "${RUNTIME_DIR}/Support"
                echo "  Copied: Support/"
            fi
        fi
    else
        echo ""
        echo "ERROR: Standalone binary not found at ${BINARY}"
        return 1
    fi

    return 0
}

# ---------------------------------------------------------------------------
# Main build logic
# ---------------------------------------------------------------------------

# Patch fetch-libraries.sh
patch_fetch_libs

# Build x64 (x86_64)
if [ -z "$ARCH_FILTER" ] || [ "$ARCH_FILTER" = "x64" ]; then
    setup_prebuilt_libs "x86_64" "${SCRIPT_DIR}/prebuilt/lib/linux/x86_64"
    build_standalone "linux-x86_64" "x64" "_build/linux-x86_64/livecode" "$RUNTIME_X86_64"
fi

# Build x32 (x86)
if [ -z "$ARCH_FILTER" ] || [ "$ARCH_FILTER" = "x32" ]; then
    setup_prebuilt_libs "x86" "${SCRIPT_DIR}/prebuilt/lib/linux/x86"
    build_standalone "linux-x86" "x32" "_build/linux-x86/livecode" "$RUNTIME_X86"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

echo "Standalone engines built:"
echo ""
if [ -f "${RUNTIME_X86_64}/Standalone" ]; then
    echo "  x64: ${RUNTIME_X86_64}/Standalone"
    echo "    Size: $(du -h "${RUNTIME_X86_64}/Standalone" | cut -f1)"
fi
if [ -f "${RUNTIME_X86}/Standalone" ]; then
    echo "  x32: ${RUNTIME_X86}/Standalone"
    echo "    Size: $(du -h "${RUNTIME_X86}/Standalone" | cut -f1)"
fi
echo ""
echo "Runtime directory structure:"
ls -la "${RUNTIME_LINUX}/" 2>/dev/null
echo ""

# Clean up generated IDE log (not needed after build)
rm -f "${SCRIPT_DIR}/ide/environment_log.txt" 2>/dev/null || true

echo "=== build-standalones-linux.sh finished ==="
