#!/bin/bash
#
# bootstrap-sdk.sh — Validate and prepare the build environment for LiveCode prebuilts
#
# This script checks that the necessary tools and SDKs are available,
# and provides guidance for setting up a dual-machine build workflow.
#
# Usage:
#   ./prebuilt/bootstrap-sdk.sh              # Check current machine
#   ./prebuilt/bootstrap-sdk.sh --check      # Check only, no fixes
#   ./prebuilt/bootstrap-sdk.sh --info       # Print detailed environment info
#

set -e

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

info()  { echo -e "${BLUE}[INFO]${NC}  $1"; }
ok()    { echo -e "${GREEN}[OK]${NC}    $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $1"; }
err()   { echo -e "${RED}[ERROR]${NC} $1"; }

echo ""
echo "=== LiveCode Prebuilt SDK Bootstrap ==="
echo ""

# --- Detect OS ---
OS=$(uname -s)
case "${OS}" in
    Darwin) OS_NAME="macOS" ;;
    Linux)  OS_NAME="Linux" ;;
    *)      OS_NAME="${OS}" ;;
esac
info "Operating System: ${OS_NAME} ($(uname -m)"

# --- macOS-specific checks ---
if [ "${OS}" == "Darwin" ] ; then
    # macOS version
    MACOS_VERSION=$(sw_vers -productVersion 2>/dev/null || echo "unknown")
    MACOS_MAJOR=$(echo "${MACOS_VERSION}" | cut -d. -f1)
    info "macOS Version: ${MACOS_VERSION}"

    # Xcode version
    XCODE_VERSION=$(xcodebuild -version 2>/dev/null | head -1 | awk '{print $2}')
    XCODE_MAJOR=$(echo "${XCODE_VERSION}" | cut -d. -f1)
    if [ -z "${XCODE_VERSION}" ] ; then
        err "Xcode not found. Install Xcode from the App Store."
        exit 1
    fi
    info "Xcode Version: ${XCODE_VERSION}"

    # Xcode path
    XCODE_PATH=$(xcode-select -p 2>/dev/null)
    info "Xcode Path: ${XCODE_PATH}"

    # Available SDKs
    echo ""
    info "Available macOS SDKs:"
    SDKS=$(xcodebuild -showsdks 2>/dev/null | grep 'macosx' | sed 's/^[[:space:]]*//')
    if [ -z "${SDKS}" ] ; then
        warn "  No macOS SDKs found via xcodebuild"
        # Try looking in the SDKs directory
        if [ -d "${XCODE_PATH}/SDKs" ] ; then
            SDKS=$(ls -d "${XCODE_PATH}/SDKs/MacOSX"*.sdk 2>/dev/null)
            for s in ${SDKS} ; do
                echo "  $(basename ${s})"
            done
        else
            warn "  No SDKs directory found at ${XCODE_PATH}/SDKs"
        fi
    else
        echo "${SDKS}" | while read line ; do echo "  ${line}" ; done
    fi

    # Architecture capabilities
    echo ""
    info "Build Capabilities:"

    if [ -n "${XCODE_MAJOR}" ] && [ "${XCODE_MAJOR}" -ge 12 ] ; then
        warn "  i386 (32-bit): NOT available (Xcode ${XCODE_MAJOR} dropped i386 support)"
        warn "  → Use a macOS 10.14 (Mojave) machine with Xcode <=11 for i386 builds"
    else
        ok "  i386 (32-bit): Available"
    fi

    ok "  x86_64 (64-bit Intel): Available"

    if [ "${XCODE_MAJOR}" -ge 12 ] || [ "$(uname -m)" == "arm64" ] ; then
        ok "  arm64 (Apple Silicon): Available"
    else
        warn "  arm64 (Apple Silicon): May not be available (Xcode < 12)"
    fi

    # SDK version warnings
    echo ""
    HIGHEST_SDK=$(xcodebuild -showsdks 2>/dev/null | grep -o 'macosx[0-9]*\.[0-9]*' | sort -V | tail -1)
    HIGHEST_SDK_VER=$(echo "${HIGHEST_SDK}" | sed 's/macosx//')
    HIGHEST_SDK_MAJOR=$(echo "${HIGHEST_SDK_VER}" | cut -d. -f1)

    if [ -n "${HIGHEST_SDK_MAJOR}" ] && [ "${HIGHEST_SDK_MAJOR}" -ge 12 ] ; then
        warn "SDK ${HIGHEST_SDK_VER} is macOS 12+ (Monterey or later)"
        warn "  → i386 builds are NOT possible with this SDK"
        warn "  → Deployment target for x86_64 should be <= 10.14 for max compatibility"
        warn "  → Deployment target for arm64 must be >= 11.0"
    elif [ -n "${HIGHEST_SDK_MAJOR}" ] && [ "${HIGHEST_SDK_MAJOR}" -ge 10 ] ; then
        ok "SDK ${HIGHEST_SDK_VER} supports both 32-bit and 64-bit builds"
    fi

    # Check for required tools
    echo ""
    info "Required Tools:"
    for tool in clang clang++ make lipo ar ; do
        if [ -x "$(which ${tool} 2>/dev/null)" ] || [ -x "${XCODE_PATH}/usr/bin/${tool}" ] ; then
            ok "  ${tool}: found"
        else
            err "  ${tool}: NOT found"
        fi
    done

    # Check for curl (needed to download source)
    if [ -x "$(which curl 2>/dev/null)" ] ; then
        ok "  curl: found"
    else
        warn "  curl: not found (needed to download library sources)"
    fi
