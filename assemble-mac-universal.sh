#!/bin/bash
#
# assemble-mac-universal.sh - Merge the x86_64 and arm64 builds into the
# universal macOS distribution: lipo every Mach-O, lay out xt7a.app the
# way tools/package.py does, ad-hoc codesign, and write a DMG on the
# user's Desktop.
#
# Inputs (build first):
#   _build/mac-x86_64/Release   x86_64 build (10.9 deployment target —
#                               produced on the Intel machine)
#   _build/mac-arm64/Release    arm64 build (this machine's build)
#
# Output:
#   mac-bin/                    merged universal engine+external set
#   XT7-A-mac/xt7a.app          the packaged IDE
#   ~/Desktop/XT7A-Mac-intel.dmg / XT7A-Mac-ARM.dmg   per-arch release DMGs
#   ~/Desktop/XT7-A-<version>-universal.dmg         (only with UNIVERSAL_DMG=1)
#
# Usage:
#   bash assemble-mac-universal.sh
#
# Override the defaults with:
#   X64_RELEASE=... ARM_RELEASE=... DMG_DIR=... bash assemble-mac-universal.sh
#
# Release notes:
#   - The version comes from the "version" file (BUILD_*_VERSION). Bump
#     BUILD_POINT_VERSION + BUILD_REVISION for the next release (7.4.4).
#   - Releases ship the two per-arch DMGs; the combined universal DMG is
#     opt-in (UNIVERSAL_DMG=1) and off by default.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

X64_RELEASE="${X64_RELEASE:-$SCRIPT_DIR/_build/mac-x86_64/Release}"
ARM_RELEASE="${ARM_RELEASE:-$SCRIPT_DIR/_build/mac-arm64/Release}"
BIN_DIR="$SCRIPT_DIR/mac-bin"
PKG_DIR="$SCRIPT_DIR/XT7-A-mac"
DMG_DIR="${DMG_DIR:-$HOME/Desktop}"

step() { echo ""; echo "=== $* ==="; }

# ---------------------------------------------------------------------------
# 1. Sanity: both halves present
# ---------------------------------------------------------------------------
step "CHECKING BUILD HALVES"
[ -d "$X64_RELEASE" ] || { echo "ERROR: $X64_RELEASE missing"; exit 1; }
[ -d "$ARM_RELEASE" ] || { echo "ERROR: $ARM_RELEASE missing"; exit 1; }
echo "  x86_64: $X64_RELEASE"
echo "  arm64:  $ARM_RELEASE"

# ---------------------------------------------------------------------------
# 2. Merge into mac-bin/: copy the x86_64 artifact, lipo its Mach-O(s)
# ---------------------------------------------------------------------------
# merge_one <name> : copies $X64_RELEASE/<name> into mac-bin and replaces
# every Mach-O inside with the fat of the same file from both trees.
# Only the inner binary of a bundle differs between arch builds; the rest
# of the bundle contents are identical.
step "MERGING x86_64 + arm64 -> mac-bin"

rm -rf "$BIN_DIR"
mkdir -p "$BIN_DIR"

fat_file() {
    # fat_file <x64-path> <arm-path> <out-path>
    if file "$1" | grep -q "Mach-O"; then
        if file "$2" | grep -q "Mach-O"; then
            if ! t_lipo_err=$(lipo -create "$1" "$2" -output "$3" 2>&1); then
                echo "  WARNING: can't lipo $(basename "$1") — keeping x86_64 (lipo: $t_lipo_err)"
                cp "$1" "$3"
            fi
        else
            echo "  WARNING: no arm64 counterpart for $(basename "$1") — keeping x86_64"
            cp "$1" "$3"
        fi
    else
        cp "$1" "$3"
    fi
}

