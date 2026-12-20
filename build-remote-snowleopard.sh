#!/bin/bash
#
# build-remote-snowleopard.sh - Sync this Linux tree to the Snow Leopard
# QEMU VM (Mac OS X 10.6.8 / Xcode 3.2 / GCC 4.2, reachable via the
# 'sl-vm' ssh alias: 127.0.0.1:2222) and run build-mac106.sh there
# remotely — the "canary" build for a 10.6-compatible 32-bit xt7a.
#
# This machine is the source of truth. Changes are pushed one-way:
#   Linux -> VM. Files are only ever modified/deleted ON THE VM.
# Fixes found by the canary are made HERE and pushed out on the next sync.
#
# VM setup (one-time):
#   1. Boot with: bash ~/Desktop/QEMU_snowleopard/launch-ssh.command
#   2. In the guest: System Preferences > Sharing > Remote Login ON
#   3. Security > Firewall OFF (sshd is otherwise unreachable via NAT)
#
# Output (in the VM): _build/mac106/Release/xt7a.app
# Build log pulled back to: /tmp/build-mac106.log
#
# Usage:
#   bash build-remote-snowleopard.sh              # sync + release build + package DMG
#   bash build-remote-snowleopard.sh debug        # sync + debug build
#   bash build-remote-snowleopard.sh --no-sync    # build only, skip sync
#   bash build-remote-snowleopard.sh --no-package # build only, skip DMG packaging
#   bash build-remote-snowleopard.sh --list       # list xcodebuild targets
#
# After a successful build the packaging step runs automatically:
# the /home/user/Desktop/xt7a-741-x64 distribution is re-synced to the VM
# (incremental — every change on this machine flows through), merged with
# the i386 binaries into xt7a-mac32/xt7a.app, and the DMG is pulled back
# to ~/Desktop as xt7a-7_4_1-x32-MacIntel-106.dmg.

set -e

MAC_HOST="sl-vm"                                   # ssh alias in ~/.ssh/config.d
LOCAL_TREE="/home/user/CascadeProjects/Livecode-Community-7.4.1"
REMOTE_TREE="Desktop/Livecode-Community-7.4.1"     # relative to ~
REMOTE_SCRIPT="build-mac106.sh"
LOGFILE="/tmp/build-mac106.log"

# _build/_cache are VM build state — preserved between runs.
# prebuilt/lib/mac holds x86_64+arm64 libraries here — the SL build must
# produce its own i386 set, so don't overwrite it with these.
EXCLUDES=(_build _cache .git .DS_Store \
    prebuilt/lib/mac \
    "ide/Tools/Runtime/iOS" \
    "ide/Tools/Runtime/Mac OS X/arm64" \
    "ide/Tools/Runtime/Mac OS X/x86-64")

SSH="ssh $MAC_HOST -o BatchMode=yes"

BUILD_MODE="release"
DO_SYNC=1
DO_PACKAGE=1
REMOTE_ARG=""
for arg in "$@"; do
    case "$arg" in
        debug)             BUILD_MODE="debug"; REMOTE_ARG="debug" ;;
        --no-sync)         DO_SYNC=0 ;;
        --no-package)      DO_PACKAGE=0 ;;
        --list|-l)         REMOTE_ARG="--list" ;;
        *) echo "Unknown argument: $arg"; exit 2 ;;
    esac
done

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# --- Step 0: connectivity ----------------------------------------------------
# QEMU's user-net forward occasionally stalls on banner; retry a few times.
SSH_UP=0
for i in 1 2 3 4 5; do
    if $SSH 'echo SSH-OK' 2>/dev/null | grep -q SSH-OK; then SSH_UP=1; break; fi
    log "ssh attempt $i failed — retrying in 10s..."; sleep 10
done
if [ "$SSH_UP" -eq 0 ]; then
    log "Cannot reach sl-vm. Is the VM booted via launch-ssh.command,"
    log "Remote Login enabled, and Firewall off?"
    exit 1
fi

