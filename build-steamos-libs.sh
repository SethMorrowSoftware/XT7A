#!/bin/bash
#
# build-steamos-libs.sh - Bundle GTK2 libraries for SteamOS standalone runtimes
#
# This script copies the GTK2 stack and its dependencies into the
# Runtime/SteamOS/{x86-64,arm64}/lib/ directories so that standalones
# built for SteamOS are self-contained and do not require the user to
# install gtk2 separately.
#
# Usage:
#   ./build-steamos-libs.sh           # bundle x86-64 libs
#   ./build-steamos-libs.sh arm64     # bundle arm64 libs (requires arm64 sysroot)
#

set -e

SCRIPT_DIR="$(cd "$(dirname "${0}")" && pwd)"
RUNTIME_DIR="${SCRIPT_DIR}/ide/Tools/Runtime/SteamOS"

# Libraries to bundle (these are NOT present on base SteamOS 3.x)
BUNDLE_LIBS=(
    libgtk-x11-2.0.so.0
    libgdk-x11-2.0.so.0
    libatk-1.0.so.0
    libpangoxft-1.0.so.0
    libpangoft2-1.0.so.0
    libpangocairo-1.0.so.0
    libpango-1.0.so.0
    libgdk_pixbuf-2.0.so.0
    libcairo.so.2
    libXft.so.2
    libXinerama.so.1
    libXcursor.so.1
    libXv.so.1
    liblcms.so.1
    libesd.so.0
    libgnomevfs-2.so.0
    libgnome-2.so.0
    libgobject-2.0.so.0
    libglib-2.0.so.0
    libgmodule-2.0.so.0
    libgio-2.0.so.0
    libfontconfig.so.1
    libXfixes.so.3
    libXrender.so.1
    libXi.so.6
    libXext.so.6
    libX11.so.6
    libfreetype.so.6
    libpixman-1.so.0
    libffi.so.8
    libpcre.so.1
)

bundle_x86_64() {
    local LIB_SRC="/usr/lib/x86_64-linux-gnu"
    local DEST="${RUNTIME_DIR}/x86-64/lib"
    mkdir -p "${DEST}"

    echo "Bundling x86-64 GTK2 libraries for SteamOS..."
    local found=0
    local missing=0
    for lib in "${BUNDLE_LIBS[@]}"; do
        local src="${LIB_SRC}/${lib}"
        if [ -f "${src}" ]; then
            cp "${src}" "${DEST}/"
            found=$((found + 1))
        else
            # Try without the version suffix
            local base=$(echo "${lib}" | sed 's/\.so\..*//').so
            src="${LIB_SRC}/${base}"
            if [ -f "${src}" ]; then
                cp "${src}" "${DEST}/${lib}"
                found=$((found + 1))
            else
                echo "  WARNING: ${lib} not found (optional)"
                missing=$((missing + 1))
            fi
        fi
    done
    echo "  Bundled ${found} libraries (${missing} optional missing)"

    # Copy gdk-pixbuf loaders cache
    if [ -d "${LIB_SRC}/gdk-pixbuf-2.0/2.10.0/loaders" ]; then
        mkdir -p "${DEST}/gdk-pixbuf-2.0/2.10.0/loaders"
        cp "${LIB_SRC}/gdk-pixbuf-2.0/2.10.0/loaders/"*.so "${DEST}/gdk-pixbuf-2.0/2.10.0/loaders/" 2>/dev/null || true
        echo "  Copied gdk-pixbuf loaders"
    fi
}

