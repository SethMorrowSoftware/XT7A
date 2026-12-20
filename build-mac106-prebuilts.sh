#!/bin/bash
###############################################################################
# build-mac106-prebuilts.sh
#
# Build the static prebuilt libraries (OpenSSL, ICU, curl) needed by the
# engine link, for i386 with the MacOSX10.6 SDK — inside the Snow Leopard
# QEMU VM (Xcode 3.2 / GCC 4.2 only, no clang, no xcrun, no TLS 1.2).
#
# This mirrors build-mac32.sh's prebuilt step (thirdparty/intel-x32-mac)
# but adapted for the 10.6 guest:
#   - gcc-4.2/g++-4.2 instead of clang
#   - /Developer/SDKs/MacOSX10.6.sdk instead of xcrun-discovered SDK
#   - uname -m is i386, so the ICU "host tools" build IS the target build —
#     no separate x86_64 tools pass is needed.
#
# Networking note: the guest's curl 7.19.7/OpenSSL 0.9.8 cannot do TLS 1.2,
# so HTTPS downloads fail. Source tarballs must be PRE-SEEDED into the
# expected build dirs (see build-remote-snowleopard.sh, which copies them
# from thirdparty/intel-x32-mac/sources/ via scp).
#
# Usage: bash build-mac106-prebuilts.sh
###############################################################################
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"
source "thirdparty/intel-x32-mac/versions.sh"

BUILD_ROOT="${SCRIPT_DIR}/_build/prebuilts"
OUTPUT_DIR="${SCRIPT_DIR}/prebuilt/lib/mac"
SDK_PATH="/Developer/SDKs/MacOSX10.6.sdk"
ARCH="i386"
MINVER="10.6"

CC_BASE="gcc-4.2"
CXX_BASE="g++-4.2"
CC="${CC_BASE} -arch ${ARCH} -isysroot ${SDK_PATH} -mmacosx-version-min=${MINVER}"
CXX="${CXX_BASE} -arch ${ARCH} -isysroot ${SDK_PATH} -mmacosx-version-min=${MINVER}"

mkdir -p "$BUILD_ROOT" "$OUTPUT_DIR"

log() { echo ""; echo "=== $1 ==="; echo ""; }
fail() { echo "ERROR: $1"; exit 1; }

fetch_or_fail() {
    # $1 = dir, $2 = tarball name, $3.. = urls
    local dir="$1" tgz="$2"; shift 2
    (cd "$dir"
     if [ ! -f "$tgz" ]; then
         echo "  $tgz not pre-seeded; attempting guest download (may fail on old TLS)"
         local ok=0
         for url in "$@"; do
             curl -L -o "$tgz" "$url" && { ok=1; break; }
         done
         [ $ok -eq 1 ] || { echo "  MISSING: $tgz — place it in $dir"; return 1; }
     fi)
}

# ===========================================================================
log "OpenSSL ${OPENSSL_VERSION} (i386, 10.6 SDK)"
# ===========================================================================
BUILD_DIR="${BUILD_ROOT}/openssl"
INSTALL_DIR="${BUILD_DIR}/install"
mkdir -p "$BUILD_DIR" "$INSTALL_DIR"

OPENSSL_TGZ="openssl-${OPENSSL_VERSION}.tar.gz"
OPENSSL_SRC="openssl-${OPENSSL_VERSION}"
OPENSSL_ARCH_SRC="${OPENSSL_SRC}-mac-${ARCH}"
OPENSSL_ARCH_LOG="${OPENSSL_ARCH_SRC}.log"
OPENSSL_ARCH_CONFIG="no-shared no-asm --prefix=${INSTALL_DIR}/${ARCH} darwin-i386-cc"

# A thin-i386 1.0.x archive would pass a plain lipo check, so test for a
# 1.1.x-only symbol to catch stale libraries built by older versions.sh pins.
openssl_ok() {
    [ -f "${OUTPUT_DIR}/libcustomssl.a" ] || return 1
    lipo -info "${OUTPUT_DIR}/libcustomssl.a" 2>&1 | grep -q i386 || return 1
    nm "${OUTPUT_DIR}/libcustomcrypto.a" 2>/dev/null | grep -q '_OPENSSL_init_crypto'
}

if openssl_ok; then
    echo "  Already built (i386, OpenSSL 1.1.x), skipping"
