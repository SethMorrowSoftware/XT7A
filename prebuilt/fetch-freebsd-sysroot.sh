#!/bin/bash
###############################################################################
# fetch-freebsd-sysroot.sh
#
# Downloads and sets up a FreeBSD 14.2 x86_64 sysroot for cross-compiling
# LiveCode Community 7.4.1 on a Linux host using clang-18.
#
# The sysroot is installed to:
#   thirdparty/BSD/freebsd-sysroot/
#
# It contains:
#   - FreeBSD 14.2 base system headers and C runtime (from base.txz)
#   - X11 libraries (libX11, libXext, libxcb, libXau, libXdmcp)
#   - X11 protocol headers (xorgproto)
#
# The X11/GTK headers used for compilation are already in:
#   thirdparty/headers/linux/include/
# (shared between Linux and FreeBSD builds since both use X11/GTK)
#
# Usage:
#   bash prebuilt/fetch-freebsd-sysroot.sh
#
# Requirements:
#   - wget
#   - zstd (for extracting FreeBSD .pkg files)
#   - tar
#
# Reproducible: all downloads are from official FreeBSD mirrors.
###############################################################################
set -eu

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
SYSROOT_DIR="${PROJECT_DIR}/thirdparty/BSD/freebsd-sysroot"
PKG_DIR="${SYSROOT_DIR}/packages"

# FreeBSD 14.2 release
FREEBSD_VERSION="14.2-RELEASE"
FREEBSD_ARCH="amd64"

# Mirrors (try in order)
MIRRORS=(
    "http://ftp6.us.freebsd.org/pub/FreeBSD-Archive/old-releases/${FREEBSD_ARCH}/${FREEBSD_VERSION}"
    "https://download.freebsd.org/releases/${FREEBSD_ARCH}/${FREEBSD_VERSION}"
)

# FreeBSD package repository
PKG_BASE="https://pkg.freebsd.org/FreeBSD:14:amd64/latest/All"

# Packages needed for X11 linking (runtime .so files for the linker)
# These are the minimal set needed to satisfy -lX11 -lXext
FREEBSD_PACKAGES=(
    "libXau-1.0.12~2\$38qmfkr7.pkg"
    "libXdmcp-1.1.5~2\$xfjyuzoq.pkg"
    "libxcb-1.17.0~2\$mrzeht3w.pkg"
    "libX11-1.8.13_1,1~2\$7e1p36f3.pkg"
    "libXext-1.3.7,1~2\$zgf1duy7.pkg"
    "xorgproto-2025.1~2\$991xbegw.pkg"
)

###############################################################################
# Helper functions
###############################################################################
download() {
    local url="$1"
    local output="$2"
    if [ -f "$output" ] && [ -s "$output" ]; then
        echo "  Already exists: $(basename "$output")"
        return 0
    fi
    echo "  Downloading: $(basename "$output")"
    wget -q "$url" -O "$output"
}

extract_pkg() {
    local pkg_file="$1"
    local dest="$2"
    echo "  Extracting: $(basename "$pkg_file")"
    # FreeBSD .pkg files are zstd-compressed tar archives
    local tar_file="${pkg_file%.pkg}.tar"
    zstd -d -f "$pkg_file" -o "$tar_file" 2>/dev/null
    tar -xf "$tar_file" -C "$dest" 2>/dev/null || true
    rm -f "$tar_file"
}

###############################################################################
# Main
###############################################################################
echo "=== FreeBSD Sysroot Setup ==="
echo "  Version: FreeBSD ${FREEBSD_VERSION}"
echo "  Target:  ${FREEBSD_ARCH}"
echo "  Dest:    ${SYSROOT_DIR}"
echo ""

# Create directories
mkdir -p "${SYSROOT_DIR}"
mkdir -p "${PKG_DIR}"

# ---------------------------------------------------------------------------
# Step 1: Download and extract FreeBSD base system
# ---------------------------------------------------------------------------
echo "--- Step 1: FreeBSD base system ---"
BASE_TXZ="${PKG_DIR}/base.txz"

# Try mirrors
for mirror in "${MIRRORS[@]}"; do
    if download "${mirror}/base.txz" "${BASE_TXZ}"; then
        if [ -s "${BASE_TXZ}" ]; then
            break
        fi
    fi
done

if [ ! -s "${BASE_TXZ}" ]; then
    echo "ERROR: Failed to download base.txz from any mirror"
    exit 1
fi

echo "  Extracting base system (this provides libc, crt objects, system headers)..."
tar -xf "${BASE_TXZ}" -C "${SYSROOT_DIR}" 2>/dev/null || true

# ---------------------------------------------------------------------------
# Step 2: Download and extract X11 packages
# ---------------------------------------------------------------------------
echo "--- Step 2: X11 libraries ---"
for pkg in "${FREEBSD_PACKAGES[@]}"; do
    pkg_path="${PKG_DIR}/$(basename "$pkg")"
    download "${PKG_BASE}/Hashed/${pkg}" "${pkg_path}"
    extract_pkg "${pkg_path}" "${SYSROOT_DIR}"
done

# ---------------------------------------------------------------------------
# Step 3: Clean up unnecessary files to reduce sysroot size
# ---------------------------------------------------------------------------
echo "--- Step 3: Cleaning up ---"
# Remove directories not needed for cross-compilation
for dir in boot dev etc media mnt net proc rescue root sbin sys tmp var; do
    rm -rf "${SYSROOT_DIR}/${dir}" 2>/dev/null || true
done

# Remove unnecessary binaries
rm -rf "${SYSROOT_DIR}/bin" 2>/dev/null || true
rm -rf "${SYSROOT_DIR}/libexec" 2>/dev/null || true

# Remove man pages and documentation
rm -rf "${SYSROOT_DIR}/usr/share/man" 2>/dev/null || true
rm -rf "${SYSROOT_DIR}/usr/share/doc" 2>/dev/null || true
rm -rf "${SYSROOT_DIR}/usr/share/examples" 2>/dev/null || true

# Remove the downloaded archives (keep only the extracted content)
rm -f "${PKG_DIR}/base.txz" 2>/dev/null || true
# Keep the .pkg files for reference/reproducibility

# ---------------------------------------------------------------------------
# Step 4: Verify
# ---------------------------------------------------------------------------
echo "--- Step 4: Verification ---"
echo "  Checking critical files..."

CHECKS=(
    "${SYSROOT_DIR}/usr/include/stdio.h"
    "${SYSROOT_DIR}/usr/lib/crt1.o"
    "${SYSROOT_DIR}/lib/libc.so.7"
    "${SYSROOT_DIR}/usr/local/lib/libX11.so"
    "${SYSROOT_DIR}/usr/local/lib/libXext.so"
)

all_ok=true
for check in "${CHECKS[@]}"; do
    if [ -e "$check" ]; then
        echo "  OK: $check"
    else
        echo "  MISSING: $check"
        all_ok=false
    fi
done

if $all_ok; then
    echo ""
    echo "=== FreeBSD sysroot ready ==="
    echo "  Location: ${SYSROOT_DIR}"
    echo ""
    echo "  Use with clang-18:"
    echo "    --target=x86_64-unknown-freebsd14 --sysroot=${SYSROOT_DIR}"
else
    echo ""
    echo "WARNING: Some files are missing. The build may fail."
    exit 1
fi
