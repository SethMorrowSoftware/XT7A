#!/bin/bash
###############################################################################
# build-pi-armv7-hf.sh
#
# Cross-compile LiveCode 7.1.4 standalone engine for Linux ARMv7 hard-float
# (Raspberry Pi 2/3, BeagleBone, and other 32-bit ARM SBCs with VFP).
#
# This script runs on an x86_64 Linux machine with the arm-linux-gnueabihf
# cross-compiler, Python 2, and Perl. It cross-compiles the prebuilt
# third-party libraries (OpenSSL, curl, ICU) for ARMv7, then uses GYP/make
# to build the LiveCode standalone engine.
#
# Usage:
#   bash build-pi-armv7-hf.sh              # Release build (default)
#   bash build-pi-armv7-hf.sh debug        # Debug build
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
CROSS_PREFIX="arm-linux-gnueabihf"

# Prebuilt library destination (segregated from other archs)
PREBUILT_ARM_DIR="${SCRIPT_DIR}/prebuilt/lib/linux/arm"

# Build output directory (segregated)
BUILD_DIR="_build/linux-arm/livecode"

# Prebuilt source directories
PREBUILT_BUILD="${SCRIPT_DIR}/prebuilt/build"
ICU_SRC="${PREBUILT_BUILD}/icu-67.1"
ICU_58_SRC="${PREBUILT_BUILD}/icu-58.2/icu"
OPENSSL_SRC="${PREBUILT_BUILD}/openssl-1.1.1w"
CURL_SRC="${PREBUILT_BUILD}/curl-7.88.1"

# Host ICU build (needed for arm ICU cross-compilation)
# Use ICU 58.2 to match the existing prebuilt headers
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
# ---------------------------------------------------------------------------
log "FIXING EXECUTE PERMISSIONS"

chmod +x config.sh 2>/dev/null || true
chmod +x gyp/gyp 2>/dev/null || true
chmod +x fetch-libraries.sh 2>/dev/null || true
chmod +x prebuilt/fetch-libraries.sh 2>/dev/null || true
chmod +x prebuilt/build-libraries.sh 2>/dev/null || true
chmod +x tools/extract-debug-symbols.sh 2>/dev/null || true
find prebuilt/scripts -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
find prebuilt/build -maxdepth 1 -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
if [ -d "${SCRIPT_DIR}/prebuilt/build/icu-58.2/icu/source" ]; then
    find prebuilt/build/icu-58.2 -type f -exec grep -Il '\r' {} \; 2>/dev/null | xargs sed -i 's/\r$//' 2>/dev/null || true
    chmod +x prebuilt/build/icu-58.2/icu/source/runConfigureICU 2>/dev/null || true
    chmod +x prebuilt/build/icu-58.2/icu/source/configure 2>/dev/null || true
    find prebuilt/build/icu-58.2/icu/source -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
    find prebuilt/build/icu-58.2/icu/source -name "*.pl" -exec chmod +x {} \; 2>/dev/null || true
    sed -i 's/#   include <xlocale.h>/#   include <locale.h>/' prebuilt/build/icu-58.2/icu/source/i18n/digitlst.cpp 2>/dev/null || true
fi
if [ -f "${SCRIPT_DIR}/prebuilt/build/openssl-1.1.1w/Configure" ]; then
    chmod +x prebuilt/build/openssl-1.1.1w/Configure 2>/dev/null || true
fi
if [ -f "${SCRIPT_DIR}/prebuilt/build/curl-7.88.1/configure" ]; then
    chmod +x prebuilt/build/curl-7.88.1/configure 2>/dev/null || true
fi
find prebuilt/build -maxdepth 2 -name "configure" -exec chmod +x {} \; 2>/dev/null || true
find prebuilt/build -maxdepth 2 -name "runConfigureICU" -exec chmod +x {} \; 2>/dev/null || true
find tools -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
find gyp -name "*.py" -exec chmod +x {} \; 2>/dev/null || true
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
echo "Cross GCC:    $(${CROSS_PREFIX}-gcc -dumpversion)"
echo "Target arch:  armv7-hf (ARM hard-float)"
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
# Download ARM hard-float runtime libraries (X11, zlib) from Ubuntu ports repo
# ---------------------------------------------------------------------------
log "DOWNLOADING ARMV7 RUNTIME LIBRARIES"

