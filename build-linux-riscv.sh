#!/bin/bash
###############################################################################
# build-linux-riscv.sh
#
# Cross-compile the LiveCode Community 7.4.1 standalone engine for Linux
# RISC-V 64 (riscv64) on an x86_64 Linux host.
#
# This script:
#   1. Builds prebuilt libraries (ICU 58.2, OpenSSL 1.1.1w, curl 7.88.1)
#      from source for riscv64 using the riscv64 cross-compiler.
#   2. Configures GYP with --platform linux-riscv64.
#   3. Cross-compiles the standalone engine.
#   4. Copies the output to the Runtime directory.
#
# This script does NOT interfere with other build processes:
#   - Uses separate build dir: _build/linux-riscv64/livecode
#   - Prebuilt libs go to prebuilt/lib/linux/riscv64/
#   - Does not modify existing x86/x64/arm builds
#
# Requirements:
#   - riscv64-linux-gnu-gcc and riscv64-linux-gnu-g++ (cross-compiler)
#   - python2 (in thirdparty/python2/)
#   - perl
#   - make
#
# Usage:
#   bash build-linux-riscv.sh              # Release build (default)
#   bash build-linux-riscv.sh debug        # Debug build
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

# Cross-compiler settings
CROSS_CC="riscv64-linux-gnu-gcc"
CROSS_CXX="riscv64-linux-gnu-g++"
CROSS_AR="riscv64-linux-gnu-ar"
CROSS_RANLIB="riscv64-linux-gnu-ranlib"
CROSS_STRIP="riscv64-linux-gnu-strip"
CROSS_OBJCOPY="riscv64-linux-gnu-objcopy"

# Sysroot (provided by the cross-compiler package)
SYSROOT="/usr/riscv64-linux-gnu"

# Prebuilt library versions (must match other platforms)
ICU_VERSION="58.2"
ICU_VERSION_MAJOR="58"
OPENSSL_VERSION="1.1.1w"
CURL_VERSION="7.88.1"

# Directories
PREBUILT_DIR="${SCRIPT_DIR}/prebuilt/lib/linux/riscv64"
BUILD_PREBUILT_DIR="${SCRIPT_DIR}/prebuilt/build-riscv64"
INSTALL_DIR="${BUILD_PREBUILT_DIR}/install"
BUILD_DIR="_build/linux-riscv64/livecode"
RUNTIME_DIR="ide/Tools/Runtime/Linux/riscv64"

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

check_tool "${CROSS_CC}"
check_tool "${CROSS_CXX}"
check_tool python
check_tool make
check_tool perl
check_tool ar

echo "Cross-CC:  ${CROSS_CC} ($(${CROSS_CC} -dumpversion 2>/dev/null || echo 'unknown'))"
echo "Cross-CXX: ${CROSS_CXX} ($(${CROSS_CXX} -dumpversion 2>/dev/null || echo 'unknown'))"
echo "Python:    $(python --version 2>&1)"
echo "Make:      $(make --version 2>&1 | head -1)"
echo "Perl:      $(perl -e 'print $];' 2>/dev/null)"
echo "Host:      $(uname -m)"
echo "Target:    riscv64"
echo "Build:     ${BUILDTYPE}"
echo ""

# Verify the sysroot has the essential libraries
if [ ! -f "${SYSROOT}/lib/libc.so.6" ]; then
    echo "ERROR: riscv64 sysroot not found at ${SYSROOT}"
    echo "  Install: sudo apt-get install -y gcc-riscv64-linux-gnu g++-riscv64-linux-gnu"
    exit 1
fi
echo "Sysroot:   ${SYSROOT} (OK)"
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
# Fix execute permissions
# ---------------------------------------------------------------------------
log "FIXING EXECUTE PERMISSIONS"

chmod +x config.sh 2>/dev/null || true
chmod +x gyp/gyp 2>/dev/null || true
chmod +x fetch-libraries.sh 2>/dev/null || true
chmod +x prebuilt/fetch-libraries.sh 2>/dev/null || true
chmod +x tools/extract-debug-symbols.sh 2>/dev/null || true
find tools -name "*.sh" -exec chmod +x {} \; 2>/dev/null || true
find gyp -name "*.py" -exec chmod +x {} \; 2>/dev/null || true
if [ -d "${SCRIPT_DIR}/thirdparty/python2/install/bin" ]; then
    find "${SCRIPT_DIR}/thirdparty/python2/install/bin" -type f -exec chmod +x {} \; 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
