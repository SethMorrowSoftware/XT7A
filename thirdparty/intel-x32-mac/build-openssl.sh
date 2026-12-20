#!/bin/bash
###############################################################################
# build-openssl.sh
#
# Build OpenSSL for i386 macOS (target: 10.6+) using Xcode 9.4 toolchain.
#
# This script downloads OpenSSL source, builds it for i386, and installs
# the resulting .a files into prebuilt/lib/mac/.
#
# Based on the original LiveCode build-openssl.osx script, updated for
# modern Xcode (clang instead of gcc-4.2, current SDK paths).
###############################################################################
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/versions.sh"

# Paths
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${PROJECT_ROOT}/_build/prebuilts/openssl"
INSTALL_DIR="${BUILD_DIR}/install"
OUTPUT_DIR="${PROJECT_ROOT}/prebuilt/lib/mac"

# Toolchain
SDK_PATH="${SDK_PATH:-$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo '/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk')}"
CC="clang -arch i386 -isysroot ${SDK_PATH} -mmacosx-version-min=10.6"
ARCH="i386"

echo "=== Building OpenSSL ${OPENSSL_VERSION} for i386 ==="
echo "  SDK: ${SDK_PATH}"
echo "  Build dir: ${BUILD_DIR}"
echo "  Install dir: ${INSTALL_DIR}"
echo ""

mkdir -p "${BUILD_DIR}"
mkdir -p "${INSTALL_DIR}"
mkdir -p "${OUTPUT_DIR}"

cd "${BUILD_DIR}"

# Download source
OPENSSL_TGZ="openssl-${OPENSSL_VERSION}.tar.gz"
OPENSSL_SRC="openssl-${OPENSSL_VERSION}"

if [ ! -d "${OPENSSL_SRC}" ]; then
    if [ ! -f "${OPENSSL_TGZ}" ]; then
        echo "Downloading OpenSSL ${OPENSSL_VERSION}..."
        curl -L -o "${OPENSSL_TGZ}" "${OPENSSL_URL}" || curl -L -o "${OPENSSL_TGZ}" "${OPENSSL_URL_FALLBACK}"
    fi
    echo "Unpacking..."
    tar xf "${OPENSSL_TGZ}"
fi

OPENSSL_ARCH_SRC="${OPENSSL_SRC}-mac-${ARCH}"
# 1.1.1 Configure rejects the old 1.0.x options (no-hw) and has no
# 'make depend' step — the unified build handles deps itself.
OPENSSL_ARCH_CONFIG="no-shared no-asm --prefix=${INSTALL_DIR}/${ARCH} darwin-i386-cc"
OPENSSL_ARCH_LOG="${OPENSSL_ARCH_SRC}.log"

if [ ! -d "${OPENSSL_ARCH_SRC}" ]; then
    echo "Duplicating source for ${ARCH}..."
    cp -r "${OPENSSL_SRC}" "${OPENSSL_ARCH_SRC}"
fi

cd "${OPENSSL_ARCH_SRC}"

# Check if already configured
NEED_CONFIG=1
if [ -f "config.cmd" ]; then
    CURRENT_CONFIG=$(cat config.cmd)
    if [ "${OPENSSL_ARCH_CONFIG}" = "${CURRENT_CONFIG}" ]; then
        NEED_CONFIG=0
    fi
fi

if [ "${NEED_CONFIG}" = "1" ]; then
    echo "Configuring OpenSSL for ${ARCH}..."
    export CC="${CC}"
    perl ./Configure ${OPENSSL_ARCH_CONFIG} > "${OPENSSL_ARCH_LOG}" 2>&1

    echo "Building OpenSSL for ${ARCH}..."
    make clean >> "${OPENSSL_ARCH_LOG}" 2>&1 || true
    make >> "${OPENSSL_ARCH_LOG}" 2>&1
    make install_sw >> "${OPENSSL_ARCH_LOG}" 2>&1

    if [ $? -eq 0 ]; then
        echo "${OPENSSL_ARCH_CONFIG}" > config.cmd
    else
        echo "ERROR: OpenSSL build failed. See ${OPENSSL_ARCH_LOG}"
        exit 1
    fi
else
    echo "Found existing build for ${ARCH}"
fi

cd ..

# Copy libraries to prebuilt
echo "Installing libraries to ${OUTPUT_DIR}..."
cp "${INSTALL_DIR}/${ARCH}/lib/libcrypto.a" "${OUTPUT_DIR}/libcrypto.a"
cp "${INSTALL_DIR}/${ARCH}/lib/libssl.a" "${OUTPUT_DIR}/libssl.a"
cp "${INSTALL_DIR}/${ARCH}/lib/libcrypto.a" "${OUTPUT_DIR}/libcustomcrypto.a"
cp "${INSTALL_DIR}/${ARCH}/lib/libssl.a" "${OUTPUT_DIR}/libcustomssl.a"

# Also copy headers if not present
if [ ! -d "${PROJECT_ROOT}/prebuilt/include/openssl" ]; then
    mkdir -p "${PROJECT_ROOT}/prebuilt/include"
    cp -r "${INSTALL_DIR}/${ARCH}/include/openssl" "${PROJECT_ROOT}/prebuilt/include/openssl"
fi

echo ""
echo "OpenSSL build complete:"
echo "  libcrypto.a: $(lipo -info "${OUTPUT_DIR}/libcrypto.a" 2>&1 | sed 's/.*: //')"
echo "  libssl.a:    $(lipo -info "${OUTPUT_DIR}/libssl.a" 2>&1 | sed 's/.*: //')"
echo "  libcustomcrypto.a: $(lipo -info "${OUTPUT_DIR}/libcustomcrypto.a" 2>&1 | sed 's/.*: //')"
echo "  libcustomssl.a:    $(lipo -info "${OUTPUT_DIR}/libcustomssl.a" 2>&1 | sed 's/.*: //')"