else
    # The 1.1.1w tarball is vendored at the repo root and reaches the guest
    # via the normal source sync — no guest download needed.
    [ -f "${BUILD_DIR}/${OPENSSL_TGZ}" ] || \
        cp "${SCRIPT_DIR}/${OPENSSL_TGZ}" "${BUILD_DIR}/" 2>/dev/null || true
    fetch_or_fail "$BUILD_DIR" "$OPENSSL_TGZ" "$OPENSSL_URL" "$OPENSSL_URL_FALLBACK" || fail "openssl tarball missing"
    ( cd "$BUILD_DIR"
      [ -d "$OPENSSL_SRC" ] || { tar xf "$OPENSSL_TGZ"; }
      [ -d "$OPENSSL_ARCH_SRC" ] || cp -r "$OPENSSL_SRC" "$OPENSSL_ARCH_SRC"
      cd "$OPENSSL_ARCH_SRC"

      if [ ! -f config.cmd ] || [ "$(cat config.cmd)" != "$OPENSSL_ARCH_CONFIG" ]; then
          export CC="$CC"
          perl ./Configure $OPENSSL_ARCH_CONFIG > "$OPENSSL_ARCH_LOG" 2>&1

          make clean >> "$OPENSSL_ARCH_LOG" 2>&1 || true
          make >> "$OPENSSL_ARCH_LOG" 2>&1
          make install_sw >> "$OPENSSL_ARCH_LOG" 2>&1 \
              && echo "$OPENSSL_ARCH_CONFIG" > config.cmd \
              || { tail -30 "$OPENSSL_ARCH_LOG"; fail "OpenSSL build failed — see $BUILD_DIR/$OPENSSL_ARCH_SRC/$OPENSSL_ARCH_LOG"; }
      fi )

    for pair in "libcrypto.a libcrypto.a" "libssl.a libssl.a" \
                "libcrypto.a libcustomcrypto.a" "libssl.a libcustomssl.a"; do
        set -- $pair
        cp "${INSTALL_DIR}/${ARCH}/lib/$1" "${OUTPUT_DIR}/$2"
    done
    echo "  Installed: $(lipo -info ${OUTPUT_DIR}/libssl.a | sed 's/.*: //')"
fi

# ===========================================================================
log "ICU ${ICU_VERSION} (i386, 10.6 SDK)"
# ===========================================================================
BUILD_DIR="${BUILD_ROOT}/icu"
INSTALL_DIR="${BUILD_DIR}/install"
mkdir -p "$BUILD_DIR" "$INSTALL_DIR"

ICU_TGZ="icu-${ICU_VERSION}.tar.gz"
ICU_SRC="icu-${ICU_VERSION}"
ICU_BUILD="${ICU_SRC}-mac-${ARCH}"
ICU_LOG="${ICU_BUILD}.log"
ICU_CONFIG="--disable-shared --enable-static --prefix=/ --with-data-packaging=static --disable-samples --disable-tests --disable-extras"
ICU_CFLAGS="-DU_USING_ICU_NAMESPACE=0 -DUNISTR_FROM_CHAR_EXPLICIT=explicit -DUNISTR_FROM_STRING_EXPLICIT=explicit -arch ${ARCH} -isysroot ${SDK_PATH} -mmacosx-version-min=${MINVER}"

if [ -f "${OUTPUT_DIR}/libicui18n.a" ] && lipo -info "${OUTPUT_DIR}/libicui18n.a" 2>&1 | grep -q i386; then
    echo "  Already built (i386), skipping"
else
    fetch_or_fail "$BUILD_DIR" "$ICU_TGZ" "$ICU_URL" "$ICU_URL_FALLBACK" || fail "icu tarball missing"
    ( cd "$BUILD_DIR"
      [ -d "$ICU_SRC" ] || { tar xf "$ICU_TGZ"; mv icu "$ICU_SRC"; }
      mkdir -p "$ICU_BUILD"; cd "$ICU_BUILD"

      # Guest is i386: a single native build produces both libraries and the
      # icupkg/pkgdata tools — no cross-build needed.
      export CC="$CC"
      export CXX="$CXX"
      export CFLAGS="$ICU_CFLAGS"
      export CXXFLAGS="$ICU_CFLAGS"

      "../${ICU_SRC}/source/runConfigureICU" MacOSX $ICU_CONFIG \
          --prefix="${INSTALL_DIR}/mac/${ARCH}" > "$ICU_LOG" 2>&1

      make clean >> "$ICU_LOG" 2>&1 || true
      make -j2 >> "$ICU_LOG" 2>&1
      make install >> "$ICU_LOG" 2>&1 \
          || { tail -30 "$ICU_LOG"; fail "ICU build failed — see $BUILD_DIR/$ICU_BUILD/$ICU_LOG"; }
    )

    for L in data i18n io tu uc; do
        SRC_LIB="${INSTALL_DIR}/mac/${ARCH}/lib/libicu${L}.a"
        [ -f "$SRC_LIB" ] && cp "$SRC_LIB" "${OUTPUT_DIR}/libicu${L}.a" \
            || echo "  WARNING: $SRC_LIB not found"
    done
    echo "  Installed: $(lipo -info ${OUTPUT_DIR}/libicui18n.a | sed 's/.*: //')"
