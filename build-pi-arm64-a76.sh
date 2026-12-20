#!/bin/bash
###############################################################################
# build-pi-arm64-a76.sh
#
# Cross-compile LiveCode 7.1.4 engine for Raspberry Pi with ARM Cortex A76
# 64-bit CPU (Raspberry Pi 5).
#
# This script runs on an x86_64 Linux machine with the aarch64-linux-gnu
# cross-compiler, Python 2, and Perl. It cross-compiles the prebuilt
# third-party libraries (OpenSSL, curl, ICU) for ARM64, then uses GYP/make
# to build the LiveCode engine.
#
# This script does NOT interfere with other build processes:
#   - Uses separate build dir: _build/linux-arm64/
#   - Prebuilt libs go to prebuilt/lib/linux/arm64/ (new directory)
#   - Does not modify any project files permanently
#   - Does not overwrite x86_64 prebuilt libraries
#   - Host ICU build (for cross-compile reference) is done in-place in
#     prebuilt/build/ without copying to prebuilt/lib/linux/x86_64/
#
# Usage:
#   bash build-pi-arm64-a76.sh              # Release build (default)
#   bash build-pi-arm64-a76.sh debug        # Debug build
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

# Cross-compilation toolchain prefix
CROSS_PREFIX="aarch64-linux-gnu"

# Prebuilt library destination (segregated from x86_64)
PREBUILT_ARM64_DIR="${SCRIPT_DIR}/prebuilt/lib/linux/arm64"

# Build output directory (segregated)
BUILD_DIR="_build/linux-arm64/livecode"

# Prebuilt source directories
PREBUILT_BUILD="${SCRIPT_DIR}/prebuilt/build"
ICU_SRC="${PREBUILT_BUILD}/icu-67.1"
ICU_58_SRC="${PREBUILT_BUILD}/icu-58.2/icu"
OPENSSL_SRC="${PREBUILT_BUILD}/openssl-1.1.1w"
CURL_SRC="${PREBUILT_BUILD}/curl-7.88.1"

# Host ICU build (needed for arm64 ICU cross-compilation)
# Use ICU 58.2 to match the existing prebuilt headers (prebuilt/include/unicode/)
HOST_ICU_BUILD="${PREBUILT_BUILD}/icu-58.2-linux-x86_64"

# ICU 67 headers require C++11 (but we use ICU 58.2 which doesn't)
export CXX_STD=gnu++11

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
chmod +x prebuilt/build-libraries.sh 2>/dev/null || true
chmod +x tools/extract-debug-symbols.sh 2>/dev/null || true
find prebuilt/scripts -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
# Prebuilt library build scripts
chmod +x prebuilt/build-libraries.sh 2>/dev/null || true
find prebuilt/build -maxdepth 1 -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
# ICU source scripts (needed for cross-compilation)
if [ -d "${SCRIPT_DIR}/prebuilt/build/icu-67.1/source" ]; then
    chmod +x prebuilt/build/icu-67.1/source/runConfigureICU 2>/dev/null || true
    chmod +x prebuilt/build/icu-67.1/source/configure 2>/dev/null || true
    find prebuilt/build/icu-67.1/source -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
    find prebuilt/build/icu-67.1/source -name "*.pl" -exec chmod +x {} \; 2>/dev/null || true
fi
# ICU 58.2 source scripts (needed for arm64 cross-compilation)
if [ -d "${SCRIPT_DIR}/prebuilt/build/icu-58.2/icu/source" ]; then
    # Fix CRLF line endings (ICU 58.2 source has Windows line endings)
    find prebuilt/build/icu-58.2 -type f -exec grep -Il '\r' {} \; 2>/dev/null | xargs sed -i 's/\r$//' 2>/dev/null || true
    chmod +x prebuilt/build/icu-58.2/icu/source/runConfigureICU 2>/dev/null || true
    chmod +x prebuilt/build/icu-58.2/icu/source/configure 2>/dev/null || true
    find prebuilt/build/icu-58.2/icu/source -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
    find prebuilt/build/icu-58.2/icu/source -name "*.pl" -exec chmod +x {} \; 2>/dev/null || true
    # Patch xlocale.h -> locale.h (modern glibc merged xlocale.h)
    sed -i 's/#   include <xlocale.h>/#   include <locale.h>/' prebuilt/build/icu-58.2/icu/source/i18n/digitlst.cpp 2>/dev/null || true
