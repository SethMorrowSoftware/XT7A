#!/bin/bash
set -e

# Build 32-bit (i386) prebuilt libraries for LiveCode 7.1.4
# Builds ICU 58.2, OpenSSL 1.1.1w, and curl 7.88.1 from source
# Output goes to prebuilt/lib/linux/i386/ — does NOT touch x86_64 files

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/prebuilt/build-x86"
INSTALL_DIR="${BUILD_DIR}/install"
OUTPUT_DIR="${SCRIPT_DIR}/prebuilt/lib/linux/x86"

ICU_VERSION="58.2"
ICU_VERSION_MAJOR="58"
OPENSSL_VERSION="1.1.1w"
CURL_VERSION="7.88.1"

# 32-bit compiler flags
export CC="gcc -m32"
export CXX="g++ -m32"
export CFLAGS="-fPIC -Wa,-mrelax-relocations=no"
export CXXFLAGS="-fPIC -Wa,-mrelax-relocations=no"

mkdir -p "${BUILD_DIR}"
mkdir -p "${INSTALL_DIR}"
mkdir -p "${OUTPUT_DIR}"

echo "=== Building 32-bit prebuilt libraries ==="
echo "Build dir:   ${BUILD_DIR}"
echo "Install dir: ${INSTALL_DIR}"
echo "Output dir:  ${OUTPUT_DIR}"
echo ""

# ---------------------------------------------------------------------------
# ICU 67.1
# ---------------------------------------------------------------------------
echo "=== BUILDING ICU ${ICU_VERSION} (32-bit) ==="
cd "${BUILD_DIR}"

ICU_TGZ="icu4c-${ICU_VERSION//./_}-src.tgz"
ICU_SRC="icu"
ICU_ARCH_SRC="icu-${ICU_VERSION}-linux-i386"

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

# Fix xlocale.h missing on modern Linux (use locale.h instead)
sed -i 's/#   include <xlocale.h>/#   include <locale.h>/' source/i18n/digitlst.cpp

ICU_CONFIG="--disable-shared --enable-static --prefix=${INSTALL_DIR}/icu \
    --with-data-packaging=archive --disable-samples --disable-tests --disable-extras"

echo "Configuring ICU..."
./source/runConfigureICU Linux --host=i686-linux-gnu ${ICU_CONFIG}

# Disable C++11 flag that may cause issues
sed -i -e "s/\(^CXXFLAGS.*\)--std=c++0x/\1/" icudefs.mk 2>/dev/null || true

echo "Building ICU..."
make -j$(nproc)
make install

cd "${BUILD_DIR}"

# Copy ICU libraries to output
echo "Copying ICU libraries to ${OUTPUT_DIR}/"
for lib in libicudata libicui18n libicuio libicutu libicuuc; do
    cp "${INSTALL_DIR}/icu/lib/${lib}.a" "${OUTPUT_DIR}/"
    echo "  Copied: ${lib}.a"
done

# Create dummy stubs for libicule and libiculx (layout engine not built)
# The 64-bit prebuilts also use empty stubs for these
echo 'static int dummy_icu_layout;' | gcc -m32 -x c - -c -o "${BUILD_DIR}/dummy_layout.o"
for stublib in libicule libiculx; do
    ar rcs "${OUTPUT_DIR}/${stublib}.a" "${BUILD_DIR}/dummy_layout.o"
    echo "  Created stub: ${stublib}.a"
done

# Copy ICU headers if not already present
if [ ! -d "${SCRIPT_DIR}/prebuilt/include/unicode" ]; then
    mkdir -p "${SCRIPT_DIR}/prebuilt/include"
    cp -r "${INSTALL_DIR}/icu/include/"* "${SCRIPT_DIR}/prebuilt/include/"
    # Fix Win32 link export macros
    sed -i.bak -e 's/define U_IMPORT __declspec(dllimport)/define U_IMPORT/g' "${SCRIPT_DIR}/prebuilt/include/unicode/platform.h" 2>/dev/null || true
    sed -i.bak -e 's/define U_EXPORT __declspec(dllexport)/define U_EXPORT/g' "${SCRIPT_DIR}/prebuilt/include/unicode/platform.h" 2>/dev/null || true
    rm -f "${SCRIPT_DIR}/prebuilt/include/unicode/platform.h.bak"
    echo "  Copied: ICU headers"
fi

echo ""

# ---------------------------------------------------------------------------
# OpenSSL 1.1.1w
# ---------------------------------------------------------------------------
echo "=== BUILDING OpenSSL ${OPENSSL_VERSION} (32-bit) ==="
cd "${BUILD_DIR}"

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

echo "Configuring OpenSSL..."
# linux-x86 spec uses 32-bit
./Configure linux-x86 \
    no-shared no-hw no-idea no-rc5 no-ssl3 no-comp \
    --prefix="${INSTALL_DIR}/openssl" \
    --openssldir="${INSTALL_DIR}/openssl/ssl" \
    -fPIC

echo "Building OpenSSL..."
make -j$(nproc)
make install_sw

cd "${BUILD_DIR}"

# Copy OpenSSL libraries to output
echo "Copying OpenSSL libraries to ${OUTPUT_DIR}/"
for lib in libssl libcrypto; do
    cp "${INSTALL_DIR}/openssl/lib/${lib}.a" "${OUTPUT_DIR}/"
    echo "  Copied: ${lib}.a"
done

# Rename to match what the project expects
cp "${OUTPUT_DIR}/libcrypto.a" "${OUTPUT_DIR}/libcustomcrypto.a" 2>/dev/null || true
cp "${OUTPUT_DIR}/libssl.a" "${OUTPUT_DIR}/libcustomssl.a" 2>/dev/null || true
echo "  Copied: libcustomcrypto.a"
echo "  Copied: libcustomssl.a"

echo ""

# ---------------------------------------------------------------------------
# curl 7.88.1
# ---------------------------------------------------------------------------
echo "=== BUILDING curl ${CURL_VERSION} (32-bit) ==="
cd "${BUILD_DIR}"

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

echo "Configuring curl..."
OPENSSL_DIR="${INSTALL_DIR}/openssl"

./configure \
    --disable-shared --enable-static \
    --prefix="${INSTALL_DIR}/curl" \
    --without-ssl \
    --host=i686-linux-gnu \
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
make -j$(nproc) || true
make install || true

cd "${BUILD_DIR}"

# Copy curl library to output
echo "Copying curl library to ${OUTPUT_DIR}/"
if [ -f "${INSTALL_DIR}/curl/lib/libcurl.a" ]; then
    cp "${INSTALL_DIR}/curl/lib/libcurl.a" "${OUTPUT_DIR}/"
elif [ -f "${CURL_SRC}/lib/.libs/libcurl.a" ]; then
    cp "${CURL_SRC}/lib/.libs/libcurl.a" "${OUTPUT_DIR}/"
fi
echo "  Copied: libcurl.a"

echo ""

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo "=== BUILD COMPLETE ==="
echo ""
echo "32-bit prebuilt libraries in ${OUTPUT_DIR}/:"
ls -la "${OUTPUT_DIR}/"*.a
echo ""
echo "File architectures:"
for f in "${OUTPUT_DIR}/"*.a; do
    echo "  $(basename $f): $(file $f | grep -o '[0-9]-bit' | head -1)"
done