fi

# ===========================================================================
log "curl ${CURL_VERSION} (i386, 10.6 SDK)"
# ===========================================================================
BUILD_DIR="${BUILD_ROOT}/curl"
INSTALL_DIR="${BUILD_DIR}/install"
OPENSSL_INSTALL="${BUILD_ROOT}/openssl/install/${ARCH}"
mkdir -p "$BUILD_DIR" "$INSTALL_DIR"

CURL_TGZ="curl-${CURL_VERSION}.tar.gz"
CURL_SRC="curl-${CURL_VERSION}"
CURL_ARCH_SRC="${CURL_SRC}-mac-${ARCH}"
CURL_ARCH_LOG="${CURL_ARCH_SRC}.log"

# curl objects embed OpenSSL's struct layout from compile time — an archive
# built against 1.0.x headers is ABI-incompatible with 1.1.x (opaque structs),
# so force a rebuild whenever the OpenSSL libs are newer.
if [ -f "${OUTPUT_DIR}/libcurl.a" ] && [ "${OUTPUT_DIR}/libcustomcrypto.a" -nt "${OUTPUT_DIR}/libcurl.a" ]; then
    echo "  OpenSSL newer than libcurl.a — forcing rebuild against new headers"
    rm -f "${OUTPUT_DIR}/libcurl.a" "${BUILD_DIR}/${CURL_ARCH_SRC}/config.cmd"
fi

if [ -f "${OUTPUT_DIR}/libcurl.a" ] && lipo -info "${OUTPUT_DIR}/libcurl.a" 2>&1 | grep -q i386; then
    echo "  Already built (i386), skipping"
else
    fetch_or_fail "$BUILD_DIR" "$CURL_TGZ" "$CURL_URL" "$CURL_URL_FALLBACK" || fail "curl tarball missing"

    CURL_CONFIG="--disable-debug \
        --enable-http --enable-ftp --disable-file --disable-ldap --disable-ldaps --disable-rtsp --disable-dict --disable-telnet \
        --disable-tftp --disable-pop3 --disable-imap --disable-smtp \
        --disable-manual \
        --disable-sspi --disable-crypto-auth --disable-cookies \
        --without-gnutls --without-polarssl --without-nss --without-libssh2 --without-librtmp --without-libidn \
        --with-ssl=${OPENSSL_INSTALL} \
        --prefix=${INSTALL_DIR}/${ARCH}"

    ( cd "$BUILD_DIR"
      [ -d "$CURL_SRC" ] || tar xf "$CURL_TGZ"
      [ -d "$CURL_ARCH_SRC" ] || cp -r "$CURL_SRC" "$CURL_ARCH_SRC"
      cd "$CURL_ARCH_SRC"

      if [ ! -f config.cmd ] || [ "$(cat config.cmd)" != "$CURL_CONFIG" ]; then
          export CC="$CC"
          export CFLAGS="-arch ${ARCH} -isysroot ${SDK_PATH} -mmacosx-version-min=${MINVER}"
          ./configure $CURL_CONFIG > "$CURL_ARCH_LOG" 2>&1
          make clean >> "$CURL_ARCH_LOG" 2>&1 || true
          make >> "$CURL_ARCH_LOG" 2>&1
          make install >> "$CURL_ARCH_LOG" 2>&1 \
              && echo "$CURL_CONFIG" > config.cmd \
              || { tail -30 "$CURL_ARCH_LOG"; fail "curl build failed — see $BUILD_DIR/$CURL_ARCH_SRC/$CURL_ARCH_LOG"; }
      fi )

    cp "${INSTALL_DIR}/${ARCH}/lib/libcurl.a" "${OUTPUT_DIR}/libcurl.a"
    echo "  Installed: $(lipo -info ${OUTPUT_DIR}/libcurl.a | sed 's/.*: //')"
fi

# ===========================================================================
log "Prebuilt summary"
# ===========================================================================
for lib in libcrypto.a libssl.a libcustomcrypto.a libcustomssl.a \
           libicudata.a libicui18n.a libicuio.a libicutu.a libicuuc.a libcurl.a; do
    if [ -f "${OUTPUT_DIR}/${lib}" ]; then
        echo "  OK   ${lib}: $(lipo -info "${OUTPUT_DIR}/${lib}" 2>&1 | sed 's/.*: //')"
    else
        echo "  MISS ${lib}"
    fi
done