fi
# OpenSSL Configure
if [ -f "${SCRIPT_DIR}/prebuilt/build/openssl-1.1.1w/Configure" ]; then
    chmod +x prebuilt/build/openssl-1.1.1w/Configure 2>/dev/null || true
fi
# Curl configure (needed for cross-compilation builds)
if [ -f "${SCRIPT_DIR}/prebuilt/build/curl-7.88.1/configure" ]; then
    chmod +x prebuilt/build/curl-7.88.1/configure 2>/dev/null || true
fi
# Fix permissions on any copied source directories (build-* pattern)
find prebuilt/build -maxdepth 2 -name "configure" -exec chmod +x {} \; 2>/dev/null || true
find prebuilt/build -maxdepth 2 -name "runConfigureICU" -exec chmod +x {} \; 2>/dev/null || true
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
check_tool "${CROSS_PREFIX}-gcc"
check_tool "${CROSS_PREFIX}-g++"
check_tool "${CROSS_PREFIX}-ar"

echo "Host GCC:     $(gcc -dumpversion)"
echo "Host G++:     $(g++ -dumpversion)"
echo "Cross GCC:    $(${CROSS_PREFIX}-gcc -dumpversion)"
echo "Cross G++:    $(${CROSS_PREFIX}-g++ -dumpversion)"
echo "Make:         $(make --version 2>&1 | head -1)"
echo "Perl:         $(perl -e 'print $];' 2>/dev/null)"
echo "Host arch:    $(uname -m)"
echo "Target arch:  aarch64 (ARM Cortex A76)"
echo "Build:        ${BUILDTYPE}"
echo ""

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
# Download ARM64 runtime libraries (X11, zlib) from Ubuntu ports repo
# We can't install :arm64 packages on x86_64, so we download .deb files
# and extract them to thirdparty/ARM-libraries-Linux64 (no sudo needed).
# This must happen BEFORE building prebuilt libs because curl's configure
# needs arm64 libz.so to link test programs against OpenSSL.
# ---------------------------------------------------------------------------
log "DOWNLOADING ARM64 RUNTIME LIBRARIES"

ARM64_LIBS_DIR="${SCRIPT_DIR}/thirdparty/ARM-libraries-Linux64"
ARM64_LIB_DIR="${ARM64_LIBS_DIR}/usr/lib/aarch64-linux-gnu"

# Check if arm64 libraries are already extracted
ARM64_DEBS_OK=0
if [ -f "${ARM64_LIB_DIR}/libX11.so" ] && [ -f "${ARM64_LIB_DIR}/libXext.so" ] && \
   [ -f "${ARM64_LIB_DIR}/libz.so" ]; then
    echo "ARM64 runtime libraries already present in thirdparty/ARM-libraries-Linux64."
    ARM64_DEBS_OK=1