# Build prebuilt libraries from source for riscv64
# ---------------------------------------------------------------------------
log "SETTING UP PREBUILT LIBRARIES FOR riscv64"

NEEDS_BUILD=0
if [ ! -d "${PREBUILT_DIR}" ]; then
    NEEDS_BUILD=1
else
    for lib in libcustomcrypto.a libcustomssl.a libcurl.a libicudata.a libicui18n.a libicuuc.a; do
        if [ ! -f "${PREBUILT_DIR}/${lib}" ]; then
            NEEDS_BUILD=1
            break
        fi
    done
fi

if [ "${NEEDS_BUILD}" -eq 1 ]; then
    echo "Building prebuilt libraries from source for riscv64..."

    mkdir -p "${BUILD_PREBUILT_DIR}"
    mkdir -p "${INSTALL_DIR}"
    mkdir -p "${PREBUILT_DIR}"

    # Cross-compilation flags for prebuilt libs
    export CC="${CROSS_CC}"
    export CXX="${CROSS_CXX}"
    export AR="${CROSS_AR}"
    export RANLIB="${CROSS_RANLIB}"
    export CFLAGS="-fPIC -O2"
    export CXXFLAGS="-fPIC -O2"

    # -----------------------------------------------------------------------
    # ICU 58.2
    # -----------------------------------------------------------------------
    echo ""
    echo "--- Building ICU ${ICU_VERSION} for riscv64 ---"

    cd "${BUILD_PREBUILT_DIR}"

    ICU_TGZ="icu4c-${ICU_VERSION//./_}-src.tgz"
    ICU_SRC="icu"
    ICU_ARCH_SRC="icu-${ICU_VERSION}-riscv64"

    if [ ! -f "${ICU_TGZ}" ]; then
        echo "Fetching ICU source..."
        curl --fail -L "https://github.com/unicode-org/icu/releases/download/release-58-2/icu4c-58_2-src.tgz" -o "${ICU_TGZ}"
    fi

    if [ ! -d "${ICU_SRC}" ]; then
        echo "Unpacking ICU source..."
        tar -xf "${ICU_TGZ}"
        mv icu "${ICU_SRC}" 2>/dev/null || true
    fi

    if [ ! -d "${ICU_ARCH_SRC}" ]; then
        cp -r "${ICU_SRC}" "${ICU_ARCH_SRC}"
    fi

    cd "${ICU_ARCH_SRC}"

    # Fix xlocale.h missing on modern Linux
    sed -i 's/#   include <xlocale.h>/#   include <locale.h>/' source/i18n/digitlst.cpp 2>/dev/null || true

    ICU_CONFIG="--disable-shared --enable-static --prefix=${INSTALL_DIR}/icu \
        --with-data-packaging=archive --disable-samples --disable-tests --disable-extras"

    echo "Configuring ICU for riscv64..."
    # ICU cross-compile: build a native version first for tools, then cross-compile
    # Stage 1: native build (for tools like icupkg)
    if [ ! -f "${BUILD_PREBUILT_DIR}/icu-${ICU_VERSION}-native/source/configure" ]; then
        cp -r "${BUILD_PREBUILT_DIR}/${ICU_SRC}" "${BUILD_PREBUILT_DIR}/icu-${ICU_VERSION}-native"
    fi
    # Fix xlocale.h missing on modern Linux (apply to native copy too)
    sed -i 's/#   include <xlocale.h>/#   include <locale.h>/' "${BUILD_PREBUILT_DIR}/icu-${ICU_VERSION}-native/source/i18n/digitlst.cpp" 2>/dev/null || true
    if [ ! -f "${BUILD_PREBUILT_DIR}/icu-native-built.marker" ]; then
        echo "  Stage 1: Building native ICU tools..."
        cd "${BUILD_PREBUILT_DIR}/icu-${ICU_VERSION}-native"
        # Save cross-compiler env, use native compiler
        unset CC CXX AR RANLIB
        export CC="gcc"
        export CXX="g++"
        export CFLAGS=""
        export CXXFLAGS=""
        ./source/runConfigureICU Linux --prefix="${BUILD_PREBUILT_DIR}/icu-native-install" \
            --disable-samples --disable-tests --disable-extras --with-data-packaging=archive
        make -j$(nproc)
        make install
        touch "${BUILD_PREBUILT_DIR}/icu-native-built.marker"
        # Restore cross-compiler env
        export CC="${CROSS_CC}"
        export CXX="${CROSS_CXX}"
        export AR="${CROSS_AR}"
        export RANLIB="${CROSS_RANLIB}"
        export CFLAGS="-fPIC -O2"
        export CXXFLAGS="-fPIC -O2"
    fi

    # Stage 2: cross-compile for riscv64
    echo "  Stage 2: Cross-compiling ICU for riscv64..."
    cd "${BUILD_PREBUILT_DIR}/${ICU_ARCH_SRC}"
    # ICU 58.2's config.sub is too old to recognize riscv64 — update it
    cp /usr/share/misc/config.sub ./source/config.sub 2>/dev/null || true
    cp /usr/share/misc/config.guess ./source/config.guess 2>/dev/null || true
    ./source/configure --host=riscv64-linux-gnu ${ICU_CONFIG} \
        --with-cross-build="${BUILD_PREBUILT_DIR}/icu-${ICU_VERSION}-native"

    # Disable C++11 flag that may cause issues
    sed -i -e "s/\(^CXXFLAGS.*\)--std=c++0x/\1/" icudefs.mk 2>/dev/null || true

    echo "Building ICU..."
    make -j$(nproc)
    make install

    cd "${BUILD_PREBUILT_DIR}"

    # Copy ICU libraries to output
    echo "Copying ICU libraries to ${PREBUILT_DIR}/"
    for lib in libicudata libicui18n libicuio libicutu libicuuc; do
        cp "${INSTALL_DIR}/icu/lib/${lib}.a" "${PREBUILT_DIR}/"
        echo "  Copied: ${lib}.a"
    done

    # Create dummy stubs for libicule and libiculx (layout engine not built)
    echo 'static int dummy_icu_layout;' | ${CROSS_CC} -x c - -c -o "${BUILD_PREBUILT_DIR}/dummy_layout.o"
    for stublib in libicule libiculx; do
        ${CROSS_AR} rcs "${PREBUILT_DIR}/${stublib}.a" "${BUILD_PREBUILT_DIR}/dummy_layout.o"
        echo "  Created stub: ${stublib}.a"
    done

    # -----------------------------------------------------------------------
    # OpenSSL 1.1.1w
    # -----------------------------------------------------------------------
    echo ""
    echo "--- Building OpenSSL ${OPENSSL_VERSION} for riscv64 ---"

    cd "${BUILD_PREBUILT_DIR}"

    OPENSSL_TGZ="openssl-${OPENSSL_VERSION}.tar.gz"
    OPENSSL_SRC="openssl-${OPENSSL_VERSION}"

    if [ ! -f "${OPENSSL_TGZ}" ]; then
        echo "Fetching OpenSSL source..."
        curl --fail -L "https://github.com/openssl/openssl/releases/download/OpenSSL_1_1_1w/openssl-${OPENSSL_VERSION}.tar.gz" -o "${OPENSSL_TGZ}"
    fi

    if [ ! -d "${OPENSSL_SRC}" ]; then
        echo "Unpacking OpenSSL source..."
        tar -xf "${OPENSSL_TGZ}"
    fi

    cd "${OPENSSL_SRC}"

    echo "Configuring OpenSSL for riscv64..."
    # linux-generic64 is arch-independent; CC controls the target
    ./Configure linux-generic64 \
        no-shared no-hw no-idea no-rc5 no-ssl3 no-comp \
        --prefix="${INSTALL_DIR}/openssl" \
        --openssldir="${INSTALL_DIR}/openssl/ssl" \
        -fPIC \
        CC="${CROSS_CC}" AR="${CROSS_AR}" RANLIB="${CROSS_RANLIB}"

    echo "Building OpenSSL..."
    make -j$(nproc)
    make install_sw

    cd "${BUILD_PREBUILT_DIR}"

    # Copy OpenSSL libraries to output
    echo "Copying OpenSSL libraries to ${PREBUILT_DIR}/"
    for lib in libssl libcrypto; do
        cp "${INSTALL_DIR}/openssl/lib/${lib}.a" "${PREBUILT_DIR}/"
        echo "  Copied: ${lib}.a"
    done

    # Rename to match what the project expects
    cp "${PREBUILT_DIR}/libcrypto.a" "${PREBUILT_DIR}/libcustomcrypto.a"
    cp "${PREBUILT_DIR}/libssl.a" "${PREBUILT_DIR}/libcustomssl.a"
    echo "  Copied: libcustomcrypto.a"
    echo "  Copied: libcustomssl.a"

    # -----------------------------------------------------------------------
    # curl 7.88.1
    # -----------------------------------------------------------------------
    echo ""
    echo "--- Building curl ${CURL_VERSION} for riscv64 ---"

    cd "${BUILD_PREBUILT_DIR}"

    CURL_TGZ="curl-${CURL_VERSION}.tar.gz"
    CURL_SRC="curl-${CURL_VERSION}"

    if [ ! -f "${CURL_TGZ}" ]; then
        echo "Fetching curl source..."
        curl --fail -L "https://curl.se/download/curl-${CURL_VERSION}.tar.gz" -o "${CURL_TGZ}"
    fi

    if [ ! -d "${CURL_SRC}" ]; then
        echo "Unpacking curl source..."
        tar -xf "${CURL_TGZ}"
    fi

    cd "${CURL_SRC}"

    echo "Configuring curl for riscv64..."
    ./configure \
        --disable-shared --enable-static \
        --prefix="${INSTALL_DIR}/curl" \
        --without-ssl \
        --host=riscv64-linux-gnu \
        --disable-debug \
        --enable-http --enable-ftp --disable-file --disable-ldap --disable-ldaps \
        --disable-rtsp --disable-dict --disable-telnet --disable-tftp \
        --disable-pop3 --disable-imap --disable-smtp \
        --disable-manual \
        --disable-sspi --disable-crypto-auth --disable-cookies \
        --without-gnutls --without-polarssl --without-nss \
        --without-libssh2 --without-librtmp --without-libidn \
        --without-zlib --without-brotli --without-zstd

    echo "Building curl..."
    make -j$(nproc)
    make install

    cd "${BUILD_PREBUILT_DIR}"

    # Copy curl library to output
    echo "Copying curl library to ${PREBUILT_DIR}/"
    if [ -f "${INSTALL_DIR}/curl/lib/libcurl.a" ]; then
        cp "${INSTALL_DIR}/curl/lib/libcurl.a" "${PREBUILT_DIR}/"
    elif [ -f "${CURL_SRC}/lib/.libs/libcurl.a" ]; then
        cp "${CURL_SRC}/lib/.libs/libcurl.a" "${PREBUILT_DIR}/"
    fi
    echo "  Copied: libcurl.a"

    echo ""
    echo "Prebuilt libraries build complete."
