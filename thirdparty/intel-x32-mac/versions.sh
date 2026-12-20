#!/bin/bash
# Version strings for prebuilt libraries
# NOTE: OPENSSL_VERSION must match thirdparty/libopenssl/include (headers) and
# ssl.stubs (exports). This tree vendors OpenSSL 1.1.1w — the engine/revsecurity
# stubs use 1.1.x-only APIs (OPENSSL_sk_*, EVP_MD_CTX_new, RSA_set0_*, ...).
OPENSSL_VERSION="1.1.1w"
ICU_VERSION="58.2"
ICU_VERSION_MAJOR="58"
ICU_VERSION_ALT="58_2"
CURL_VERSION="7.47.1"

# Download URLs (with fallbacks)
OPENSSL_URL="https://www.openssl.org/source/old/1.1.1/openssl-${OPENSSL_VERSION}.tar.gz"
OPENSSL_URL_FALLBACK="https://github.com/openssl/openssl/releases/download/OpenSSL_1_1_1w/openssl-${OPENSSL_VERSION}.tar.gz"

ICU_URL="https://downloads.sourceforge.net/project/icu/ICU4C/${ICU_VERSION}/icu4c-${ICU_VERSION_ALT}-src.tgz"
ICU_URL_FALLBACK="https://web.archive.org/web/2018/http://download.icu-project.org/files/icu4c/${ICU_VERSION}/icu4c-${ICU_VERSION_ALT}-src.tgz"

CURL_URL="https://curl.se/download/curl-${CURL_VERSION}.tar.gz"
CURL_URL_FALLBACK="https://web.archive.org/web/2018/https://curl.haxx.se/download/curl-${CURL_VERSION}.tar.gz"

# SDK selection: an i386 build needs an SDK whose .tbd stubs contain i386
# slices. Xcode 10's MacOSX10.14 SDK dropped i386 entirely, so prefer an
# installed MacOSX10.13 SDK in ~/SDKs. Override with SDK_PATH=/path/to.sdk
if [ -z "${SDK_PATH:-}" ]; then
    if [ -d "$HOME/SDKs/MacOSX10.13.sdk" ]; then
        SDK_PATH="$HOME/SDKs/MacOSX10.13.sdk"
    else
        SDK_PATH="$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo '/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk')"
    fi
fi
export SDK_PATH