merge_one() {
    local name="$1"
    local src="$X64_RELEASE/$name"
    [ -e "$src" ] || { echo "  SKIP: $name (not in x86_64 build)"; return; }
    if [ -d "$src" ]; then
        # bundle (.app/.bundle): base the copy on whichever side is a
        # complete bundle — the x86_64 externals are the old plist-less
        # format, the arm64 ones carry Info.plist so codesign can seal them
        local base="$src"
        [ -f "$ARM_RELEASE/$name/Contents/Info.plist" ] && base="$ARM_RELEASE/$name"
        cp -R "$base" "$BIN_DIR/$name"
        (cd "$base" && find . -type f) | while read -r rel; do
            if file "$base/$rel" | grep -q "Mach-O"; then
                local other="$([ "$base" = "$src" ] && echo "$ARM_RELEASE" || echo "$X64_RELEASE")/$name/$rel"
                [ -f "$other" ] && fat_file "$base/$rel" "$other" "$BIN_DIR/$name/$rel"
            fi
        done
    else
        fat_file "$src" "$ARM_RELEASE/$name" "$BIN_DIR/$name"
    fi
    echo "  merged: $name"
}

for f in \
    xt7a.app \
    Standalone-Community.app \
    Installer.app \
    server-community \
    revsecurity.dylib \
    revdb.bundle revxml.bundle revzip.bundle revpdfprinter.bundle \
    dbsqlite.bundle dbmysql.bundle dbodbc.bundle dbpostgresql.bundle \
    revbrowser.bundle revfont.bundle revspeech.bundle ; do
    merge_one "$f"
done
# revandroid/reviphone are x86_64-only plist-less mobile helpers — they would
# break the bundle seal and can't load natively on arm64, so they stay out.

# The merged xt7a.app carries a stale snapshot of ide/Tools from whichever
# half was the copy base; package.py installs a fresh one, but the old
# Runtime skeleton inside it collides with copytree. Drop it, along with any
# stale signatures (everything is re-signed below anyway).
rm -rf "$BIN_DIR/xt7a.app/Contents/Tools"
find "$BIN_DIR" -type d -name "_CodeSignature" -exec rm -rf {} + 2>/dev/null || true

# ---------------------------------------------------------------------------
# 3. Package -> XT7-A-mac/xt7a.app
# ---------------------------------------------------------------------------
# ide/Tools/Runtime holds payload skeletons (Standalone.app, externals)
# from earlier work — package.py drops the fresh build on top of them and
# copytree() refuses to overwrite a directory. Move every .app/.bundle the
# packager writes aside (except the CEF helpers it leaves alone), restore
# afterwards.
step "PACKAGING XT7-A-mac/xt7a.app"
SKEL_TMP="$(mktemp -d /tmp/xt7a-skel.XXXXXX)"
SKEL_MANIFEST="$SKEL_TMP/moved.txt"
: > "$SKEL_MANIFEST"
for rt in "x86-64" "arm64"; do
    base="ide/Tools/Runtime/Mac OS X/$rt"
    [ -d "$base" ] || continue
    (cd "$base" && find . -type d \( -name "*.app" -o -name "*.bundle" \) \
        -not -path "./Externals/CEF/*" -prune) | while read -r rel; do
        mkdir -p "$SKEL_TMP/$rt/$(dirname "$rel")"
        mv "$base/$rel" "$SKEL_TMP/$rt/$rel"
        echo "$rt/$rel" >> "$SKEL_MANIFEST"
    done
done
restore_skels() {
    while IFS= read -r rel; do
        [ -n "$rel" ] || continue
        mv "$SKEL_TMP/$rel" "ide/Tools/Runtime/Mac OS X/$rel"
    done < "$SKEL_MANIFEST"
    rm -rf "$SKEL_TMP"
}
trap restore_skels EXIT
python3 tools/package.py mac-bin
restore_skels
trap - EXIT

APP="$PKG_DIR/xt7a.app"

# ---------------------------------------------------------------------------
# 4. Arch report
# ---------------------------------------------------------------------------
step "ARCH REPORT"
find "$APP" -type f | while read -r f; do
    if file "$f" | grep -q "Mach-O"; then
        echo "  $(lipo -info "$f" 2>/dev/null | sed "s|$PKG_DIR/||")"
    fi
