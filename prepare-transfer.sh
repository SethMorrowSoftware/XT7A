#!/bin/bash
###############################################################################
# prepare-transfer.sh
#
# Creates a clean copy of the LiveCode project suitable for transferring to
# a macOS 10.13 / Xcode 9.4 machine. Excludes build artifacts, caches,
# git history, and other unnecessary files to keep the archive small.
#
# Usage:
#   bash prepare-transfer.sh                    # Creates .tar.gz in _dist/
#   bash prepare-transfer.sh /path/to/output    # Creates .tar.gz at specified path
###############################################################################
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

OUTPUT_DIR="${1:-_dist}"
mkdir -p "$OUTPUT_DIR"

ARCHIVE_NAME="Livecode-Community-7.4.1-mac32-build"
ARCHIVE_PATH="${OUTPUT_DIR}/${ARCHIVE_NAME}.tar.gz"
STAGING_DIR="${OUTPUT_DIR}/${ARCHIVE_NAME}"

echo "=== Preparing project for transfer ==="
echo "  Source: $SCRIPT_DIR"
echo "  Output: $ARCHIVE_PATH"
echo ""

# Clean up any previous staging
rm -rf "$STAGING_DIR"
mkdir -p "$STAGING_DIR"

# Files/directories to exclude
EXCLUDES=(
    ".git"
    "_build"
    "_cache"
    "_dist"
    "_prebuilt_backup_*"
    "_src_backup_*"
    "build_errors.log"
    "msbuild.log"
    ".DS_Store"
)

# Create exclude args for rsync
EXCLUDE_ARGS=""
for pattern in "${EXCLUDES[@]}"; do
    EXCLUDE_ARGS="$EXCLUDE_ARGS --exclude=$pattern"
done

# Copy the project using rsync (preserves structure, excludes unwanted files)
echo "Copying project files..."
rsync -a $EXCLUDE_ARGS \
    --exclude="*.o" \
    --exclude="*.dia" \
    --exclude="*.d" \
    --exclude="*.log" \
    --exclude="_build_x64.bat" \
    --exclude="_show_final.ps1" \
    --exclude="_show_outputs.ps1" \
    --exclude="build-arm64.sh" \
    --exclude="build-debug.sh" \
    --exclude="build-linux-x64.sh" \
    --exclude="build-old-xcode.sh" \
    --exclude="build-prebuilt-linux-x86.sh" \
    --exclude="build-release.sh" \
    --exclude="build-standalones-linux.sh" \
    --exclude="build-standalones-mac.sh" \
    --exclude="build-standalones-win-OLD.sh" \
    --exclude="build-win-32-and-64.bat" \
    --exclude="build-win-x64.bat" \
    --exclude="build-win-x86/" \
    --exclude="temp-powerpc/" \
    --exclude="thirdparty/ARM-libraries-arm64/" \
    --exclude="thirdparty/ARM-libraries-Linux64/" \
    --exclude="thirdparty/Windows-libraries-x64/" \
    "$SCRIPT_DIR/" "$STAGING_DIR/"

# Clean up any .DS_Store files
find "$STAGING_DIR" -name ".DS_Store" -delete 2>/dev/null || true

echo "Staging directory size: $(du -sh "$STAGING_DIR" | cut -f1)"

# Create the archive
echo ""
echo "Creating archive..."
tar czf "$ARCHIVE_PATH" -C "$OUTPUT_DIR" "$ARCHIVE_NAME"

echo ""
echo "Archive size: $(du -h "$ARCHIVE_PATH" | cut -f1)"
echo ""

# Clean up staging
rm -rf "$STAGING_DIR"

echo "=== Archive ready ==="
echo "  Path: $ARCHIVE_PATH"
echo "  Size: $(du -h "$ARCHIVE_PATH" | cut -f1)"
echo ""
echo "To transfer to the Xcode 9.4 machine:"
echo "  1. Copy $ARCHIVE_PATH to the target machine"
echo "  2. Extract: tar xzf ${ARCHIVE_NAME}.tar.gz"
echo "  3. Run: cd ${ARCHIVE_NAME} && bash build-mac32.sh"
echo ""
echo "The build script will download OpenSSL, ICU, and curl source"
echo "automatically. An internet connection is required on the target machine."