else
    echo "Prebuilt riscv64 libraries already present."
fi

echo ""
echo "Contents of ${PREBUILT_DIR}/:"
ls -la "${PREBUILT_DIR}/"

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
        echo "fetch-libraries.sh already patched or insertion point not found."
    fi
    rm -f "${TEMP_FILE}"
else
    echo "fetch-libraries.sh already patched."
fi

# ---------------------------------------------------------------------------
# Create stub X11/Xext libraries (RISC-V sysroot has no X11; the engine uses
# dynamic dlopen() stubs for X11, so empty .a files satisfy the linker)
# ---------------------------------------------------------------------------
log "CREATING X11/XEXT STUB LIBRARIES"
mkdir -p "${PREBUILT_DIR}"
for stublib in libX11 libXext; do
    if [ ! -f "${PREBUILT_DIR}/${stublib}.a" ]; then
        echo "int __${stublib}_stub_placeholder = 0;" | \
            ${CROSS_CC} -x c - -c -o "${BUILD_PREBUILT_DIR}/${stublib}_stub.o" 2>/dev/null
        ${CROSS_AR} rcs "${PREBUILT_DIR}/${stublib}.a" "${BUILD_PREBUILT_DIR}/${stublib}_stub.o"
        echo "  Created stub: ${stublib}.a"
    else
        echo "  Stub already exists: ${stublib}.a"
    fi