done | sort

# ---------------------------------------------------------------------------
# 5. Ad-hoc codesign
# ---------------------------------------------------------------------------
# sign_app <path-to-.app> : ad-hoc signs every Mach-O file individually
# (file-level signing also covers the loadable externals inside their
# .bundles), then the nested .app bundles, then the app itself. Legacy
# skeleton payload (PowerPC/i386/CEF) can't be signed and only produces
# NOTEs.
sign_app() {
    local app="$1"
    while IFS= read -r f; do
        if file "$f" | grep -q "Mach-O"; then
            codesign --force --sign - "$f" 2>/dev/null || \
                echo "  NOTE: could not sign ${f#$app/}"
        fi
    done <<EOF
$(find "$app" -type f)
EOF
    while IFS= read -r bundle; do
        codesign --force --sign - "$bundle" 2>/dev/null || \
            echo "  NOTE: could not sign bundle ${bundle#$app/}"
    done <<EOF
$(find "$app" -name "*.app" -type d | sort -r)
EOF
    codesign --force --sign - "$app"
    codesign --verify "$app" && echo "  signature verifies"
}

step "AD-HOC CODESIGN"
sign_app "$APP"

# ---------------------------------------------------------------------------
# 6. Universal DMG on the user's Desktop (opt-in — releases ship per-arch)
# ---------------------------------------------------------------------------
DMG=""
if [ "${UNIVERSAL_DMG:-0}" = "1" ]; then
    step "DMG"
    VERSION="$(sed -n 's/.*= *//p' version 2>/dev/null | head -1 | tr -d ' \n')"
    [ -n "$VERSION" ] || VERSION="universal"
    DMG="$DMG_DIR/XT7-A-${VERSION}-universal.dmg"
    rm -f "$DMG"
    hdiutil create -volname "XT7-A" -srcfolder "$PKG_DIR" -ov -format UDZO "$DMG" >/dev/null
    echo "  DMG: $DMG ($(du -h "$DMG" | cut -f1))"
fi

# ---------------------------------------------------------------------------
# 7. Per-architecture DMGs for release downloads
# ---------------------------------------------------------------------------
# These are the release artifacts: lipo-thinned single-arch copies of the
# packaged app, re-signed, one DMG per arch on the Desktop.
step "PER-ARCH DMGs"
for arch in x86_64 arm64; do
    [ "$arch" = "x86_64" ] && label="intel" || label="ARM"
    thin_root="$(mktemp -d /tmp/xt7a-thin.XXXXXX)"
    cp -R "$APP" "$thin_root/"
    thin_app="$thin_root/xt7a.app"
    # thin every Mach-O that contains this arch; anything that doesn't
    # (legacy ppc/i386 skeletons, iOS payloads) is left as-is
    find "$thin_app" -type f | while read -r f; do
        if file "$f" | grep -q "Mach-O"; then
            lipo -thin "$arch" "$f" -output "$f" 2>/dev/null || true
        fi
    done
    find "$thin_app" -type d -name "_CodeSignature" -exec rm -rf {} + 2>/dev/null || true
    sign_app "$thin_app"
    thin_dmg="$DMG_DIR/XT7A-Mac-$label.dmg"
    rm -f "$thin_dmg"
    hdiutil create -volname "XT7-A" -srcfolder "$thin_app" -ov -format UDZO "$thin_dmg" >/dev/null
    rm -rf "$thin_root"
    echo "  DMG: $thin_dmg ($(du -h "$thin_dmg" | cut -f1))"
done

echo ""
echo "=== ASSEMBLY COMPLETE ==="
echo "  App: $APP"
[ -n "$DMG" ] && echo "  DMG (universal): $DMG"
echo "  DMG (intel):     $DMG_DIR/XT7A-Mac-intel.dmg"
echo "  DMG (ARM):       $DMG_DIR/XT7A-Mac-ARM.dmg"
