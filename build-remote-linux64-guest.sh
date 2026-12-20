#!/bin/bash
###############################################################################
# guest-build-x64.sh - Runs INSIDE the QEMU xUbuntu guest
#
# Launched by build-remote-linux64.sh on the host via the bridge.
# Arguments:  $1 = sync mode (full|rsync|none)
#             $2 = build type (release|debug)
#
# Steps:
#   1. Ensure apt deps + oxt-link wrapper
#   2. Sync the source tree (tar from /mnt/shared, or rsync from /mnt/livecode)
#   3. build-linux-x64.sh  (development engine, xt7a)
#   4. make the standalone + all Linux externals (.so files)
#   5. Assemble ~/Desktop/xt7a-741-x64 from the host-supplied template,
#      overlaying the freshly built binaries
#   6. 7z the folder back to /mnt/shared for the host to collect
#
# Progress is written to /mnt/shared/build-x64.status (RUNNING/DONE/FAIL)
# and the full log to /mnt/shared/build-x64.log so the host can watch files
# instead of the bridge.
###############################################################################

SHARED=/mnt/shared
LCSRC=/mnt/livecode
TREE="$HOME/Desktop/Livecode-Community-7.4.1"
RELEASE="xt7a-741-x64"
OUTDIR="_build/linux-x86_64/livecode/out"
STATUS_FILE="$SHARED/build-x64.status"
LOG_FILE="$SHARED/build-x64.log"
LOCAL_LOG="/tmp/build-x64.log"

SYNC="${1:-rsync}"
BUILDTYPE="${2:-release}"
case "$BUILDTYPE" in release) BUILDTYPE=Release ;; debug) BUILDTYPE=Debug ;; esac

sudo_s() { echo 2097 | sudo -S "$@"; }
status()  { echo "$1" > "$STATUS_FILE"; }
step()    { echo ""; echo "############################################################"; echo "### $1"; echo "############################################################"; }

# Log locally; a background loop snapshots the log to the 9p share so the host
# can follow progress without per-line synchronous writes through the share.
status RUNNING
exec >>"$LOCAL_LOG" 2>&1
( while :; do cp "$LOCAL_LOG" "$LOG_FILE" 2>/dev/null; sleep 15; done ) &
COPIER_PID=$!
set -e
trap 'status "FAIL (line $LINENO)"; cp "$LOCAL_LOG" "$LOG_FILE" 2>/dev/null' ERR

step "guest-build-x64.sh started  sync=$SYNC build=$BUILDTYPE"
date
uname -a

# ---------------------------------------------------------------------------
# 1. Mounts
# ---------------------------------------------------------------------------
step "MOUNTS"
if ! mountpoint -q /mnt/shared; then
    sudo_s mkdir -p /mnt/shared
    sudo_s mount -t 9p -o trans=virtio,version=9p2000.L shared /mnt/shared
fi
if [ "$SYNC" = "rsync" ] && ! mountpoint -q /mnt/livecode; then
    sudo_s mkdir -p /mnt/livecode
    sudo_s mount -t 9p -o trans=virtio,version=9p2000.L,readonly livecode-src /mnt/livecode
fi
mount | grep 9p || true

# ---------------------------------------------------------------------------
# 2. Dependencies
# ---------------------------------------------------------------------------
step "DEPENDENCIES"
NEED=""
for p in p7zip-full rsync build-essential flex bison automake libtool \
         pkg-config python2 zlib1g-dev libpng-dev libtiff-dev libatk1.0-dev \
         libpango1.0-dev libcairo2-dev libffi-dev gettext libx11-dev \
         libxext-dev libxrender-dev libxft-dev libxinerama-dev libxv-dev \
         libxcursor-dev libfreetype-dev libpopt-dev liblcms2-dev libgtk2.0-dev; do
    dpkg -l "$p" 2>/dev/null | grep -q "^ii" || NEED="$NEED $p"
done
if [ -n "$NEED" ]; then
    echo "Installing:$NEED"
    sudo_s apt-get update
    sudo_s env DEBIAN_FRONTEND=noninteractive apt-get install -y $NEED
else
    echo "All packages already installed."
fi

# LINK wrapper: fixes the OpenSSL 1.0-stub vs 1.1-API link failure
sudo_s cp "$SHARED/oxt-link.sh" /usr/local/bin/oxt-link
sudo_s chmod +x /usr/local/bin/oxt-link

# Python 2 shim for gyp (bare 'python' must resolve to python2)
mkdir -p "$HOME/pybin"
if [ ! -e "$HOME/pybin/python" ]; then
    ln -s /usr/bin/python2 "$HOME/pybin/python"
fi

# ---------------------------------------------------------------------------
# 3. Source tree sync
# ---------------------------------------------------------------------------
step "SOURCE SYNC ($SYNC)"
mkdir -p "$HOME/Desktop"
if [ "$SYNC" = "full" ]; then
    rm -rf "$TREE"
    echo "Unpacking $SHARED/livecode-src.tar ..."
    tar xf "$SHARED/livecode-src.tar" -C "$HOME/Desktop"
elif [ "$SYNC" = "rsync" ]; then
    rsync -a --delete \
        --exclude=_build --exclude=_cache --exclude=.git --exclude=.DS_Store \
        "$LCSRC/" "$TREE/"
elif [ "$SYNC" = "none" ]; then
    echo "Skipping sync."
    if [ ! -d "$TREE" ]; then
        echo "ERROR: no source tree at $TREE and sync disabled"
        exit 1
    fi