else
    echo "Downloading ARM64 .deb packages and extracting to thirdparty/ARM-libraries-Linux64..."

    mkdir -p "${ARM64_LIBS_DIR}"
    TEMP_DEB_DIR=$(mktemp -d)

    # Ubuntu 24.04 (Noble) arm64 package URLs from ports.ubuntu.com
    # We need: libx11-6, libxext6, libxcb1, libxau6, libxdmcp6, zlib1g
    DEB_URLS=(
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libx11/libx11-6_1.8.7-1build1_arm64.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxext/libxext6_1.3.4-1build2_arm64.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxcb/libxcb1_1.15-1ubuntu2_arm64.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxau/libxau6_1.0.9-1build6_arm64.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxdmcp/libxdmcp6_1.1.3-0ubuntu6_arm64.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/z/zlib/zlib1g_1.3.dfsg-3.1ubuntu2.1_arm64.deb"
    )

    DOWNLOAD_OK=1
    for url in "${DEB_URLS[@]}"; do
        deb_file="${TEMP_DEB_DIR}/$(basename "${url}")"
        echo "  Downloading $(basename "${url}")..."
        if ! curl -sL "${url}" -o "${deb_file}"; then
            echo "    ERROR: Failed to download ${url}"
            DOWNLOAD_OK=0
            break
        fi
        echo "  Extracting..."
        dpkg-deb -x "${deb_file}" "${ARM64_LIBS_DIR}"
        if [ $? -ne 0 ]; then
            echo "    ERROR: Failed to extract $(basename "${deb_file}")"
            DOWNLOAD_OK=0
            break
        fi
    done

    rm -rf "${TEMP_DEB_DIR}"

    if [ "${DOWNLOAD_OK}" -eq 1 ]; then
        # Create .so symlinks (runtime packages ship .so.N, not the dev .so symlink)
        if [ -f "${ARM64_LIB_DIR}/libX11.so.6" ] && [ ! -e "${ARM64_LIB_DIR}/libX11.so" ]; then
            ln -s libX11.so.6 "${ARM64_LIB_DIR}/libX11.so"
        fi
        if [ -f "${ARM64_LIB_DIR}/libXext.so.6" ] && [ ! -e "${ARM64_LIB_DIR}/libXext.so" ]; then
            ln -s libXext.so.6 "${ARM64_LIB_DIR}/libXext.so"
        fi
        if [ -f "${ARM64_LIB_DIR}/libxcb.so.1" ] && [ ! -e "${ARM64_LIB_DIR}/libxcb.so" ]; then
            ln -s libxcb.so.1 "${ARM64_LIB_DIR}/libxcb.so"
        fi
        if [ -f "${ARM64_LIB_DIR}/libXau.so.6" ] && [ ! -e "${ARM64_LIB_DIR}/libXau.so" ]; then
            ln -s libXau.so.6 "${ARM64_LIB_DIR}/libXau.so"
        fi
        if [ -f "${ARM64_LIB_DIR}/libXdmcp.so.6" ] && [ ! -e "${ARM64_LIB_DIR}/libXdmcp.so" ]; then
            ln -s libXdmcp.so.6 "${ARM64_LIB_DIR}/libXdmcp.so"
        fi
        if [ -f "${ARM64_LIB_DIR}/libz.so.1" ] && [ ! -e "${ARM64_LIB_DIR}/libz.so" ]; then
            ln -s libz.so.1 "${ARM64_LIB_DIR}/libz.so"
        fi

        echo "ARM64 runtime libraries extracted successfully."
        ARM64_DEBS_OK=1
    else
        echo "  WARNING: Could not download/extract arm64 packages."
    fi
fi

if [ "${ARM64_DEBS_OK}" -eq 1 ]; then
    echo "ARM64 libraries: OK"
    ls -la "${ARM64_LIB_DIR}/" 2>/dev/null
fi

# ---------------------------------------------------------------------------
# Build prebuilt ARM64 libraries (OpenSSL, curl, ICU)
# ---------------------------------------------------------------------------
log "SETTING UP PREBUILT ARM64 LIBRARIES"

# Check if libraries are already built
NEEDS_BUILD=0
for lib in libcustomcrypto.a libcustomssl.a libcurl.a libicudata.a libicui18n.a libicuuc.a; do
    if [ ! -f "${PREBUILT_ARM64_DIR}/${lib}" ]; then
        NEEDS_BUILD=1
        break
    fi
done