bundle_arm64() {
    # For arm64, download packages from the Ubuntu ports archive
    local DEST="${RUNTIME_DIR}/arm64/lib"
    mkdir -p "${DEST}"

    # Check if libs are already bundled
    if [ -f "${DEST}/libgtk-x11-2.0.so.0" ]; then
        echo "arm64 GTK2 libraries already bundled."
        return 0
    fi

    echo "Downloading arm64 GTK2 libraries for SteamOS from Ubuntu ports archive..."
    local TMPDIR="/tmp/arm64-gtk2-extract"
    mkdir -p "${TMPDIR}"

    # Download and extract a package
    download_and_extract() {
        local pkg=$1
        local path=$2
        local url="http://ports.ubuntu.com/ubuntu-ports/pool/main/${path}"
        local deb=$(wget -q -O - "${url}/" 2>/dev/null | grep -o "${pkg}[^\"]*arm64.deb" | sort -V | tail -1)
        if [ -n "${deb}" ]; then
            wget -q "${url}/${deb}" -O "/tmp/${pkg}_arm64.deb" 2>&1
            if [ -s "/tmp/${pkg}_arm64.deb" ]; then
                dpkg-deb -x "/tmp/${pkg}_arm64.deb" "${TMPDIR}/" 2>/dev/null
                echo "  OK: ${deb}"
            else
                echo "  FAILED: ${pkg}"
            fi
        else
            echo "  NOT FOUND: ${pkg}"
        fi
    }

    # Download GTK2 and its dependencies
    download_and_extract "libgtk2.0-0" "g/gtk+2.0"
    download_and_extract "libatk1.0-0" "a/atk1.0"
    download_and_extract "libpango-1.0-0" "p/pango1.0"
    download_and_extract "libgdk-pixbuf2.0-0" "g/gdk-pixbuf"
    download_and_extract "libcairo2" "c/cairo"
    download_and_extract "libglib2.0-0" "g/glib2.0"
    download_and_extract "libxft2" "x/xft"
    download_and_extract "libxinerama1" "libx/libxinerama"
    download_and_extract "libxcursor1" "libx/libxcursor"
    download_and_extract "libxv1" "libx/libxv"
    download_and_extract "libxfixes3" "libx/libxfixes"
    download_and_extract "libxrender1" "libx/libxrender"
    download_and_extract "libxi6" "libx/libxi"
    download_and_extract "libxext6" "libx/libxext"
    download_and_extract "libx11-6" "libx/libx11"
    download_and_extract "libfreetype6" "f/freetype"
    download_and_extract "libpixman-1-0" "p/pixman"
    download_and_extract "libffi8" "libf/libffi"
    download_and_extract "libpcre3" "p/pcre3"
    download_and_extract "libfontconfig1" "f/fontconfig"
    download_and_extract "libxcb1" "libx/libxcb"

    # Copy the libraries to the destination
    echo "Copying arm64 libraries to ${DEST}..."
    find "${TMPDIR}" -name "*.so*" -path "*/aarch64-linux-gnu/*" -exec cp {} "${DEST}/" \; 2>/dev/null

    # Remove versioned files (keep only soname symlinks)
    find "${DEST}" -name "*.so.*.*.*" -type f -delete 2>/dev/null
    rm -f "${DEST}"/im-*.so "${DEST}"/libpixbufloader-*.so

    # Copy gdk-pixbuf loaders
    if [ -d "${TMPDIR}/usr/lib/aarch64-linux-gnu/gdk-pixbuf-2.0" ]; then
        mkdir -p "${DEST}/gdk-pixbuf-2.0/2.10.0/loaders"
        cp "${TMPDIR}/usr/lib/aarch64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders/"*.so \
           "${DEST}/gdk-pixbuf-2.0/2.10.0/loaders/" 2>/dev/null || true
        echo "  Copied gdk-pixbuf loaders"
    fi

    echo "  arm64 libraries bundled"
}

case "${1:-x86-64}" in
    x86-64|x64)
        bundle_x86_64
        ;;
    arm64|aarch64)
        bundle_arm64
        ;;
    all)
        bundle_x86_64
        bundle_arm64 || echo "WARNING: arm64 bundling skipped"
        ;;
    *)
        echo "Usage: $0 [x86-64|arm64|all]"
        exit 1
        ;;
esac

echo "Done. Libraries bundled into Runtime/SteamOS/*/lib/"