ARM_LIBS_DIR="${SCRIPT_DIR}/thirdparty/ARM-libraries-Linux32"
ARM_LIB_DIR="${ARM_LIBS_DIR}/usr/lib/arm-linux-gnueabihf"

# Check if arm libraries are already extracted
ARM_DEBS_OK=0
if [ -f "${ARM_LIB_DIR}/libX11.so" ] && [ -f "${ARM_LIB_DIR}/libXext.so" ] && \
   [ -f "${ARM_LIB_DIR}/libz.so" ]; then
    echo "ARMv7 runtime libraries already present in thirdparty/ARM-libraries-Linux32."
    ARM_DEBS_OK=1
else
    echo "Downloading ARM hard-float .deb packages and extracting to thirdparty/ARM-libraries-Linux32..."

    mkdir -p "${ARM_LIBS_DIR}"
    TEMP_DEB_DIR=$(mktemp -d)

    # Ubuntu 24.04 (Noble) armhf package URLs from ports.ubuntu.com
    DEB_URLS=(
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libx11/libx11-6_1.8.7-1build1_armhf.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxext/libxext6_1.3.4-1build2_armhf.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxcb/libxcb1_1.15-1ubuntu2_armhf.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxau/libxau6_1.0.9-1build6_armhf.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/libx/libxdmcp/libxdmcp6_1.1.3-0ubuntu6_armhf.deb"
        "http://ports.ubuntu.com/ubuntu-ports/pool/main/z/zlib/zlib1g_1.3.dfsg-3.1ubuntu2.2_armhf.deb"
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
        dpkg-deb -x "${deb_file}" "${ARM_LIBS_DIR}"
        if [ $? -ne 0 ]; then
            echo "    ERROR: Failed to extract $(basename "${deb_file}")"
            DOWNLOAD_OK=0
            break
        fi
    done

    rm -rf "${TEMP_DEB_DIR}"

    if [ "${DOWNLOAD_OK}" -eq 1 ]; then
        # Create .so symlinks (runtime packages ship .so.N, not the dev .so symlink)
        if [ -f "${ARM_LIB_DIR}/libX11.so.6" ] && [ ! -e "${ARM_LIB_DIR}/libX11.so" ]; then
            ln -s libX11.so.6 "${ARM_LIB_DIR}/libX11.so"
        fi
        if [ -f "${ARM_LIB_DIR}/libXext.so.6" ] && [ ! -e "${ARM_LIB_DIR}/libXext.so" ]; then
            ln -s libXext.so.6 "${ARM_LIB_DIR}/libXext.so"
        fi
        if [ -f "${ARM_LIB_DIR}/libxcb.so.1" ] && [ ! -e "${ARM_LIB_DIR}/libxcb.so" ]; then
            ln -s libxcb.so.1 "${ARM_LIB_DIR}/libxcb.so"
        fi
        if [ -f "${ARM_LIB_DIR}/libXau.so.6" ] && [ ! -e "${ARM_LIB_DIR}/libXau.so" ]; then
            ln -s libXau.so.6 "${ARM_LIB_DIR}/libXau.so"
        fi
        if [ -f "${ARM_LIB_DIR}/libXdmcp.so.6" ] && [ ! -e "${ARM_LIB_DIR}/libXdmcp.so" ]; then
            ln -s libXdmcp.so.6 "${ARM_LIB_DIR}/libXdmcp.so"
        fi
        if [ -f "${ARM_LIB_DIR}/libz.so.1" ] && [ ! -e "${ARM_LIB_DIR}/libz.so" ]; then
            ln -s libz.so.1 "${ARM_LIB_DIR}/libz.so"
        fi

        echo "ARMv7 runtime libraries extracted successfully."
        ARM_DEBS_OK=1
    else
        echo "  WARNING: Could not download/extract armhf packages."
    fi
fi

if [ "${ARM_DEBS_OK}" -eq 1 ]; then
    echo "ARMv7 libraries: OK"
    ls -la "${ARM_LIB_DIR}/" 2>/dev/null
fi

# ---------------------------------------------------------------------------
# Build prebuilt ARMv7 libraries (OpenSSL, curl, ICU)
# ---------------------------------------------------------------------------
log "SETTING UP PREBUILT ARMV7 LIBRARIES"

# Check if libraries are already built
NEEDS_BUILD=0
for lib in libcustomcrypto.a libcustomssl.a libcurl.a libicudata.a libicui18n.a libicuuc.a; do
    if [ ! -f "${PREBUILT_ARM_DIR}/${lib}" ]; then
        NEEDS_BUILD=1
        break
    fi
done

if [ "${NEEDS_BUILD}" -eq 1 ]; then
    # Step 0: Download ICU 58.2 source (needed for cross-compilation)
    # The prebuilt headers are ICU 58.2, but build-libraries.sh uses ICU 67.1.
    # We need to build ICU 58.2 manually for arm.
    if [ ! -d "${ICU_58_SRC}/source" ]; then
        echo "Downloading ICU 58.2 source..."
        mkdir -p "${PREBUILT_BUILD}"
        cd "${PREBUILT_BUILD}"
        ICU58_TGZ="icu-58.2.tar.gz"
        if [ ! -e "${ICU58_TGZ}" ]; then
            curl -L https://github.com/unicode-org/icu/releases/download/release-58-2/icu4c-58_2-src.tgz -o "${ICU58_TGZ}"
            if [ $? -ne 0 ]; then
                echo "ERROR: Failed to download ICU 58.2 source"
                exit 1
            fi
        fi
        tar -xf "${ICU58_TGZ}"
        if [ -d "icu" ]; then
            mkdir -p "icu-58.2"
            mv "icu" "icu-58.2/icu"
        fi
        cd "${SCRIPT_DIR}"
        echo "  ICU 58.2 source downloaded to ${ICU_58_SRC}/source"
    else
        echo "  ICU 58.2 source already present."
    fi

    # Patch ICU 58.2 for modern glibc (xlocale.h was removed in glibc 2.24+)
    if [ -f "${ICU_58_SRC}/source/i18n/digitlst.cpp" ]; then
        sed -i 's/#   include <xlocale.h>/#   include <locale.h>/' "${ICU_58_SRC}/source/i18n/digitlst.cpp" 2>/dev/null || true
        echo "  Patched ICU 58.2 digitlst.cpp for modern glibc (xlocale.h -> locale.h)"
    fi

    # Step 1: Build host ICU (needed for arm ICU cross-compilation)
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

    # Step 2: Build OpenSSL, curl, and ICU for arm individually.
    echo "Building ARMv7 prebuilt libraries (OpenSSL, curl, ICU)..."
    cd "${SCRIPT_DIR}/prebuilt"

    export CC_BASE="${CROSS_PREFIX}-gcc"
    export CXX_BASE="${CROSS_PREFIX}-g++"
    # Include armv7 flags in CC/CXX so build-libraries.sh captures them as
    # CUSTOM_CC/CUSTOM_CXX and uses them instead of platform.inc's armv6 defaults
    export CC="${CROSS_PREFIX}-gcc -march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard"
    export CXX="${CROSS_PREFIX}-g++ -march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard"

    mkdir -p "${PREBUILT_ARM_DIR}"

    OPENSSL_INSTALL_DIR="${SCRIPT_DIR}/prebuilt/build/install/linux/arm"

    # Build OpenSSL
    echo "  Building OpenSSL for arm..."
    if ! ./build-libraries.sh linux arm openssl; then
        echo "ERROR: Failed to build OpenSSL for arm"
        exit 1
    fi

    # Remove shared OpenSSL libraries so curl's configure uses static .a libs
    echo "  Removing OpenSSL .so files to force static linking in curl..."
    rm -f "${OPENSSL_INSTALL_DIR}/lib/libcrypto.so" \
          "${OPENSSL_INSTALL_DIR}/lib/libcrypto.so.1.1" \
          "${OPENSSL_INSTALL_DIR}/lib/libssl.so" \
          "${OPENSSL_INSTALL_DIR}/lib/libssl.so.1.1"

    # Copy arm libz.so into the OpenSSL install lib directory so curl's
    # configure can find it via -L${INSTALL_DIR}/linux/arm/lib
    if [ -f "${ARM_LIB_DIR}/libz.so" ]; then
        echo "  Copying arm libz.so to OpenSSL install dir for curl..."
        cp -a "${ARM_LIB_DIR}/libz.so"* "${OPENSSL_INSTALL_DIR}/lib/" 2>/dev/null || true
        cp -a "${ARM_LIB_DIR}/libz.so.1" "${OPENSSL_INSTALL_DIR}/lib/" 2>/dev/null || true
    fi

    # Build curl
    echo "  Building curl for arm..."
    export ac_cv_header_zstd_h=no
    if ! ./build-libraries.sh linux arm curl; then
        echo "ERROR: Failed to build curl for arm"
        exit 1
    fi

    # Build ICU 58.2 for arm (matching existing prebuilt headers)
    echo "  Building ICU 58.2 for arm..."
    cd "${SCRIPT_DIR}"

    ICU58_INSTALL_DIR="${SCRIPT_DIR}/prebuilt/build/install/linux/arm"
    ICU58_ARCH_BUILD="${PREBUILT_BUILD}/icu-58.2-linux-arm"

    if [ ! -f "${ICU58_INSTALL_DIR}/lib/libicuuc.a" ]; then
        echo "    Cross-compiling ICU 58.2 for arm..."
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
            --host=arm-linux-gnueabihf \
            --with-cross-build="${HOST_ICU_BUILD}" \
            --disable-shared --enable-static \
            --prefix=/ --with-data-packaging=static \
            --disable-samples --disable-tests --disable-extras \
            > "${ICU58_ARCH_BUILD}/icu58-arm.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: ICU 58.2 arm configure failed."
            tail -30 "${ICU58_ARCH_BUILD}/icu58-arm.log"
            exit 1
        fi

        sed -i -e "s/\(^CXXFLAGS.*\)--std=c++0x/\1/" icudefs.mk 2>/dev/null || true
        mkdir -p lib bin

        make -j$(nproc) >> "${ICU58_ARCH_BUILD}/icu58-arm.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: ICU 58.2 arm build failed."
            tail -30 "${ICU58_ARCH_BUILD}/icu58-arm.log"
            exit 1
        fi

        make DESTDIR="${ICU58_INSTALL_DIR}" install >> "${ICU58_ARCH_BUILD}/icu58-arm.log" 2>&1
        if [ $? -ne 0 ]; then
            echo "ERROR: ICU 58.2 arm install failed."
            tail -30 "${ICU58_ARCH_BUILD}/icu58-arm.log"
            exit 1
        fi

        cd "${SCRIPT_DIR}"

        # Copy ICU 58.2 libraries to prebuilt output dir
        mkdir -p "${PREBUILT_ARM_DIR}"
        for L in data i18n io le lx tu uc; do
            if [ -f "${ICU58_INSTALL_DIR}/lib/libicu${L}.a" ]; then
                cp "${ICU58_INSTALL_DIR}/lib/libicu${L}.a" "${PREBUILT_ARM_DIR}/libicu${L}.a"
            fi
        done
        echo "    ICU 58.2 arm build complete."
    else
        echo "    ICU 58.2 arm already built."
    fi

    # Restore cross-compiler env vars
    export CC="${CROSS_PREFIX}-gcc"
    export CXX="${CROSS_PREFIX}-g++"
    export AR="${CROSS_PREFIX}-ar"
    export RANLIB="${CROSS_PREFIX}-ranlib"

    # Create ICU stub libraries
    mkdir -p "${PREBUILT_ARM_DIR}"
    for stublib in libicule.a libiculx.a; do
        if [ ! -f "${PREBUILT_ARM_DIR}/${stublib}" ]; then
            echo "  Creating empty stub: ${stublib}"
            "${CROSS_PREFIX}-ar" rcs "${PREBUILT_ARM_DIR}/${stublib}"
        fi
    done

    echo "ARMv7 prebuilt libraries build complete."
else
    echo "ARMv7 prebuilt libraries already present."
fi

echo ""
echo "Contents of ${PREBUILT_ARM_DIR}/:"
ls -la "${PREBUILT_ARM_DIR}/"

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
log "CONFIGURING BUILD (GYP) - linux-arm / armv7-hf"

export CC="${CROSS_PREFIX}-gcc"
export CXX="${CROSS_PREFIX}-g++"
export AR="${CROSS_PREFIX}-ar"
export RANLIB="${CROSS_PREFIX}-ranlib"
export LINK="${CROSS_PREFIX}-g++"
export OBJCOPY="${CROSS_PREFIX}-objcopy"
export OBJDUMP="${CROSS_PREFIX}-objdump"
export STRIP="${CROSS_PREFIX}-strip"

export CC_host="gcc"
export CXX_host="g++"

# ARMv7 CPU flags with hard-float
export CFLAGS="-march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard"
export CXXFLAGS="-march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard"
export LDFLAGS="-L${SCRIPT_DIR}/thirdparty/ARM-libraries-Linux32/usr/lib/arm-linux-gnueabihf"

echo "Running: ./config.sh --platform linux-arm --generator-output ${BUILD_DIR} -Dcross_compile=1"
echo ""
echo "  CC       = ${CC}"
echo "  CXX      = ${CXX}"
echo "  CFLAGS   = ${CFLAGS}"
echo "  CXXFLAGS = ${CXXFLAGS}"
echo ""

./config.sh --platform linux-arm --generator-output "${BUILD_DIR}" -Dcross_compile=1

echo ""
echo "GYP configuration complete."

# ---------------------------------------------------------------------------
# Build standalone
# ---------------------------------------------------------------------------
log "BUILDING STANDALONE (make) - ARMv7 cross-compilation"

echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) standalone"
echo ""