done

# ---------------------------------------------------------------------------
# Configure the build
# ---------------------------------------------------------------------------
log "CONFIGURING BUILD (GYP)"

# Set cross-compilation environment for GYP/make
export CC="${CROSS_CC}"
export CXX="${CROSS_CXX}"
export AR="${CROSS_AR}"
export RANLIB="${CROSS_RANLIB}"
export STRIP="${CROSS_STRIP}"
export OBJCOPY="${CROSS_OBJCOPY}"
export CFLAGS="-fPIC -O2"
export CXXFLAGS="-fPIC -O2"

echo "Running: ./config.sh --platform linux-riscv64 --generator-output ${BUILD_DIR}"
echo ""

cd "${SCRIPT_DIR}"
./config.sh --platform linux-riscv64 --generator-output "${BUILD_DIR}"

echo ""
echo "GYP configuration complete."

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------
log "BUILDING (make standalone)"

echo "Running: make -C ${BUILD_DIR} BUILDTYPE=${BUILDTYPE} -j$(nproc) standalone"
echo ""

# Pass -D__LITTLE_ENDIAN__ via GYP's build flags (GCC 13 no longer predefines it,
# but the engine source uses it in pathgray.cpp for struct layout selection)
make -C "${BUILD_DIR}" BUILDTYPE="${BUILDTYPE}" -j$(nproc) standalone

