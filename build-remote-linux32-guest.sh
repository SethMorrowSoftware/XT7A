#!/bin/bash
###############################################################################
# guest-build-x32.sh - Runs INSIDE the QEMU xUbuntu guest
#
# Launched by build-remote-linux32.sh on the host via the bridge.
# Arguments:  $1 = sync mode (full|rsync|none)
#             $2 = build type (release|debug)
#
# 32-bit build on the x86_64 guest via gcc -m32 (multiarch i386 dev libs).
#
# Steps:
#   1. Ensure apt deps (multilib + i386 dev libs) + oxt-link32 wrapper
#   2. Sync the source tree (tar from /mnt/shared, or rsync from /mnt/livecode)
#   3. build-standalones-linux.sh x32 (config linux-x86 + standalone -m32)
#   4. make the development engine + all Linux externals as 32-bit
#   5. Assemble ~/Desktop/xt7a-741-x32 from the host-supplied x64 template,
#      overlaying the freshly built 32-bit binaries
#   6. 7z the folder back to /mnt/shared for the host to collect
###############################################################################

SHARED=/mnt/shared
LCSRC=/mnt/livecode
TREE="$HOME/Desktop/Livecode-Community-7.4.1"
RELEASE="xt7a-741-x32"
OUTDIR="_build/linux-x86/livecode/out"
STATUS_FILE="$SHARED/build-x32.status"
LOG_FILE="$SHARED/build-x32.log"
LOCAL_LOG="/tmp/build-x32.log"

SYNC="${1:-rsync}"
BUILDTYPE="${2:-release}"
case "$BUILDTYPE" in release) BUILDTYPE=Release ;; debug) BUILDTYPE=Debug ;; esac

sudo_s() { echo 2097 | sudo -S "$@"; }
status()  { echo "$1" > "$STATUS_FILE"; }
step()    { echo ""; echo "############################################################"; echo "### $1"; echo "############################################################"; }

status RUNNING
exec >>"$LOCAL_LOG" 2>&1
( while :; do cp "$LOCAL_LOG" "$LOG_FILE" 2>/dev/null; sleep 15; done ) &
COPIER_PID=$!
set -e
trap 'status "FAIL (line $LINENO)"; cp "$LOCAL_LOG" "$LOG_FILE" 2>/dev/null' ERR

step "guest-build-x32.sh started  sync=$SYNC build=$BUILDTYPE"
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
# 2. Dependencies - multilib toolchain + i386 dev libraries
# ---------------------------------------------------------------------------
step "DEPENDENCIES"
sudo_s dpkg --add-architecture i386

NEED=""
for p in p7zip-full rsync build-essential flex bison automake libtool \
         pkg-config python2 gettext \
         gcc-multilib g++-multilib libc6-dev-i386 \
         libx11-dev:i386 libxext-dev:i386 \
         libfontconfig-dev:i386 libfreetype-dev:i386 \
         libglib2.0-dev:i386 libpango1.0-dev:i386; do
    dpkg -l "$p" 2>/dev/null | grep -q "^ii" || NEED="$NEED $p"
done
if [ -n "$NEED" ]; then
    echo "Installing:$NEED"
    sudo_s apt-get update
    if ! sudo_s env DEBIAN_FRONTEND=noninteractive apt-get install -y $NEED; then
        # fontconfig/freetype dev package names differ on some releases
        RETRY=$(echo "$NEED" | sed 's/libfontconfig-dev:i386/libfontconfig1-dev:i386/; s/libfreetype-dev:i386/libfreetype6-dev:i386/')
        echo "Retrying with alternate names:$RETRY"
        sudo_s env DEBIAN_FRONTEND=noninteractive apt-get install -y $RETRY
    fi
else
    echo "All packages already installed."
fi
echo "--- 32-bit toolchain check ---"
gcc -m32 -print-multi-lib
echo 'int main(){return 0;}' | gcc -m32 -x c - -o /tmp/t32 && file /tmp/t32

# isoc23 shim: the x86 prebuilt ICU archives reference __isoc23_strtol /
# __isoc23_strtoul (glibc >= 2.38). On glibc 2.35 those are just strtol/strtoul.
cat > /tmp/isoc23-shim.c <<'EOF'
#include <stdlib.h>
long __isoc23_strtol(const char *nptr, char **endptr, int base)
{ return strtol(nptr, endptr, base); }
unsigned long __isoc23_strtoul(const char *nptr, char **endptr, int base)
{ return strtoul(nptr, endptr, base); }
EOF
gcc -m32 -O2 -fPIC -c /tmp/isoc23-shim.c -o /tmp/isoc23-shim.o
sudo_s install -m644 /tmp/isoc23-shim.o /usr/local/lib/isoc23-shim.o

# oxt-link32: 32-bit variant of the OpenSSL-stub link workaround (+ isoc23 shim)
cat > /tmp/oxt-link32 <<'EOF'
#!/bin/bash
SHIM=/usr/local/lib/isoc23-shim.o
for a in "$@"; do
    [ "$a" = "-shared" ] && exec g++ -m32 "$@" "$SHIM"
done
exec g++ -m32 "$@" "$SHIM" -Wl,--allow-multiple-definition -Wl,--start-group -lcustomcrypto -lcustomssl -Wl,--end-group
EOF
sudo_s install -m755 /tmp/oxt-link32 /usr/local/bin/oxt-link32

