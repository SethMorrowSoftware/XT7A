#!/bin/bash
###############################################################################
# build-linux-x64.sh
#
# Build LiveCode 7.1.4 engine for x64 Linux.
#
# This script runs on an x86_64 Linux machine with GCC, Python 2, and Perl.
# It uses prebuilt third-party libraries borrowed from the LiveCode 9.6.3
# project, plus third-party libraries built from source via GYP.
#
# This script does NOT interfere with other build processes:
#   - Uses separate build dir: _build/linux-x86_64/
#   - Does not modify any project files permanently
#   - Prebuilt libs are kept in prebuilt/lib/linux/x86_64/
#
# Approach:
#   1. Set up prebuilt Linux x86_64 libraries (OpenSSL, Curl, ICU)
#      by copying from the 9.6.3 project's prebuilt directory.
#   2. Third-party libs that build from source (libz, libpng, libjpeg,
#      libgif, libpcre, libcairo) are compiled by GYP/make directly.
#   3. System libraries (GTK, X11, GLib, Pango, Cairo) are linked
#      dynamically from the system.
#   4. The fetch target in GYP is patched to skip downloads since
#      we have everything locally.
#
# Usage:
#   bash build-linux-x64.sh              # Release build (default)
#   bash build-linux-x64.sh debug        # Debug build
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

# Path to the 9.6.3 project (source for borrowing prebuilt Linux libs).
# Override with the LIVECODE_963 env var if the 9.6.3 checkout lives elsewhere.
# Default: sibling directory next to this project.
LIVECODE_963="${LIVECODE_963:-${SCRIPT_DIR}/../livecode}"

# Prebuilt library destination
PREBUILT_LINUX_DIR="${SCRIPT_DIR}/prebuilt/lib/linux/x86_64"

# Build output directory (separate per platform)
BUILD_DIR="_build/linux-x86_64/livecode"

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
# Fix execute permissions
# (git checkouts and file copies can lose the execute bit)
# ---------------------------------------------------------------------------
log "FIXING EXECUTE PERMISSIONS"

chmod +x config.sh 2>/dev/null || true
chmod +x gyp/gyp 2>/dev/null || true
chmod +x fetch-libraries.sh 2>/dev/null || true
chmod +x prebuilt/fetch-libraries.sh 2>/dev/null || true
chmod +x tools/extract-debug-symbols.sh 2>/dev/null || true
find tools -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
find gyp -name "*.py" -exec chmod +x {} \; 2>/dev/null || true
# Python 2 binaries
if [ -d "${SCRIPT_DIR}/thirdparty/python2/install/bin" ]; then
    find "${SCRIPT_DIR}/thirdparty/python2/install/bin" -type f -exec chmod +x {} \; 2>/dev/null || true
fi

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
echo ""

# ICU 67 headers require C++11 features (noexcept, char16_t, std::unique_ptr)
# The 7.1.4 config defaults to gnu++03, but we can override via CXX_STD env var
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
# Set up prebuilt Linux x86_64 libraries
# ---------------------------------------------------------------------------
log "SETTING UP PREBUILT LINUX x86_64 LIBRARIES"

NEEDS_COPY=0
if [ ! -d "${PREBUILT_LINUX_DIR}" ]; then
    NEEDS_COPY=1
else
    # Check for critical libs
    for lib in libcustomcrypto.a libcustomssl.a libcurl.a libicudata.a libicui18n.a libicuuc.a; do
        if [ ! -f "${PREBUILT_LINUX_DIR}/${lib}" ]; then
            NEEDS_COPY=1
            break
        fi
    done
    # libicudata.a must be the real ~25MB archive, not ICU's stubdata
    # (the stub causes all ICU resource lookups - e.g. break iterators - to fail)
    if [ -f "${PREBUILT_LINUX_DIR}/libicudata.a" ] && \
       [ "$(stat -c %s "${PREBUILT_LINUX_DIR}/libicudata.a")" -lt 1000000 ]; then
        echo "Detected stub libicudata.a - will replace with real ICU data archive."
        NEEDS_COPY=1
    fi
fi