if [ "${NEEDS_BUILD}" -eq 1 ]; then
    # Step 1: Build host ICU (needed for arm64 ICU cross-compilation)
    # This builds ICU for x86_64 in the build tree ONLY, without copying
    # to prebuilt/lib/linux/x86_64/ (so existing x86_64 libs are untouched).
    if [ ! -f "${HOST_ICU_BUILD}/config.log" ]; then
        echo "Building host ICU 58.2 (x86_64) for cross-compilation reference..."
        if [ ! -d "${ICU_58_SRC}/source" ]; then
            echo "ERROR: ICU 58.2 source not found at ${ICU_58_SRC}/source"
            exit 1
        fi
        mkdir -p "${HOST_ICU_BUILD}"
        cd "${HOST_ICU_BUILD}"
        "${ICU_58_SRC}/source/runConfigureICU" Linux \
            --disable-shared --enable-static \
            --prefix=/ --with-data-packaging=static \
            --disable-samples --disable-tests --disable-extras \
            > "${HOST_ICU_BUILD}/host-build.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: Host ICU configure failed. See ${HOST_ICU_BUILD}/host-build.log"
            tail -20 "${HOST_ICU_BUILD}/host-build.log"
            exit 1
        fi
        # ICU 58.2 configure doesn't create lib/ and bin/ dirs (fixed in later versions)
        mkdir -p lib bin
        make -j$(nproc) >> "${HOST_ICU_BUILD}/host-build.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: Host ICU build failed. See ${HOST_ICU_BUILD}/host-build.log"
            tail -20 "${HOST_ICU_BUILD}/host-build.log"
            exit 1
        fi
        cd "${SCRIPT_DIR}"
        echo "  Host ICU build complete."
    else
        echo "  Host ICU build already exists."
    fi

    # Step 2: Build OpenSSL, curl, and ICU for arm64 individually.
    # We build them one at a time because:
    #   a) curl's configure test-links against OpenSSL, and the arm64 .so
    #      files confuse the x86_64 linker. By building OpenSSL first and
    #      removing the .so files, curl's configure is forced to use static .a
    #   b) curl's configure also needs arm64 libz.so (for -lz). We copy it
    #      from ARM-libraries-Linux64 into the OpenSSL install dir so the
    #      -L path that build-curl.sh sets up will find it.
    echo "Building ARM64 prebuilt libraries (OpenSSL, curl, ICU)..."
    cd "${SCRIPT_DIR}/prebuilt"

    # Set CC_BASE/CXX_BASE so platform.inc doesn't default to clang.
    export CC_BASE="${CROSS_PREFIX}-gcc"
    export CXX_BASE="${CROSS_PREFIX}-g++"

    # Also set CC/CXX which build-libraries.sh captures as CUSTOM_CC/CUSTOM_CXX.
    export CC="${CROSS_PREFIX}-gcc"
    export CXX="${CROSS_PREFIX}-g++"

    # Create output directory
    mkdir -p "${PREBUILT_ARM64_DIR}"

    OPENSSL_INSTALL_DIR="${SCRIPT_DIR}/prebuilt/build/install/linux/arm64"

    # Build OpenSSL
    echo "  Building OpenSSL for arm64..."
    if ! ./build-libraries.sh linux arm64 openssl; then
        echo "ERROR: Failed to build OpenSSL for arm64"
        exit 1
    fi

    # Remove shared OpenSSL libraries so curl's configure uses static .a libs
    echo "  Removing OpenSSL .so files to force static linking in curl..."
    rm -f "${OPENSSL_INSTALL_DIR}/lib/libcrypto.so" \
          "${OPENSSL_INSTALL_DIR}/lib/libcrypto.so.1.1" \
          "${OPENSSL_INSTALL_DIR}/lib/libssl.so" \
          "${OPENSSL_INSTALL_DIR}/lib/libssl.so.1.1"

    # Copy arm64 libz.so into the OpenSSL install lib directory so curl's
    # configure can find it via -L${INSTALL_DIR}/linux/arm64/lib
    if [ -f "${ARM64_LIB_DIR}/libz.so" ]; then
        echo "  Copying arm64 libz.so to OpenSSL install dir for curl..."
        cp -a "${ARM64_LIB_DIR}/libz.so"* "${OPENSSL_INSTALL_DIR}/lib/" 2>/dev/null || true
        cp -a "${ARM64_LIB_DIR}/libz.so.1" "${OPENSSL_INSTALL_DIR}/lib/" 2>/dev/null || true
    fi

    # Build curl
    # Disable zstd detection: configure finds x86_64 zstd.h but there's no
    # arm64 libzstd to link against. ac_cv_header_zstd_h=no tricks configure.
    echo "  Building curl for arm64..."
    export ac_cv_header_zstd_h=no
    if ! ./build-libraries.sh linux arm64 curl; then
        echo "ERROR: Failed to build curl for arm64"
        exit 1
    fi

    # Build ICU 58.2 for arm64 (matching existing prebuilt headers)
    # build-libraries.sh uses ICU 67.1, but the prebuilt headers are ICU 58.2.
    # We build ICU 58.2 manually to match.
    echo "  Building ICU 58.2 for arm64..."
    cd "${SCRIPT_DIR}"

    ICU58_INSTALL_DIR="${SCRIPT_DIR}/prebuilt/build/install/linux/arm64"
    ICU58_ARCH_BUILD="${PREBUILT_BUILD}/icu-58.2-linux-arm64"

    # Cross-compile ICU 58.2 for arm64
    if [ ! -f "${ICU58_INSTALL_DIR}/lib/libicuuc.a" ]; then
        echo "    Cross-compiling ICU 58.2 for arm64..."
        rm -rf "${ICU58_ARCH_BUILD}"
        mkdir -p "${ICU58_ARCH_BUILD}"
        cd "${ICU58_ARCH_BUILD}"

        export CC="${CROSS_PREFIX}-gcc"
        export CXX="${CROSS_PREFIX}-g++"
        export AR="${CROSS_PREFIX}-ar"
        export RANLIB="${CROSS_PREFIX}-ranlib"
        export STRIP="${CROSS_PREFIX}-strip"
        export CFLAGS="-DU_USING_ICU_NAMESPACE=0 -DUNISTR_FROM_CHAR_EXPLICIT=explicit -DUNISTR_FROM_STRING_EXPLICIT=explicit"
        export CXXFLAGS="-DU_USING_ICU_NAMESPACE=0 -DUNISTR_FROM_CHAR_EXPLICIT=explicit -DUNISTR_FROM_STRING_EXPLICIT=explicit"

        "${ICU_58_SRC}/source/configure" \
            --host=aarch64-linux-gnu \
            --with-cross-build="${HOST_ICU_BUILD}" \
            --disable-shared --enable-static \
            --prefix=/ --with-data-packaging=static \
            --disable-samples --disable-tests --disable-extras \
            > "${ICU58_ARCH_BUILD}/icu58-arm64.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: ICU 58.2 arm64 configure failed."
            tail -30 "${ICU58_ARCH_BUILD}/icu58-arm64.log"
            exit 1
        fi

        # Remove C++11 flag (ICU 58.2 doesn't need it)
        sed -i -e "s/\(^CXXFLAGS.*\)--std=c++0x/\1/" icudefs.mk 2>/dev/null || true

        # ICU 58.2 configure doesn't create lib/ and bin/ dirs
        mkdir -p lib bin

        make -j$(nproc) >> "${ICU58_ARCH_BUILD}/icu58-arm64.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: ICU 58.2 arm64 build failed."
            tail -30 "${ICU58_ARCH_BUILD}/icu58-arm64.log"
            exit 1
        fi

        make DESTDIR="${ICU58_INSTALL_DIR}" install >> "${ICU58_ARCH_BUILD}/icu58-arm64.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: ICU 58.2 arm64 install failed."
            tail -30 "${ICU58_ARCH_BUILD}/icu58-arm64.log"
            exit 1
        fi

        cd "${SCRIPT_DIR}"

        # Copy ICU 58.2 libraries to prebuilt output dir
        mkdir -p "${PREBUILT_ARM64_DIR}"
        for L in data i18n io le lx tu uc; do
            if [ -f "${ICU58_INSTALL_DIR}/lib/libicu${L}.a" ]; then
                cp "${ICU58_INSTALL_DIR}/lib/libicu${L}.a" "${PREBUILT_ARM64_DIR}/libicu${L}.a"
            fi
        done
        echo "    ICU 58.2 arm64 build complete."
    else
        echo "    ICU 58.2 arm64 already built."
    fi

    # Restore cross-compiler env vars (in case they were overridden by ICU build)
    export CC="${CROSS_PREFIX}-gcc"
    export CXX="${CROSS_PREFIX}-g++"
    export AR="${CROSS_PREFIX}-ar"
    export RANLIB="${CROSS_PREFIX}-ranlib"

    # Step 3: Create ICU stub libraries (libicule.a, libiculx.a)
    # ICU 58.2 has the layout engine, so these should exist. But just in case:
    mkdir -p "${PREBUILT_ARM64_DIR}"
    for stublib in libicule.a libiculx.a; do
        if [ ! -f "${PREBUILT_ARM64_DIR}/${stublib}" ]; then
            echo "  Creating empty stub: ${stublib}"
            "${CROSS_PREFIX}-ar" rcs "${PREBUILT_ARM64_DIR}/${stublib}"
        fi
    done

    echo "ARM64 prebuilt libraries build complete."