# Python 2 shim for gyp
mkdir -p "$HOME/pybin"
[ -e "$HOME/pybin/python" ] || ln -s /usr/bin/python2 "$HOME/pybin/python"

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
    [ -d "$TREE" ] || { echo "ERROR: no source tree and sync disabled"; exit 1; }
fi
echo "Tree entries: $(find "$TREE" | wc -l)"

# ---------------------------------------------------------------------------
# 4. 32-bit standalone (config linux-x86 + make standalone -m32)
#    build-standalones-linux.sh also patches fetch-libraries.sh and copies
#    the result into ide/Tools/Runtime/Linux/x86-32/
# ---------------------------------------------------------------------------
step "STANDALONE BUILD (build-standalones-linux.sh x32)"
cd "$TREE"
export PATH="$HOME/pybin:$PATH"
export CXX_STD=gnu++11
export LINK=/usr/local/bin/oxt-link32

# 'debug' builds both arches (no arch filter available) - x64 part is wasted
# but harmless; release builds use the x32 filter to save time.
if [ "$BUILDTYPE" = "Debug" ]; then
    bash build-standalones-linux.sh debug
else
    bash build-standalones-linux.sh x32
fi

# ---------------------------------------------------------------------------
# 5. Development engine + all Linux externals (32-bit)
# ---------------------------------------------------------------------------
step "ENGINE + EXTERNALS (-m32)"
OUT="$OUTDIR/$BUILDTYPE"
CC="gcc -m32" CXX="g++ -m32" LINK=/usr/local/bin/oxt-link32 \
make -C "_build/linux-x86/livecode" BUILDTYPE="$BUILDTYPE" -j"$(nproc)" -k \
    development standalone \
    external-revdb dbmysql dbsqlite dbodbc dbpostgresql \
    external-revxml external-revzip external-revandroid \
    external-revpdfprinter revsecurity

step "BUILD OUTPUTS"
FAIL=0
for f in xt7a standalone-community revsecurity.so revpdfprinter.so \
         revdb.so dbmysql.so dbsqlite.so dbodbc.so dbpostgresql.so \
         revxml.so revzip.so revandroid.so; do
    if [ -f "$OUT/$f" ]; then
        echo "  OK   $f  ($(du -h "$OUT/$f" | cut -f1))  $(file -b "$OUT/$f" | grep -o 'ELF 32-bit' || echo 'NOT-32BIT')"
    else
        echo "  MISSING  $f"
        case "$f" in xt7a|standalone-community|revsecurity.so|revpdfprinter.so) FAIL=1 ;; esac
    fi
done
[ "$FAIL" -eq 1 ] && { echo "Required build outputs missing"; exit 1; }

# Strip binaries for release builds
if [ "$BUILDTYPE" = "Release" ]; then
    for b in xt7a standalone-community; do
        [ -f "$OUT/$b" ] && ./tools/extract-debug-symbols.sh linux .debug "$OUT/$b" || true
    done
fi

# Mirror binaries into the tree's Runtime dir
RT="$TREE/ide/Tools/Runtime/Linux/x86-32"
cp "$OUT/standalone-community" "$RT/Standalone" 2>/dev/null || true
for s in revxml revdb revzip; do cp "$OUT/$s.so" "$RT/Externals/" 2>/dev/null || true; done
for s in dbmysql dbsqlite dbodbc dbpostgresql; do cp "$OUT/$s.so" "$RT/Externals/Database Drivers/" 2>/dev/null || true; done
for s in revpdfprinter revsecurity; do cp "$OUT/$s.so" "$RT/Support/" 2>/dev/null || true; done

# ---------------------------------------------------------------------------
# 6. Assemble the release folder from the x64 template
# ---------------------------------------------------------------------------
step "ASSEMBLING $RELEASE"
cd "$HOME/Desktop"
rm -rf "$RELEASE" xt7a-741-x64
tar xzf "$SHARED/xt7a-741-x64.tar.gz"
mv xt7a-741-x64 "$RELEASE"

cp_or_warn() {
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

# blur: swap the 64-bit external for the bundled 32-bit one
rm -f "$RELEASE/Externals/blur-x64.so"
if [ -f "$RELEASE/Externals/blur-x86.so.tar.gz" ]; then
    tar xzf "$RELEASE/Externals/blur-x86.so.tar.gz" -C "$RELEASE/Externals/"
    echo "  Extracted blur-x86.so"
fi
# mplayer-binary is x86_64 in the template - left in place but flagged
file "$RELEASE/Externals/mplayer-binary/mplayer" 2>/dev/null | grep -q "64-bit" && \
    echo "  NOTE: Externals/mplayer-binary is 64-bit - needs a 32-bit replacement"

cp_or_warn "$TREE/$OUT/standalone-community" "$RELEASE/Runtime/Linux/x86-32/Standalone" required
for s in revxml revdb revzip; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Runtime/Linux/x86-32/Externals/$s.so"
done
for s in dbmysql dbsqlite dbodbc dbpostgresql; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Runtime/Linux/x86-32/Externals/Database Drivers/$s.so"
done
for s in revpdfprinter revsecurity; do
    cp_or_warn "$TREE/$OUT/$s.so" "$RELEASE/Runtime/Linux/x86-32/Support/$s.so"
done

chmod +x "$RELEASE/xt7a" "$RELEASE/Runtime/Linux/x86-32/Standalone" 2>/dev/null || true

step "SANITY CHECK"
file "$RELEASE/xt7a" "$RELEASE/Runtime/Linux/x86-32/Standalone"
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
