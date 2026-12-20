#!/bin/bash
###############################################################################
# build-icu.sh
#
# Build ICU (International Components for Unicode) for i386 macOS (target: 10.6+)
# using Xcode 9.4 toolchain.
#
# ICU requires a "host" build (native arch) to produce tools (icupkg, pkgdata)
# which are then used to build the target arch. On a 64-bit Mac building for
# i386, we:
#   1. Build ICU for the host arch (x86_64) to get the tools
#   2. Build ICU for i386 using the host tools
#   3. Generate the minimal ICU data library
#
# Based on the original LiveCode build-icu.sh script.
###############################################################################
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/versions.sh"

# Paths
PROJECT_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BUILD_DIR="${PROJECT_ROOT}/_build/prebuilts/icu"
INSTALL_DIR="${BUILD_DIR}/install"
OUTPUT_DIR="${PROJECT_ROOT}/prebuilt/lib/mac"

# Toolchain
SDK_PATH="${SDK_PATH:-$(xcrun --sdk macosx --show-sdk-path 2>/dev/null || echo '/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk')}"
HOST_ARCH="$(uname -m)"  # x86_64 on most Macs
TARGET_ARCH="i386"

# ICU configuration
ICU_CONFIG="--disable-shared --enable-static --prefix=/ --with-data-packaging=static --disable-samples --disable-tests --disable-extras"
ICU_CFLAGS="-DU_USING_ICU_NAMESPACE=0 -DUNISTR_FROM_CHAR_EXPLICIT=explicit -DUNISTR_FROM_STRING_EXPLICIT=explicit -arch ${TARGET_ARCH} -isysroot ${SDK_PATH} -mmacosx-version-min=10.6"
HOST_CFLAGS="-arch ${HOST_ARCH} -isysroot ${SDK_PATH} -mmacosx-version-min=10.6"

echo "=== Building ICU ${ICU_VERSION} for i386 ==="
echo "  SDK: ${SDK_PATH}"
echo "  Host arch: ${HOST_ARCH} (for build tools)"
echo "  Target arch: ${TARGET_ARCH}"
echo ""

mkdir -p "${BUILD_DIR}"
mkdir -p "${INSTALL_DIR}"
mkdir -p "${OUTPUT_DIR}"

cd "${BUILD_DIR}"

# Download source
ICU_TGZ="icu-${ICU_VERSION}.tar.gz"
ICU_SRC="icu-${ICU_VERSION}"

if [ ! -d "${ICU_SRC}" ]; then
    if [ ! -f "${ICU_TGZ}" ]; then
        echo "Downloading ICU ${ICU_VERSION}..."
        curl -L -o "${ICU_TGZ}" "${ICU_URL}" || curl -L -o "${ICU_TGZ}" "${ICU_URL_FALLBACK}"
    fi
    echo "Unpacking..."
    tar xf "${ICU_TGZ}"
    mv icu "${ICU_SRC}"
fi

HOST_ICU_DIR="${BUILD_DIR}/icu-${ICU_VERSION}-mac-${HOST_ARCH}"

# ---------------------------------------------------------------------------
# Step 1: Build ICU for host arch (needed for icupkg and pkgdata tools)
# ---------------------------------------------------------------------------
if [ ! -d "${HOST_ICU_DIR}" ] || [ ! -f "${HOST_ICU_DIR}/bin/icupkg" ]; then
    echo "--- Building ICU for host (${HOST_ARCH}) ---"
    HOST_BUILD="${ICU_SRC}-mac-${HOST_ARCH}"
    HOST_LOG="${HOST_BUILD}.log"

    if [ ! -d "${HOST_BUILD}" ]; then
        mkdir "${HOST_BUILD}"
    fi

    cd "${HOST_BUILD}"

    export CC="clang ${HOST_CFLAGS}"
    export CXX="clang++ ${HOST_CFLAGS}"
    export CFLAGS="${HOST_CFLAGS}"
    export CXXFLAGS="${HOST_CFLAGS}"

    "../${ICU_SRC}/source/runConfigureICU" MacOSX ${ICU_CONFIG} --prefix=${BUILD_DIR}/${HOST_ICU_DIR} > "${HOST_LOG}" 2>&1

    make clean >> "${HOST_LOG}" 2>&1 || true
    make -j2 >> "${HOST_LOG}" 2>&1
    make DESTDIR="${BUILD_DIR}" install >> "${HOST_LOG}" 2>&1

    if [ $? -ne 0 ]; then
        echo "ERROR: Host ICU build failed. See ${HOST_LOG}"
        exit 1
    fi

    cd ..
    echo "Host ICU build complete: ${HOST_ICU_DIR}"
else
    echo "Found existing host ICU build at ${HOST_ICU_DIR}"
fi

# ---------------------------------------------------------------------------
# Step 2: Build ICU for target arch (i386)
# ---------------------------------------------------------------------------
echo ""
echo "--- Building ICU for target (${TARGET_ARCH}) ---"

TARGET_BUILD="${ICU_SRC}-mac-${TARGET_ARCH}"
TARGET_LOG="${TARGET_BUILD}.log"
TARGET_NAME="mac/${TARGET_ARCH}"

if [ ! -d "${TARGET_BUILD}" ]; then
    mkdir "${TARGET_BUILD}"
fi

cd "${TARGET_BUILD}"

export CC="clang ${ICU_CFLAGS}"
export CXX="clang++ ${ICU_CFLAGS}"
export CFLAGS="${ICU_CFLAGS}"
export CXXFLAGS="${ICU_CFLAGS}"

# For cross-compilation, point to host build tools
"../${ICU_SRC}/source/configure" ${ICU_CONFIG} \
    --prefix=/ \
    --host=i386-apple-darwin \
    --with-cross-build="${HOST_ICU_DIR}" \
    > "${TARGET_LOG}" 2>&1

