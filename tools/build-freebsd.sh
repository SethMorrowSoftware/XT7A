#!/bin/bash
# Builds the XT7-A engines and externals for FreeBSD x86_64, cross-compiled
# on Linux x86_64 with clang and lld.
#
# The same steps run on a developer's machine and in CI
# (.github/workflows/build-freebsd.yml):
#
#   1. make the FreeBSD 14.2 sysroot (tools/freebsd_sysroot.py)
#   2. fetch the prebuilt OpenSSL, Curl and ICU libraries (tools/prebuilts.py)
#   3. generate the makefiles with gyp, through config.sh
#   4. build them with make
#
# The engines and externals land in freebsd-x86_64-bin/; tools/package.py
# makes the IDE folder from them. The binaries run on FreeBSD 14 and later.
#
# Usage: tools/build-freebsd.sh [--debug] [--jobs N] [--skip-fetch] [targets...]
# With no targets, everything is built ("all").
#
# Packages needed on Debian or Ubuntu:
#   build-essential python3 perl bison flex pkg-config clang-18 lld-18 llvm-18
#   zstd xz-utils

set -eu

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

BUILDTYPE=Release
JOBS="$(nproc 2>/dev/null || echo 2)"
FETCH=1
TARGETS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --debug) BUILDTYPE=Debug; shift ;;
        --jobs) JOBS="$2"; shift 2 ;;
        --skip-fetch) FETCH=0; shift ;;
        -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *) TARGETS+=("$1"); shift ;;
    esac
done
[ ${#TARGETS[@]} -gt 0 ] || TARGETS=(all)

echo "== XT7-A FreeBSD build: x86_64 $BUILDTYPE, $JOBS jobs"

echo "== The FreeBSD sysroot"
python3 tools/freebsd_sysroot.py
SYSROOT="$ROOT/thirdparty/BSD/freebsd-sysroot"

if [ "$FETCH" = 1 ]; then
    echo "== Fetching prebuilt libraries"
    python3 tools/prebuilts.py fetch freebsd-x86_64
fi

# clang and lld for FreeBSD; the build's own helper programs are made for,
# and run on, this machine. lld, because FreeBSD's libc has versioned
# symbols (iconv@FBSD_1.3) that the GNU linker cannot resolve.
T=x86_64-unknown-freebsd14
export CC="${CC:-clang-18}" CXX="${CXX:-clang++-18}" LINK="${LINK:-clang++-18}"
export AR="${AR:-llvm-ar-18}" RANLIB="${RANLIB:-llvm-ranlib-18}"
export OBJCOPY="${OBJCOPY:-llvm-objcopy-18}" OBJDUMP="${OBJDUMP:-llvm-objdump-18}" STRIP="${STRIP:-llvm-strip-18}"
export CC_host="${CC_host:-gcc}" CXX_host="${CXX_host:-g++}" LINK_host="${LINK_host:-g++}" AR_host="${AR_host:-ar}"
export CFLAGS="--target=$T --sysroot=$SYSROOT -Wno-implicit-function-declaration -Wno-int-conversion"
export CXXFLAGS="--target=$T --sysroot=$SYSROOT"
export LDFLAGS="--target=$T --sysroot=$SYSROOT -L$SYSROOT/usr/local/lib -fuse-ld=lld-18"

echo "== Generating makefiles"
./config.sh --platform freebsd-x86_64

echo "== Building ${TARGETS[*]}"
make -C build-freebsd-x86_64/livecode BUILDTYPE="$BUILDTYPE" -j"$JOBS" "${TARGETS[@]}"

echo "== Done: freebsd-x86_64-bin"
ls -1 freebsd-x86_64-bin | sed 's/^/   /'
