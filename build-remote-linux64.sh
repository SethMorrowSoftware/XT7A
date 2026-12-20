#!/bin/bash
###############################################################################
# build-remote-linux64.sh - Build a 64-bit xt7a IDE inside the QEMU xUbuntu VM
#
# The VM runs xUbuntu 22.04 (glibc 2.35) on purpose so the binaries work on
# older Linux distros. Communication is via the bridge (fifo /tmp/xubuntu-cmd)
# plus the 9p 'shared' folder for files and progress.
#
# What it does:
#   1. Syncs this source tree to the guest (tar via shared/ on first run,
#      rsync --delete from the 9p source export afterwards)
#   2. Builds the engine (build-linux-x64.sh), the x64 standalone and all
#      Linux .so externals inside the VM
#   3. Assembles an xt7a-741-x64 folder in the guest from the local
#      ~/Desktop/xt7a-741-x64 (source of truth for Toolset/dictionary/etc.),
#      overlaid with the freshly built binaries
#   4. 7z's it back to ~/Desktop/xt7a-741-x64.7z
#
# Prerequisites: VM booted via QEMU_xubuntu/run-xubuntu.sh, bridge connected.
#
# Usage:
#   bash build-remote-linux64.sh              # auto-sync, release build
#   bash build-remote-linux64.sh debug        # debug build
#   bash build-remote-linux64.sh --no-sync    # build only, skip sync
#   bash build-remote-linux64.sh --full-sync  # force full tar re-push
###############################################################################

set -e

# --- Configuration ---------------------------------------------------------
QEMU_DIR="/home/user/Desktop/QEMU_xubuntu"
SHARED="$QEMU_DIR/shared"
LOCAL_TREE="/home/user/CascadeProjects/Livecode-Community-7.4.1"
RELEASE_SRC="/home/user/Desktop/xt7a-741-x64"
RELEASE_NAME="xt7a-741-x64"
DEST="/home/user/Desktop/${RELEASE_NAME}.7z"
GUEST_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/build-remote-linux64-guest.sh"

CMD_FIFO="/tmp/xubuntu-cmd"
OUT_FILE="/tmp/xubuntu-output"
STATUS="$SHARED/build-x64.status"
LOGFILE="$SHARED/build-x64.log"

EXCLUDES=(_build _cache .git .DS_Store)

# --- Args -------------------------------------------------------------------
BUILD="release"
SYNC="auto"
for arg in "$@"; do
    case "$arg" in
        debug)       BUILD="debug" ;;
        --no-sync)   SYNC="none" ;;
        --full-sync) SYNC="full" ;;
        *) echo "Unknown argument: $arg"; exit 2 ;;
    esac
done

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# --- Bridge helper ----------------------------------------------------------
# Send one command line to the guest; wait for its ---END--- marker; print
# output lines (the ---CMD:/---END--- wrapper lines are stripped so markers
# in the command text itself can't produce false matches).
gcmd() {
    local before out i
    before=$(wc -l < "$OUT_FILE" 2>/dev/null || echo 0)
    printf '%s\n' "$1" | timeout 10 tee "$CMD_FIFO" >/dev/null || return 1
    for i in $(seq 1 200); do
        if sed -n "$((before+1)),\$p" "$OUT_FILE" | grep -q '^---END---'; then
            sed -n "$((before+1)),\$p" "$OUT_FILE" | grep -v '^---'
            return 0
        fi
        sleep 0.3
    done
    return 1
}

# --- Step 0: bridge check ----------------------------------------------------
log "Checking VM bridge..."
STATUS_NOW=$(cat /tmp/xubuntu-status 2>/dev/null || true)
case "$STATUS_NOW" in
    connected*) ;;
    *) echo "ERROR: guest bridge not connected (status: '${STATUS_NOW:-none}')."
       echo "Boot the VM with $QEMU_DIR/run-xubuntu.sh first."
       exit 1 ;;
esac
RESP=$(gcmd 'echo BRIDGE-OK; uname -m; df -h / | tail -1')
echo "$RESP" | grep -q "BRIDGE-OK" || { echo "ERROR: bridge not answering:"; echo "$RESP"; exit 1; }
echo "$RESP" | grep -v "^---"

# Keep the host responsive while the guest burns CPU/IO
QPIDS=$(pgrep -f "qemu-system-x86_64.*xubuntu-disk" || true)
if [ -n "$QPIDS" ]; then
    renice -n 10 -p $QPIDS >/dev/null 2>&1 || true
    ionice -c3 -p $QPIDS >/dev/null 2>&1 || true