fi

# --- Linux-specific checks ---
if [ "${OS}" == "Linux" ] ; then
    info "Linux Distribution: $(cat /etc/os-release 2>/dev/null | grep PRETTY_NAME | cut -d= -f2 | tr -d '\"' || echo 'unknown')"

    # Check for required tools
    echo ""
    info "Required Tools:"
    for tool in gcc g++ make ar ; do
        if [ -x "$(which ${tool} 2>/dev/null)" ] ; then
            ok "  ${tool}: found"
        else
            err "  ${tool}: NOT found"
        fi
    done

    # Check for cross-compilers
    echo ""
    info "Cross-Compilation Toolchains:"
    for arch in arm-linux-gnueabihf aarch64-linux-gnu ; do
        if [ -x "$(which ${arch}-gcc 2>/dev/null)" ] ; then
            ok "  ${arch}: found"
        else
            warn "  ${arch}: not found (needed for ${arch} builds)"
        fi
    done

    # Architecture info
    echo ""
    info "Host Architecture: $(uname -m)"
    info "Available for build:"
    case $(uname -m) in
        x86_64)
            ok "  x86_64 (native)"
            ok "  i386 (via -m32, if multilib installed)"
            warn "  arm   (requires cross-compiler: apt install gcc-arm-linux-gnueabihf)"
            warn "  arm64 (requires cross-compiler: apt install gcc-aarch64-linux-gnu)"
            ;;
        i*86)
            ok "  i386 (native)"
            ok "  x86_64 (via -m64, if multilib installed)"
            warn "  arm   (requires cross-compiler)"
            warn "  arm64 (requires cross-compiler)"
            ;;
        armv6l|armv7l|arm)
            ok "  arm (native)"
            warn "  x86_64 (requires cross-compiler)"
            warn "  arm64 (requires cross-compiler: gcc-aarch64-linux-gnu)"
            ;;
        aarch64|arm64)
            ok "  arm64 (native)"
            warn "  x86_64 (requires cross-compiler)"
            warn "  arm   (requires cross-compiler: gcc-arm-linux-gnueabihf)"
            ;;
    esac
fi

# --- Check for prebuilt source versions ---
echo ""
info "Library Versions:"
if [ -f "${SCRIPT_DIR}/versions/openssl" ] ; then
    echo "  OpenSSL: $(cat ${SCRIPT_DIR}/versions/openssl)"
fi
if [ -f "${SCRIPT_DIR}/versions/curl" ] ; then
    echo "  Curl:    $(cat ${SCRIPT_DIR}/versions/curl)"
fi
if [ -f "${SCRIPT_DIR}/versions/icu" ] ; then
    echo "  ICU:     $(cat ${SCRIPT_DIR}/versions/icu)"
fi

# --- Dual-machine build guidance ---
echo ""
echo "=== Build Strategy ==="
if [ "${OS}" == "Darwin" ] ; then
    if [ -n "${XCODE_MAJOR}" ] && [ "${XCODE_MAJOR}" -ge 12 ] ; then
        info "This machine can build: x86_64 + arm64 (modern universal)"
        echo ""
        echo "  For a TRULY universal binary (i386 + x86_64 + arm64):"
        echo "  1. On the 10.14 (Mojave) machine:"
        echo "     ./prebuilt/build-libraries.sh mac"
        echo "     → Produces i386 + x86_64 libraries"
        echo ""
        echo "  2. On this machine (modern):"
        echo "     CUSTOM_ARCH=arm64 ./prebuilt/build-libraries.sh mac"
        echo "     → Produces arm64 libraries"
        echo ""
        echo "  3. Combine with lipo:"
        echo "     lipo -create build/install/mac/i386/libfoo.a \\"
        echo "                   build/install/mac/x86_64/libfoo.a \\"
        echo "                   build/install/mac/arm64/libfoo.a \\"
        echo "                   -output prebuilt/lib/mac/libfoo.a"
        echo ""
        echo "  Or build separately and combine the engine binaries:"
        echo "     lipo -create build-mac-legacy/LiveCode build-mac-modern/LiveCode \\"
        echo "                   -output LiveCode-universal"
    else
        ok "This machine can build: i386 + x86_64 (legacy universal)"
        echo ""
        echo "  For arm64, use a modern Mac (Xcode 12+) or build on this machine"
        echo "  if Xcode supports it, then combine with lipo."
    fi
fi

if [ "${OS}" == "Linux" ] ; then
    info "This machine can build for: $(uname -m) (native)"
    echo ""
    echo "  For cross-compilation:"
    echo "    ARM 32-bit:  sudo apt install gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf"
    echo "    ARM 64-bit:  sudo apt install gcc-aarch64-linux-gnu g++-aarch64-linux-gnu"
    echo ""
    echo "  Then build with:"
    echo "    ./prebuilt/build-libraries.sh linux-arm"
    echo "    ./prebuilt/build-libraries.sh linux-arm64"
fi

echo ""
ok "Bootstrap check complete."
echo ""