else
    echo "ARM64 prebuilt libraries already present."
fi

echo ""
echo "Contents of ${PREBUILT_ARM64_DIR}/:"
ls -la "${PREBUILT_ARM64_DIR}/"

# ---------------------------------------------------------------------------
# Patch fetch-libraries.sh to skip download if libs already present
# (same patch as build-linux-x64.sh, but check if already done)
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
        echo "WARNING: Could not patch fetch-libraries.sh (insertion point not found)."
    fi
    rm -f "${TEMP_FILE}"
else
    echo "fetch-libraries.sh already patched."
fi

# ---------------------------------------------------------------------------
# Configure the build (GYP)
# ---------------------------------------------------------------------------
log "CONFIGURING BUILD (GYP) - linux-arm64 / arm64"

# Set cross-compilation environment variables for GYP
# GYP captures CC and CXX at configuration time (writes them into Makefiles)
export CC="${CROSS_PREFIX}-gcc"
export CXX="${CROSS_PREFIX}-g++"
export AR="${CROSS_PREFIX}-ar"
export RANLIB="${CROSS_PREFIX}-ranlib"
export LINK="${CROSS_PREFIX}-g++"
export OBJCOPY="${CROSS_PREFIX}-objcopy"
export OBJDUMP="${CROSS_PREFIX}-objdump"
export STRIP="${CROSS_PREFIX}-strip"