fi
echo "Tree entries: $(find "$TREE" | wc -l)"

# ---------------------------------------------------------------------------
# 4. Engine build (development target -> xt7a)
# ---------------------------------------------------------------------------
step "ENGINE BUILD (build-linux-x64.sh)"
cd "$TREE"
export PATH="$HOME/pybin:$PATH"
export LINK=/usr/local/bin/oxt-link

bash build-linux-x64.sh "$BUILDTYPE"

# ---------------------------------------------------------------------------
# 5. Standalone + all Linux externals
# ---------------------------------------------------------------------------
step "STANDALONE + EXTERNALS"
OUT="$OUTDIR/$BUILDTYPE"
make -C "_build/linux-x86_64/livecode" BUILDTYPE="$BUILDTYPE" -j"$(nproc)" -k \
    standalone \
    external-revdb dbmysql dbsqlite dbodbc dbpostgresql \
    external-revxml external-revzip external-revandroid \
    external-revpdfprinter revsecurity

step "BUILD OUTPUTS"
FAIL=0
for f in xt7a standalone-community revsecurity.so revpdfprinter.so \
         revdb.so dbmysql.so dbsqlite.so dbodbc.so dbpostgresql.so \
         revxml.so revzip.so revandroid.so; do
    if [ -f "$OUT/$f" ]; then
        echo "  OK   $f  ($(du -h "$OUT/$f" | cut -f1))"
    else
        echo "  MISSING  $f"
        case "$f" in xt7a|standalone-community|revsecurity.so|revpdfprinter.so) FAIL=1 ;; esac
    fi
done
[ "$FAIL" -eq 1 ] && { echo "Required build outputs missing"; exit 1; }

# Strip the standalone (same tool as build-standalones-linux.sh)
if [ "$BUILDTYPE" = "Release" ] && [ -f "$OUT/standalone-community" ]; then
    ./tools/extract-debug-symbols.sh linux .debug "$OUT/standalone-community" || true
fi

# Mirror binaries into the tree's Runtime dir (keeps ide/ consistent)
RT="$TREE/ide/Tools/Runtime/Linux/x86-64"
cp "$OUT/standalone-community" "$RT/Standalone" 2>/dev/null || true
for s in revxml revdb revzip; do cp "$OUT/$s.so" "$RT/Externals/" 2>/dev/null || true; done
for s in dbmysql dbsqlite dbodbc dbpostgresql; do cp "$OUT/$s.so" "$RT/Externals/Database Drivers/" 2>/dev/null || true; done
for s in revpdfprinter revsecurity; do cp "$OUT/$s.so" "$RT/Support/" 2>/dev/null || true; done

# ---------------------------------------------------------------------------
# 6. Assemble the release folder
# ---------------------------------------------------------------------------
step "ASSEMBLING $RELEASE"
cd "$HOME/Desktop"
rm -rf "$RELEASE"
tar xzf "$SHARED/$RELEASE.tar.gz"

cp_or_warn() {  # cp_or_warn <src> <dst> [required]
    if [ -f "$1" ]; then
        cp -f "$1" "$2"
    else
        echo "  WARNING: $1 not built - keeping template copy of $(basename "$2")"
        [ "$3" = "required" ] && exit 1 || true
    fi
}

cp_or_warn "$TREE/$OUT/xt7a"                "$RELEASE/xt7a"             required
cp_or_warn "$TREE/$OUT/revpdfprinter.so"     "$RELEASE/revpdfprinter.so"  required
cp_or_warn "$TREE/$OUT/revsecurity.so"       "$RELEASE/revsecurity.so"    required
for s in revxml revdb revzip revandroid; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Externals/$s.so"
done
for s in dbmysql dbsqlite dbodbc dbpostgresql; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Externals/Database Drivers/$s.so"
done

cp_or_warn "$TREE/$OUT/standalone-community" "$RELEASE/Runtime/Linux/x86-64/Standalone" required
for s in revxml revdb revzip; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Runtime/Linux/x86-64/Externals/$s.so"
done
for s in dbmysql dbsqlite dbodbc dbpostgresql; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Runtime/Linux/x86-64/Externals/Database Drivers/$s.so"
done
for s in revpdfprinter revsecurity; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Runtime/Linux/x86-64/Support/$s.so"
done

chmod +x "$RELEASE/xt7a" "$RELEASE/Runtime/Linux/x86-64/Standalone" 2>/dev/null || true

step "SANITY CHECK"
file "$RELEASE/xt7a" "$RELEASE/Runtime/Linux/x86-64/Standalone"
MISSING_LIBS=$(ldd "$RELEASE/xt7a" 2>/dev/null | grep "not found" || true)
[ -n "$MISSING_LIBS" ] && echo "WARNING unresolved libs:\n$MISSING_LIBS"
echo "glibc requirement:"; objdump -T "$RELEASE/xt7a" 2>/dev/null | grep -oE 'GLIBC_[0-9.]+' | sort -uV | tail -3

# ---------------------------------------------------------------------------
# 7. 7z back to the host
# ---------------------------------------------------------------------------
step "PACKAGING"
rm -f "$SHARED/$RELEASE.7z"
7z a -mx=5 "$SHARED/$RELEASE.7z" "$RELEASE" >/dev/null
ls -lh "$SHARED/$RELEASE.7z"

status DONE
cp "$LOCAL_LOG" "$LOG_FILE" 2>/dev/null
kill "$COPIER_PID" 2>/dev/null || true
step "ALL DONE"