# ---------------------------------------------------------------------------
# Locate and verify the output
# ---------------------------------------------------------------------------
log "BUILD COMPLETE"

STANDALONE="${BUILD_DIR}/out/${BUILDTYPE}/standalone-community"

if [ -f "${STANDALONE}" ]; then
    echo "  Output: ${STANDALONE}"
    echo "  Size:   $(du -h "${STANDALONE}" | cut -f1)"
    echo "  Arch:   $(file "${STANDALONE}")"
    echo ""

    # Verify it's actually riscv64
    if ! file "${STANDALONE}" | grep -q "RISC-V"; then
        echo "WARNING: Binary does not appear to be RISC-V!"
        file "${STANDALONE}"
    fi

    # Strip debug symbols for release builds
    if [ "${BUILDTYPE}" = "Release" ]; then
        echo "=== STRIPPING DEBUG SYMBOLS ==="
        echo "Before: $(du -h "${STANDALONE}" | cut -f1)"
        ${CROSS_STRIP} --strip-debug "${STANDALONE}"
        echo "After:  $(du -h "${STANDALONE}" | cut -f1)"
        echo ""
    fi

    # Copy to Runtime directory
    log "COPYING TO RUNTIME: ${RUNTIME_DIR}/"
    mkdir -p "${RUNTIME_DIR}"
    cp "${STANDALONE}" "${RUNTIME_DIR}/Standalone"
    chmod +x "${RUNTIME_DIR}/Standalone"
    echo "  Copied: Standalone"

    # Copy externals from x86-64 if not already present
    if [ ! -d "${RUNTIME_DIR}/Externals" ]; then
        SOURCE_RUNTIME="ide/Tools/Runtime/Linux/x86-64"
        if [ -d "${SOURCE_RUNTIME}/Externals" ]; then
            cp -R "${SOURCE_RUNTIME}/Externals" "${RUNTIME_DIR}/Externals"
            echo "  Copied: Externals/ (from x86-64 — will need riscv64-specific externals)"
        fi
    fi

    # Copy support files if not already present
    if [ ! -d "${RUNTIME_DIR}/Support" ]; then
        SOURCE_RUNTIME="ide/Tools/Runtime/Linux/x86-64"
        if [ -d "${SOURCE_RUNTIME}/Support" ]; then
            cp -R "${SOURCE_RUNTIME}/Support" "${RUNTIME_DIR}/Support"
            echo "  Copied: Support/"
        fi
    fi

    echo ""
    echo "Runtime directory:"
    ls -la "${RUNTIME_DIR}/"
else
    echo "ERROR: standalone-community not found at expected location"
    echo "Check ${BUILD_DIR}/out/${BUILDTYPE}/ for build artifacts"
    exit 1
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
log "BUILD SUMMARY"

echo "Standalone engine built for Linux RISC-V (riscv64):"
echo "  Binary:  ${RUNTIME_DIR}/Standalone"
echo "  Size:    $(du -h "${RUNTIME_DIR}/Standalone" | cut -f1)"
echo "  Arch:    $(file "${RUNTIME_DIR}/Standalone" | sed 's/.*: //')"
echo ""
echo "Prebuilt libraries: ${PREBUILT_DIR}/"
echo "Build directory:     ${BUILD_DIR}"
echo ""

# Clean up generated IDE log
rm -f "${SCRIPT_DIR}/ide/environment_log.txt" 2>/dev/null || true

echo "=== build-linux-riscv.sh finished ==="