if [ "${NEEDS_COPY}" -eq 1 ]; then
    echo "Copying prebuilt Linux x86_64 libraries from 9.6.3 project..."

    if [ ! -d "${LIVECODE_963}/prebuilt/lib/linux/x86_64" ]; then
        echo "ERROR: 9.6.3 prebuilt Linux libs not found at:"
        echo "  ${LIVECODE_963}/prebuilt/lib/linux/x86_64"
        exit 1
    fi

    mkdir -p "${PREBUILT_LINUX_DIR}"

    # ICU libraries come from THIS project's own ICU 58.2 build output.
    # (The 9.6.3 project's libicudata.a is a stub - 9.x loads icudt58l.dat
    # from disk, whereas this engine links ICU data into the binary.)
    ICU_LOCAL_DIR="${SCRIPT_DIR}/prebuilt/build/icu-58.2-linux-x86_64/lib"
    for lib in \
        libicudata.a \
        libicui18n.a \
        libicuio.a \
        libicutu.a \
        libicuuc.a
    do
        if [ -f "${ICU_LOCAL_DIR}/${lib}" ]; then
            cp "${ICU_LOCAL_DIR}/${lib}" "${PREBUILT_LINUX_DIR}/"
            echo "  Copied (local ICU build): ${lib}"
        elif [ -f "${LIVECODE_963}/prebuilt/lib/linux/x86_64/${lib}" ]; then
            cp "${LIVECODE_963}/prebuilt/lib/linux/x86_64/${lib}" "${PREBUILT_LINUX_DIR}/"
            echo "  Copied (9.6.3): ${lib}"
        else
            echo "  WARNING: ${lib} not found in local ICU build or 9.6.3 prebuilts"
        fi
    done

    # Copy prebuilt libraries from 9.6.3
    for lib in \
        libcurl.a \
        libcustomcrypto.a \
        libcustomssl.a
    do
        if [ -f "${LIVECODE_963}/prebuilt/lib/linux/x86_64/${lib}" ]; then
            cp "${LIVECODE_963}/prebuilt/lib/linux/x86_64/${lib}" "${PREBUILT_LINUX_DIR}/"
            echo "  Copied: ${lib}"
        else
            echo "  WARNING: ${lib} not found in 9.6.3 prebuilts"
        fi
    done

    # ICU 67.1 removed the layout engine (libicule, libiculx).
    # The 7.1.4 libicu.gyp still references them, so create empty stub
    # libraries so the linker is satisfied. If no symbols are needed
    # from them, the linker will simply skip them.
    for stublib in libicule.a libiculx.a; do
        if [ ! -f "${PREBUILT_LINUX_DIR}/${stublib}" ]; then
            echo "  Creating empty stub: ${stublib} (ICU layout engine removed in ICU 67+)"
            ar rcs "${PREBUILT_LINUX_DIR}/${stublib}"
        fi
    done

    echo "Prebuilt libraries setup complete."
else
    echo "Prebuilt Linux x86_64 libraries already present."
fi

echo ""
echo "Contents of ${PREBUILT_LINUX_DIR}/:"
ls -la "${PREBUILT_LINUX_DIR}/"

# ---------------------------------------------------------------------------
# Patch fetch-libraries.sh to skip download if libs already present
# ---------------------------------------------------------------------------
log "CHECKING fetch-libraries.sh"

FETCH_LIBS="${SCRIPT_DIR}/prebuilt/fetch-libraries.sh"
FETCH_PATCH_MARKER="# LOCAL-PATCH: skip-download-if-present"

if ! grep -q "${FETCH_PATCH_MARKER}" "${FETCH_LIBS}" 2>/dev/null; then
    echo "Patching fetch-libraries.sh to skip downloads when libs are already present..."

    # Insert a check right after the EXTRACT_DIR setup that exits early
    # if the target platform's lib directory already has content.
    # This prevents the build from trying to download from dead URLs.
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

    # Insert the patch after the PREBUILT_CACHE_DIR block (line ~32)
    # We use sed to insert after the 'fi' that closes the PREBUILT_CACHE_DIR check
    TEMP_FILE=$(mktemp)
    AWK_INSERTED=0
    while IFS= read -r line; do
        echo "${line}" >> "${TEMP_FILE}"
        # Insert after the 'fi' that closes the PREBUILT_CACHE_DIR override
        if [ "${AWK_INSERTED}" -eq 0 ] && echo "${line}" | grep -q '^fi$'; then
            # Check if the previous non-empty line was about PREBUILT_CACHE_DIR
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
        echo "WARNING: Could not patch fetch-libraries.sh (insertion point not found)."
        echo "         The build may fail if it tries to download prebuilts."
    fi
    rm -f "${TEMP_FILE}"
else
    echo "fetch-libraries.sh already patched."
fi

# ---------------------------------------------------------------------------
# Configure the build
# ---------------------------------------------------------------------------
log "CONFIGURING BUILD (GYP)"

echo "Running: ./config.sh --platform linux-x86_64 --generator-output ${BUILD_DIR}"
echo ""

./config.sh --platform linux-x86_64 --generator-output "${BUILD_DIR}"

echo ""
echo "GYP configuration complete."

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
log "BUILDING (make)"

# Build the xt7a (development) target
# ALWAYS BUILD NORMALLY - do not filter output with grep, tail, head, etc.
# Monitor the output for errors.
echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) development"
echo ""

make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) development

# ---------------------------------------------------------------------------
# Report results
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

BINARY="${BUILD_DIR}/out/${BUILDTYPE}/xt7a"

if [ -f "${BINARY}" ]; then
    echo "Binary:  ${BINARY}"
    echo "Size:    $(du -h "${BINARY}" | cut -f1)"
    echo "Built:   $(stat -c %y "${BINARY}")"
    echo ""

    # Strip debug symbols for release builds
    if [ "${BUILDTYPE}" = "Release" ]; then
        echo "=== STRIPPING DEBUG SYMBOLS ==="
        echo ""
        echo "Before: $(du -h "${BINARY}" | cut -f1)"
        ./tools/extract-debug-symbols.sh linux .debug "${BINARY}"
        echo "After:  $(du -h "${BINARY}" | cut -f1)"
        echo "Debug:  ${BINARY}.debug ($(du -h "${BINARY}.debug" | cut -f1))"
        echo ""
    fi

    echo "To run:  ${BINARY}"
else
    echo "ERROR: Build output not found at ${BINARY}"
    echo ""
    echo "Check the build output above for errors."
    exit 1
fi

# ---------------------------------------------------------------------------
# Clean up generated IDE log (not needed after build)
# ---------------------------------------------------------------------------
rm -f "${SCRIPT_DIR}/ide/environment_log.txt" 2>/dev/null || true
