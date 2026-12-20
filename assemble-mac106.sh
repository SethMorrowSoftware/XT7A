#!/bin/bash
#
# assemble-mac106.sh - Assemble the 32-bit Intel macOS distribution for
# Snow Leopard on this machine's Desktop.
#
# Runs INSIDE the 10.6 VM. Mirrors the build-remote-linux32-guest.sh
# packaging flow:
#
#   skeleton : ~/Desktop/xt7a-741-x64   (pushed read-only by the host;
#                                         supplies Toolset, Documentation,
#                                         Plugins, Resources, Runtime and
#                                         all non-binary content)
#   binaries : _build/mac106/Release     (produced by build-mac106.sh —
#                                         our i386 engine, externals,
#                                         drivers and helper apps)
#
# Layout (matches the mac32 DMG layout):
#
#   xt7a-mac32/xt7a.app/Contents/Tools/<skeleton content>
#   xt7a-mac32/xt7a.app/Contents/MacOS/xt7a        <- built
#   .../Tools/Externals/*.bundle                      <- built
#   .../Tools/Runtime/Mac OS X/x86-32/...             <- built payloads
#
# Output:
#   ~/Desktop/xt7a-mac32/xt7a.app
#   ~/Desktop/xt7a-7_4_1-x32-MacIntel-106.dmg
#
set -e

step() { echo ""; echo "=== $* ==="; }

HOME_DIR="$HOME"
TREE="$HOME_DIR/Desktop/Livecode-Community-7.4.1"
# Hidden on the VM Desktop so the only visible artifacts are xt7a-mac32/
# and the DMG. Pushed read-only by package-remote-snowleopard.sh.
SKEL="$HOME_DIR/Desktop/.xt7a-741-x64-skel"
RELEASE="$TREE/_build/mac106/Release"
STAGING="$HOME_DIR/Desktop/xt7a-mac32"
APP="$STAGING/xt7a.app"
DMG="$HOME_DIR/Desktop/xt7a-7_4_1-x32-MacIntel-106.dmg"

[ -d "$SKEL" ]                       || { echo "ERROR: skeleton $SKEL missing (host push did not run?)"; exit 1; }
[ -d "$RELEASE/xt7a.app" ]          || { echo "ERROR: $RELEASE/xt7a.app missing — run build-mac106.sh first"; exit 1; }

cp_or_warn() {
    if [ -e "$1" ]; then
        cp -R "$1" "$2"
    else
        echo "  WARNING: $1 not built — keeping template copy of $(basename "$2")"
        [ "$3" = "required" ] && exit 1 || true
    fi
}

# ---------------------------------------------------------------------------
# 1. Fresh staging + the built app as the bundle base
# ---------------------------------------------------------------------------
step "STAGING $STAGING"
rm -rf "$STAGING"
mkdir -p "$STAGING"
# ditto preserves resource forks/attributes on 10.6 where plain cp -R can
# drop them (matters for the IDE's .rsrc support files).
ditto "$RELEASE/xt7a.app" "$APP"

TOOLS="$APP/Contents/Tools"
rm -rf "$TOOLS"
mkdir -p "$TOOLS"

# ---------------------------------------------------------------------------
# 2. Non-binary content from the x64 skeleton
# ---------------------------------------------------------------------------
step "TOOLS CONTENT FROM SKELETON"
for f in "about.txt" "buildversion" "Engine License.txt" "IDE License.txt" \
         "License Agreement.txt" "Open Source Licenses.txt" "Release Notes.pdf"; do
    [ -f "$SKEL/$f" ] && cp "$SKEL/$f" "$TOOLS/" || echo "  skip $f (absent in skeleton)"
done
for d in Toolset Documentation Plugins Resources; do
    cp_or_warn "$SKEL/$d" "$TOOLS/" required
done

# Tools symlink at bundle root (same as the mac32 build produces)
ln -sfn Contents/Tools "$APP/Tools"

# ---------------------------------------------------------------------------
# 3. Externals: mac .bundles from our build, Externals.txt + CEF skeleton
# ---------------------------------------------------------------------------
step "EXTERNALS"
mkdir -p "$TOOLS/Externals" "$TOOLS/Externals/Database Drivers"
[ -f "$SKEL/Externals/Externals.txt" ] && cp "$SKEL/Externals/Externals.txt" "$TOOLS/Externals/"