make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) standalone

# Build externals
log "BUILDING EXTERNALS (make) - ARMv7 cross-compilation"

EXTERNALS="dbmysql dbodbc dbpostgresql dbsqlite external-revdb external-revxml external-revzip external-revandroid"
echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) ${EXTERNALS}"
echo ""

make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) ${EXTERNALS}

# Build revsecurity
log "BUILDING revsecurity (make) - ARMv7 cross-compilation"
make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) revsecurity

# ---------------------------------------------------------------------------
# Report results
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

BINARY="${BUILD_DIR}/out/${BUILDTYPE}/standalone-community"

if [ -f "${BINARY}" ]; then
    echo "Binary:  ${BINARY}"
    echo "Size:    $(du -h "${BINARY}" | cut -f1)"
    echo "Built:   $(stat -c %y "${BINARY}")"
    echo ""
    echo "Architecture: $(file "${BINARY}")"
    echo ""

    # Strip debug symbols for release builds
    if [ "${BUILDTYPE}" = "Release" ]; then
        echo "=== STRIPPING DEBUG SYMBOLS ==="
        echo "Before: $(du -h "${BINARY}" | cut -f1)"
        ${CROSS_PREFIX}-objcopy --only-keep-debug "${BINARY}" "${BINARY}.debug"
        ${CROSS_PREFIX}-strip --strip-debug "${BINARY}"
        ${CROSS_PREFIX}-objcopy --add-gnu-debuglink="${BINARY}.debug" "${BINARY}"
        ${CROSS_PREFIX}-strip "${BINARY}"
        echo "After:  $(du -h "${BINARY}" | cut -f1)"
        echo ""
    fi

    echo "To deploy: Copy ${BINARY} to Runtime/Linux/armv7-hf/Standalone"
else
    echo "ERROR: Build output not found at ${BINARY}"
    exit 1
fi