# --- Step 1: Sync Linux -> VM (deletions happen only on the VM) --------------
if [ "$DO_SYNC" -eq 1 ]; then
    log "Syncing $LOCAL_TREE -> $MAC_HOST:$REMOTE_TREE"
    RSYNC_ARGS=(-a --delete --stats -e "ssh -o BatchMode=yes")
    for ex in "${EXCLUDES[@]}"; do
        RSYNC_ARGS+=(--exclude="$ex")
    done
    rsync "${RSYNC_ARGS[@]}" "$LOCAL_TREE/" "$MAC_HOST:$REMOTE_TREE/" | tail -15
    log "Sync complete."
else
    log "Skipping sync (--no-sync)."
fi

# --- Step 1.5: Seed source tarballs for prebuilt builds ----------------------
# The guest's curl 7.19.7/OpenSSL 0.9.8 cannot negotiate TLS 1.2, so
# build-mac106-prebuilts.sh cannot download OpenSSL/ICU/curl sources.
# Keep the tarballs in thirdparty/intel-x32-mac/sources/ and push them into
# the guest's expected _build dirs (_build is excluded from the sync).
SEED_DIR="$LOCAL_TREE/thirdparty/intel-x32-mac/sources"
if [ -d "$SEED_DIR" ]; then
    log "Seeding prebuilt source tarballs into guest _build dirs"
    $SSH "mkdir -p '$REMOTE_TREE/_build/prebuilts/openssl' '$REMOTE_TREE/_build/prebuilts/icu' '$REMOTE_TREE/_build/prebuilts/curl'"
    for pair in "openssl-*.tar.gz:openssl" "icu-*.tar.gz:icu" "curl-*.tar.gz:curl"; do
        pat="${pair%%:*}"; sub="${pair##*:}"
        for f in "$SEED_DIR"/$pat; do
            [ -f "$f" ] && scp -o BatchMode=yes -q "$f" "$MAC_HOST:$REMOTE_TREE/_build/prebuilts/$sub/" && \
                log "  seeded $(basename "$f") -> _build/prebuilts/$sub/"
        done
    done
fi

# --- Step 2: Run the build in the VM, stream + capture the log ---------------
MODE_ARG="$REMOTE_ARG"
[ "$REMOTE_ARG" = "" ] && MODE_ARG="release"
log "Starting remote build ($REMOTE_SCRIPT $MODE_ARG) on $MAC_HOST ..."
set +e
$SSH "cd '$REMOTE_TREE' && chmod +x $REMOTE_SCRIPT && bash $REMOTE_SCRIPT $MODE_ARG" 2>&1 | tee "$LOGFILE"
RC=${PIPESTATUS[0]}
set -e

# --- Step 3: Report ----------------------------------------------------------
if [ "$RC" -eq 0 ]; then
    log "REMOTE BUILD SUCCEEDED (exit 0)"
    $SSH "ls -lh '$REMOTE_TREE/_build/mac106/Release/xt7a.app/Contents/MacOS/xt7a' 2>/dev/null; lipo -info '$REMOTE_TREE/_build/mac106/Release/xt7a.app/Contents/MacOS/xt7a' 2>/dev/null" || true
else
    log "REMOTE BUILD FAILED (exit $RC)"
    log "Full log: $LOGFILE"
    exit "$RC"
fi

# --- Step 4: Package the distribution -----------------------------------------
# The x64 skeleton on this machine's Desktop is a living input: every change
# to it must reach the VM and flow into the next assembled DMG. The rsync in
# package-remote-snowleopard.sh is incremental, so this stays cheap on reruns.
if [ "$DO_PACKAGE" -eq 1 ] && [ "$BUILD_MODE" = "release" ]; then
    log "Packaging: skeleton sync + assemble + DMG pull ..."
    bash "$LOCAL_TREE/package-remote-snowleopard.sh" || \
        log "WARNING: packaging failed — binaries still on VM at $REMOTE_TREE/_build/mac106/Release"
else
    log "Skipping packaging (--no-package or non-release mode)."
fi
