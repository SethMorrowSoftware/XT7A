#!/bin/bash
# Builds the XT7-A engines and externals for macOS.
#
# The same steps run on a developer's Mac and in CI
# (.github/workflows/build-mac.yml):
#
#   1. fetch the prebuilt OpenSSL, Curl and ICU libraries (tools/prebuilts.py);
#      they are universal (x86_64 and arm64)
#   2. generate the Xcode project with gyp (Python 3), through config.sh
#   3. build it with xcodebuild
#
# The engines and externals land in _build/mac/<Configuration>/ and are
# copied to mac-bin/ at the top of the tree.
#
# Usage: tools/build-mac.sh [--arch "x86_64 arm64"] [--debug] [--jobs N]
#                           [--skip-fetch] [targets...]
# With no targets, LiveCode-all and binzip-copy (everything) are built.
#
# Needs Xcode (or its command line tools with a macOS SDK) and Python 3.

set -eu

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

ARCHS="x86_64 arm64"
CONFIGURATION=Release
JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
FETCH=1
TARGETS=()

while [ $# -gt 0 ]; do
    case "$1" in
        --arch) ARCHS="$2"; shift 2 ;;
        --debug) CONFIGURATION=Debug; shift ;;
        --jobs) JOBS="$2"; shift 2 ;;
        --skip-fetch) FETCH=0; shift ;;
        -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
        -*) echo "unknown option: $1" >&2; exit 2 ;;
        *) TARGETS+=("$1"); shift ;;
    esac
done
[ ${#TARGETS[@]} -gt 0 ] || TARGETS=(binzip-copy)

echo "== XT7-A macOS build: $ARCHS $CONFIGURATION, $JOBS jobs"
xcodebuild -version | sed -n 1p
echo "SDK: $(xcrun --sdk macosx --show-sdk-version)"

if [ "$FETCH" = 1 ]; then
    echo "== Fetching prebuilt libraries"
    python3 tools/prebuilts.py fetch mac
fi

echo "== Generating the Xcode project"
TARGET_ARCH="$ARCHS" ./config.sh --platform mac

mkdir -p _build
echo "== Building ${TARGETS[*]}"
TARGET_ARGS=()
for t in "${TARGETS[@]}"; do TARGET_ARGS+=(-target "$t"); done
# In CI, keep building the other targets after one fails, so a single run
# shows every error instead of the first one (a mac run takes a while).
if [ -n "${CI:-}" ]; then
    defaults write com.apple.dt.Xcode IDEBuildingContinueBuildingAfterErrors -bool YES || true
fi
xcodebuild -project build-mac/livecode/livecode.xcodeproj \
    -configuration "$CONFIGURATION" "${TARGET_ARGS[@]}" \
    -jobs "$JOBS" ARCHS="$ARCHS" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO \
    | tee _build/xcodebuild.log | grep -E "error:|\*\* BUILD|Undefined symbols" || true
status=${PIPESTATUS[0]}
if [ "$status" != 0 ]; then
    echo "xcodebuild failed ($status); the log is _build/xcodebuild.log" >&2
    exit "$status"
fi

echo "== Done: mac-bin"
ls -1 mac-bin | sed 's/^/   /'