make clean >> "${TARGET_LOG}" 2>&1 || true
make -j2 >> "${TARGET_LOG}" 2>&1
make DESTDIR="${INSTALL_DIR}/${TARGET_NAME}" install >> "${TARGET_LOG}" 2>&1

if [ $? -ne 0 ]; then
    echo "ERROR: Target ICU build failed. See ${TARGET_LOG}"
    exit 1
fi

cd ..

# ---------------------------------------------------------------------------
# Step 3: Generate minimal ICU data library
# ---------------------------------------------------------------------------
echo ""
echo "--- Generating minimal ICU data library ---"

ICU_DATA_DIR="${TARGET_BUILD}/custom-data"
mkdir -p "${ICU_DATA_DIR}"
cd "${ICU_DATA_DIR}"

# Try to download the minimal data file
if [ ! -f "icudt${ICU_VERSION_MAJOR}l.dat" ]; then
    echo "Downloading minimal ICU data..."
    curl -L -o "icudt${ICU_VERSION_MAJOR}l.dat" \
        "http://downloads.livecode.com/prebuilts/icudata/minimal/icudt${ICU_VERSION_MAJOR}l.dat" 2>/dev/null || true

    # If download failed, use the full data from the build
    if [ ! -s "icudt${ICU_VERSION_MAJOR}l.dat" ]; then
        echo "  Download failed, using full ICU data from build..."
        cp "${INSTALL_DIR}/${TARGET_NAME}/lib/icudt${ICU_VERSION_MAJOR}l.dat" "icudt${ICU_VERSION_MAJOR}l.dat" 2>/dev/null || \
        cp "${BUILD_DIR}/${TARGET_BUILD}/data/out/icudt${ICU_VERSION_MAJOR}l.dat" "icudt${ICU_VERSION_MAJOR}l.dat" 2>/dev/null || true
    fi
fi

# If we have the data file, try to generate minimal data
if [ -f "icudt${ICU_VERSION_MAJOR}l.dat" ] && [ -x "${HOST_ICU_DIR}/bin/icupkg" ]; then
    if [ ! -d "extracted" ]; then
        mkdir -p "extracted"
        "${HOST_ICU_DIR}/bin/icupkg" --list --outlist "icudt${ICU_VERSION_MAJOR}.lst" "icudt${ICU_VERSION_MAJOR}l.dat" 2>/dev/null || true
        "${HOST_ICU_DIR}/bin/icupkg" --extract "icudt${ICU_VERSION_MAJOR}.lst" --destdir "./extracted" "icudt${ICU_VERSION_MAJOR}l.dat" 2>/dev/null || true
    fi

    if [ ! -d "out-mac-${TARGET_ARCH}" ] && [ -f "icudt${ICU_VERSION_MAJOR}.lst" ]; then
        mkdir -p "temp"
        mkdir -p "out-mac-${TARGET_ARCH}"
        "${HOST_ICU_DIR}/bin/pkgdata" --bldopt "../../${TARGET_BUILD}/data/icupkg.inc" \
            --quiet --copyright --sourcedir "./extracted" --destdir "./out-mac-${TARGET_ARCH}" \
            --entrypoint icudt${ICU_VERSION_MAJOR} --tempdir "./temp" \
            --name "icudt${ICU_VERSION_MAJOR}l" --mode static --revision "${ICU_VERSION}" \
            --libname icudata "icudt${ICU_VERSION_MAJOR}.lst" 2>/dev/null || true

        if [ -f "out-mac-${TARGET_ARCH}/libicudata.a" ]; then
            rm -f "${INSTALL_DIR}/${TARGET_NAME}/lib/libicudata.a"
            cp "out-mac-${TARGET_ARCH}/libicudata.a" "${INSTALL_DIR}/${TARGET_NAME}/lib/libicudata.a"
        fi
    fi
fi

cd "${BUILD_DIR}"

# ---------------------------------------------------------------------------
# Step 4: Install libraries to prebuilt
# ---------------------------------------------------------------------------
echo ""
echo "--- Installing ICU libraries to ${OUTPUT_DIR} ---"

for L in data i18n io tu uc; do
    SRC_LIB="${INSTALL_DIR}/${TARGET_NAME}/lib/libicu${L}.a"
    if [ -f "${SRC_LIB}" ]; then
        cp "${SRC_LIB}" "${OUTPUT_DIR}/libicu${L}.a"
        echo "  libicu${L}.a: $(lipo -info "${OUTPUT_DIR}/libicu${L}.a" 2>&1 | sed 's/.*: //')"
    else
        echo "  WARNING: libicu${L}.a not found at ${SRC_LIB}"
    fi
done

# Copy headers if not present
if [ ! -d "${PROJECT_ROOT}/prebuilt/include/unicode" ]; then
    mkdir -p "${PROJECT_ROOT}/prebuilt/include"
    cp -r "${INSTALL_DIR}/${TARGET_NAME}/include/"* "${PROJECT_ROOT}/prebuilt/include/"

    # Fix Win32 link errors in headers
    if [ -f "${PROJECT_ROOT}/prebuilt/include/unicode/platform.h" ]; then
        sed -i "" -e 's/define U_IMPORT __declspec(dllimport)/define U_IMPORT/g' "${PROJECT_ROOT}/prebuilt/include/unicode/platform.h" 2>/dev/null || true
        sed -i "" -e 's/define U_EXPORT __declspec(dllexport)/define U_EXPORT/g' "${PROJECT_ROOT}/prebuilt/include/unicode/platform.h" 2>/dev/null || true
    fi
fi

echo ""
echo "ICU build complete."