# Host compiler (for GYP host tools if needed)
export CC_host="gcc"
export CXX_host="g++"

# ARM CPU optimization flags (Cortex-A76 = Raspberry Pi 5)
# These are read by make at build time (not captured by GYP)
# Also add the ARM64 X11 library path so the linker can find libX11/libXext
export CFLAGS="-mcpu=cortex-a76 -mtune=cortex-a76"
export CXXFLAGS="-mcpu=cortex-a76 -mtune=cortex-a76"
export LDFLAGS="-L${SCRIPT_DIR}/thirdparty/ARM-libraries-Linux64/usr/lib/aarch64-linux-gnu"

echo "Running: ./config.sh --platform linux-arm64 --generator-output ${BUILD_DIR} -Dcross_compile=1"
echo ""
echo "  CC       = ${CC}"
echo "  CXX      = ${CXX}"
echo "  AR       = ${AR}"
echo "  LINK     = ${LINK}"
echo "  CC_host  = ${CC_host}"
echo "  CXX_host = ${CXX_host}"
echo "  CFLAGS   = ${CFLAGS}"
echo "  CXXFLAGS = ${CXXFLAGS}"
echo ""

./config.sh --platform linux-arm64 --generator-output "${BUILD_DIR}" -Dcross_compile=1

echo ""
echo "GYP configuration complete."

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
log "BUILDING (make) - ARM64 cross-compilation"

echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) development"
echo ""

make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) development

# Build externals (.so shared libraries)
log "BUILDING EXTERNALS (make) - ARM64 cross-compilation"

EXTERNALS="dbmysql dbodbc dbpostgresql dbsqlite external-revdb external-revxml external-revzip external-revandroid"
echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) ${EXTERNALS}"
echo ""

make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) ${EXTERNALS}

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

    # Verify the binary is ARM64
    echo "Architecture: $(file "${BINARY}")"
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

    echo "To deploy: Copy ${BINARY} to your Raspberry Pi 5"
    echo "To run:    ./xt7a (on the Pi, with X11 running)"
    echo ""

    # Report externals
    EXT_DIR="${BUILD_DIR}/out/${BUILDTYPE}"
    echo "Externals:"
    for so in dbmysql.so dbodbc.so dbpostgresql.so dbsqlite.so revandroid.so revdb.so revxml.so revzip.so; do
        if [ -f "${EXT_DIR}/${so}" ]; then
            echo "  ${so}: $(du -h "${EXT_DIR}/${so}" | cut -f1) - $(file "${EXT_DIR}/${so}" | cut -d, -f1-3)"
        else
            echo "  ${so}: NOT BUILT"
        fi
    done
    echo ""
    echo "To deploy externals: Copy ${EXT_DIR}/*.so to Externals/ on your Pi"
else
    echo "ERROR: Build output not found at ${BINARY}"
    echo ""
    echo "Check the build output above for errors."
    exit 1
fi