fi

AVAIL_GB=$(awk '/MemAvailable/ {printf "%d", $2/1048576}' /proc/meminfo)
if [ "$AVAIL_GB" -lt 9 ]; then
    echo "WARNING: only ${AVAIL_GB}G RAM available; the 8G guest may push this"
    echo "         machine into swap. Close other apps before building."
fi

# --- Step 1: stage payload in shared/ ---------------------------------------
log "Staging guest script + release template into shared/ ..."
cp "$GUEST_SCRIPT" "$SHARED/guest-build-x64.sh"
chmod +x "$SHARED/guest-build-x64.sh"

log "Packing $RELEASE_SRC -> shared/${RELEASE_NAME}.tar.gz"
tar czf "$SHARED/${RELEASE_NAME}.tar.gz" -C "$(dirname "$RELEASE_SRC")" "$RELEASE_NAME"

rm -f "$STATUS" "$LOGFILE" "$SHARED/${RELEASE_NAME}.7z"

# --- Step 2: decide sync mode ------------------------------------------------
if [ "$SYNC" = "auto" ]; then
    log "Probing guest for existing source tree..."
    RESP=$(gcmd '[ -d "$HOME/Desktop/Livecode-Community-7.4.1" ] && [ "$(find "$HOME/Desktop/Livecode-Community-7.4.1" | wc -l)" -gt 100000 ] && echo TREE-EXISTS || echo TREE-MISSING')
    if echo "$RESP" | grep -q "TREE-EXISTS"; then SYNC="rsync"; else SYNC="full"; fi
fi
log "Sync mode: $SYNC   Build type: $BUILD"

if [ "$SYNC" = "full" ]; then
    log "Creating source tarball shared/livecode-src.tar (one-time, ~7GB)..."
    TAR_ARGS=(-cf "$SHARED/livecode-src.tar" -C "$(dirname "$LOCAL_TREE")")
    for ex in "${EXCLUDES[@]}"; do TAR_ARGS+=(--exclude="$ex"); done
    nice -n 10 tar "${TAR_ARGS[@]}" "$(basename "$LOCAL_TREE")"
    log "Source tarball ready ($(du -h "$SHARED/livecode-src.tar" | cut -f1))."
fi

# --- Step 3: kick off the guest build (detached) ----------------------------
log "Launching guest build..."
RESP=$(gcmd 'mountpoint -q /mnt/shared || (echo 2097 | sudo -S mkdir -p /mnt/shared && echo 2097 | sudo -S mount -t 9p -o trans=virtio,version=9p2000.L shared /mnt/shared); nohup bash /mnt/shared/guest-build-x64.sh '"$SYNC $BUILD"' >/dev/null 2>&1 & echo KICKED')
echo "$RESP" | grep -q "KICKED" || { echo "ERROR: could not launch guest script:"; echo "$RESP"; exit 1; }
log "Guest build launched. Watching shared/build-x64.log ..."
echo "(Ctrl-C detaches from the log only - the guest keeps building.)"

# --- Step 4: stream the guest log until DONE/FAIL ---------------------------
OFF=0
RESULT="TIMEOUT"
while true; do
    if [ -f "$LOGFILE" ]; then
        SZ=$(stat -c%s "$LOGFILE" 2>/dev/null || echo 0)
        if [ "$SZ" -gt "$OFF" ]; then
            tail -c +$((OFF+1)) "$LOGFILE" | head -c $((SZ-OFF))
            OFF=$SZ
        fi
    fi
    ST=$(cat "$STATUS" 2>/dev/null || true)
    case "$ST" in
        DONE*|FAIL*) RESULT="$ST"; break ;;
    esac
    sleep 5
done
sleep 2
[ -f "$LOGFILE" ] && tail -c +$((OFF+1)) "$LOGFILE" 2>/dev/null

# --- Step 5: collect ---------------------------------------------------------
rm -f "$SHARED/livecode-src.tar" "$SHARED/${RELEASE_NAME}.tar.gz"

if [ "$RESULT" = "DONE" ]; then
    if [ -f "$SHARED/${RELEASE_NAME}.7z" ]; then
        cp -f "$SHARED/${RELEASE_NAME}.7z" "$DEST"
        log "SUCCESS: $DEST ($(du -h "$DEST" | cut -f1))"
        exit 0
    fi
    echo "ERROR: guest reported DONE but $SHARED/${RELEASE_NAME}.7z missing"
    exit 1
else
    echo "GUEST BUILD FAILED: $RESULT"
    echo "Full log: $LOGFILE"
    exit 1
fi