for s in revzip revxml revfont revspeech revvideograbber revdb revbrowser \
         revandroid reviphone; do
    cp_or_warn "$RELEASE/$s.bundle" "$TOOLS/Externals/"
done
for s in dbmysql dbodbc dbpostgresql dbsqlite; do
    cp_or_warn "$RELEASE/$s.bundle" "$TOOLS/Externals/Database Drivers/"
done

# CEF: framework + resources come from the tree's i386 prebuilt payload;
# the three helper apps are replaced with our 10.6-built versions.
if [ -d "$TREE/ide/Tools/Externals/CEF" ]; then
    ditto "$TREE/ide/Tools/Externals/CEF" "$TOOLS/Externals/CEF"
    for h in "revbrowser-cefprocess.app" "revbrowser-cefprocess EH.app" "revbrowser-cefprocess NP.app"; do
        [ -d "$RELEASE/$h" ] && { rm -rf "$TOOLS/Externals/CEF/$h"; ditto "$RELEASE/$h" "$TOOLS/Externals/CEF/$h"; }
    done
else
    echo "  WARNING: no CEF payload in tree — Externals/CEF omitted"
fi

# ---------------------------------------------------------------------------
# 4. Runtime: all-platform payload from skeleton, Mac x86-32 binaries ours
# ---------------------------------------------------------------------------
step "RUNTIME"
ditto "$SKEL/Runtime" "$TOOLS/Runtime"

RT="$TOOLS/Runtime/Mac OS X/x86-32"
if [ -d "$RT" ]; then
    cp_or_warn "$RELEASE/Standalone-Community.app/Contents/MacOS/Standalone-Community" \
               "$RT/Standalone.app/Contents/MacOS/Standalone-Community" required
    mkdir -p "$RT/Support"
    cp_or_warn "$RELEASE/revsecurity.dylib"     "$RT/Support/" required
    cp_or_warn "$RELEASE/revpdfprinter.bundle"  "$RT/Support/"
    for s in revzip revxml revfont revspeech revvideograbber revdb revbrowser; do
        cp_or_warn "$RELEASE/$s.bundle" "$RT/Externals/"
    done
    for s in dbmysql dbodbc dbpostgresql dbsqlite; do
        cp_or_warn "$RELEASE/$s.bundle" "$RT/Externals/Database Drivers/"
    done
    if [ -d "$RT/Externals/CEF" ]; then
        for h in "revbrowser-cefprocess.app" "revbrowser-cefprocess EH.app" "revbrowser-cefprocess NP.app"; do
            [ -d "$RELEASE/$h" ] && { rm -rf "$RT/Externals/CEF/$h"; ditto "$RELEASE/$h" "$RT/Externals/CEF/$h"; }
        done
    fi
else
    echo "  WARNING: skeleton has no Runtime/Mac OS X/x86-32 — standalone runtime not updated"
fi

chmod -R u+w "$APP" 2>/dev/null || true

# ---------------------------------------------------------------------------
# 5. Sanity: everything load-bearing must be i386
# ---------------------------------------------------------------------------
step "SANITY CHECK"
for b in "$APP/Contents/MacOS/xt7a" \
         "$RT/Standalone.app/Contents/MacOS/Standalone-Community" \
         "$APP/Contents/Tools/Externals/revxml.bundle/Contents/MacOS/revxml" \
         "$APP/Contents/Tools/Externals/Database Drivers/dbmysql.bundle/Contents/MacOS/dbmysql"; do
    [ -f "$b" ] && lipo -info "$b" | sed "s|$HOME_DIR/Desktop/||"
done

# ---------------------------------------------------------------------------
# 6. DMG
# ---------------------------------------------------------------------------
step "DMG"
rm -f "$DMG"
hdiutil create -volname "xt7a-mac32" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null 2>&1 \
    && echo "Created: $DMG ($(du -h "$DMG" | cut -f1))" \
    || echo "WARNING: hdiutil failed — app bundle still available at $APP"

echo ""
echo "=== ASSEMBLY COMPLETE ==="
echo "  App: $APP"
echo "  DMG: $DMG"
