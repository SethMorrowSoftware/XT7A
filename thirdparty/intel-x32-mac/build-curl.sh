#!/bin/bash
###############################################################################
# build-curl.sh
#
# Build libcurl for i386 macOS (target: 10.6+) using Xcode 9.4 toolchain.
#
# Downloads curl source, builds for i386, and installs the .a file into
# prebuilt/lib/mac/.
###############################################################################
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/versions.sh"

# Paths
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${PROJECT_ROOT}/_build/prebuilts/curl"
INSTALL_DIR="${BUILD_DIR}/install"
OUTPUT_DIR="${PROJECT_ROOT}/prebuilt/lib/mac"

# Toolchain
SDK_PATH="${SDK_PATH:-$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo '/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk')}"
CC="clang -arch i386 -isysroot ${SDK_PATH} -mmacosx-version-min=10.6"
ARCH="i386"

# Need OpenSSL install for --with-ssl
OPENSSL_INSTALL="${PROJECT_ROOT}/_build/prebuilts/openssl/install/${ARCH}"

echo "=== Building curl ${CURL_VERSION} for i386 ==="
echo "  SDK: ${SDK_PATH}"
echo ""

mkdir -p "${BUILD_DIR}"
mkdir -p "${INSTALL_DIR}"
mkdir -p "${OUTPUT_DIR}"

cd "${BUILD_DIR}"

# Download source
CURL_TGZ="curl-${CURL_VERSION}.tar.gz"
CURL_SRC="curl-${CURL_VERSION}"

if [ ! -d "${CURL_SRC}" ]; then
    if [ ! -f "${CURL_TGZ}" ]; then
        echo "Downloading curl ${CURL_VERSION}..."
        curl -L -o "${CURL_TGZ}" "${CURL_URL}" || curl -L -o "${CURL_TGZ}" "${CURL_URL_FALLBACK}"
    fi
    echo "Unpacking..."
    tar xf "${CURL_TGZ}"
fi

CURL_ARCH_SRC="${CURL_SRC}-mac-${ARCH}"
CURL_ARCH_LOG="${CURL_ARCH_SRC}.log"

# Curl configuration
CURL_CONFIG="--disable-debug \
    --enable-http --enable-ftp --disable-file --disable-ldap --disable-ldaps --disable-rtsp --disable-dict --disable-telnet \
    --disable-tftp --disable-pop3 --disable-imap --disable-smtp \
    --disable-manual \
    --disable-sspi --disable-crypto-auth --disable-cookies \
    --without-gnutls --without-polarssl --without-nss --without-libssh2 --without-librtmp --without-libidn \
    --with-ssl=${OPENSSL_INSTALL} \
    --prefix=${INSTALL_DIR}/${ARCH}"

if [ ! -d "${CURL_ARCH_SRC}" ]; then
    echo "Duplicating source for ${ARCH}..."
    cp -r "${CURL_SRC}" "${CURL_ARCH_SRC}"
fi

cd "${CURL_ARCH_SRC}"

# Check if already configured
NEED_CONFIG=1
if [ -f "config.cmd" ]; then
    CURRENT_CONFIG=$(cat config.cmd)
    if [ "${CURL_CONFIG}" = "${CURRENT_CONFIG}" ]; then
        NEED_CONFIG=0
    fi
fi

if [ "${NEED_CONFIG}" = "1" ]; then
    echo "Configuring curl for ${ARCH}..."
    export CC="${CC}"
    export CFLAGS="-arch i386 -isysroot ${SDK_PATH} -mmacosx-version-min=10.6"

    ./configure ${CURL_CONFIG} > "${CURL_ARCH_LOG}" 2>&1

    echo "Building curl for ${ARCH}..."
    make clean >> "${CURL_ARCH_LOG}" 2>&1 || true
    make >> "${CURL_ARCH_LOG}" 2>&1
    make install >> "${CURL_ARCH_LOG}" 2>&1

    if [ $? -eq 0 ]; then
        echo "${CURL_CONFIG}" > config.cmd
    else
        echo "ERROR: curl build failed. See ${CURL_ARCH_LOG}"
        exit 1
    fi
else
    echo "Found existing build for ${ARCH}"
fi

cd ..

# Copy library to prebuilt
echo "Installing libcurl.a to ${OUTPUT_DIR}..."
cp "${INSTALL_DIR}/${ARCH}/lib/libcurl.a" "${OUTPUT_DIR}/libcurl.a"

# Also copy headers if not present
if [ ! -d "${PROJECT_ROOT}/prebuilt/include/curl" ]; then
    mkdir -p "${PROJECT_ROOT}/prebuilt/include"
    cp -r "${INSTALL_DIR}/${ARCH}/include/curl" "${PROJECT_ROOT}/prebuilt/include/curl"
fi

echo ""
echo "curl build complete:"
echo "  libcurl.a: $(lipo -info "${OUTPUT_DIR}/libcurl.a" 2>&1 | sed 's/.*: //')"
