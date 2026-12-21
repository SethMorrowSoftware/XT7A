#!/bin/bash
#
# build-remote-mac32.sh - Sync this Linux tree to the legacy Intel Mac
# (macOS 10.13.6 / Xcode 10.1 @ 10.255.255.25) and run build-mac32.sh
# there remotely — produces a 32-bit (i386) build of xt7a.app.
#
# This machine is the source of truth. Changes are pushed one-way:
#   Linux -> Mac. Files are only ever modified/deleted ON THE MAC.
#
# ISOLATION: the remote destination is a DEDICATED 32-bit tree
# (~/Desktop/Livecode-Community-7.4.1-mac32-build). build-mac32.sh
# overwrites prebuilt/lib/mac/ with i386 libraries — this only ever
# happens inside that dedicated tree, never in this source tree.
#
# Output (on the Mac): _build/mac32/Release/xt7a.app
#
# Usage:
#   bash build-remote-mac32.sh                # sync + release build
#   bash build-remote-mac32.sh debug          # sync + debug build
#   bash build-remote-mac32.sh --no-sync      # build only, skip sync
#   bash build-remote-mac32.sh --skip-prebuilts  # skip OpenSSL/ICU/curl
#                                              # rebuild (passes flag on)

set -e

# --- Configuration -------------------------------------------------------
MAC_HOST="dev@10.255.255.25"
SSH_KEY="$HOME/.ssh/mac_vm_key"
LOCAL_TREE="/home/user/CascadeProjects/Livecode-Community-7.4.1"
REMOTE_TREE="Desktop/Livecode-Community-7.4.1-mac32-build"   # relative to ~


# Local overrides — real hosts/paths go in untracked *.local files (gitignored).
_d="$(cd "$(dirname "$0")" && pwd)"
[ -f "$_d/build-remote.local" ] && . "$_d/build-remote.local"
[ -f "$_d/$(basename "$0" .sh).local" ] && . "$_d/$(basename "$0" .sh).local"
unset _d

REMOTE_SCRIPT="build-mac32.sh"
OUTPUT_APP="_build/mac32/Release/xt7a.app"

# Directories excluded from the sync.
# _build/_cache are remote build state — preserved (holds downloaded
# OpenSSL/ICU/curl sources in _build/prebuilts).
# prebuilt/lib/mac is also remote build state in this dedicated tree:
# build-mac32.sh populates it with i386 libraries and the staged i386 CEF
# framework. Syncing it would overwrite those with this tree's
# x86_64+arm64 libraries.
# The iOS/arm64/x86-64 standalone runtime engines are also excluded —
# the legacy 32-bit build can't produce or sign those targets.
EXCLUDES=(_build _cache .git .DS_Store \
    prebuilt/lib/mac \
    "ide/Tools/Runtime/iOS" \
    "ide/Tools/Runtime/Mac OS X/arm64" \
    "ide/Tools/Runtime/Mac OS X/x86-64")

SSH="ssh -i $SSH_KEY"

# --- Args ----------------------------------------------------------------
BUILD_MODE="release"
DO_SYNC=1
EXTRA_ARGS=""
for arg in "$@"; do
    case "$arg" in
        debug)             BUILD_MODE="debug" ;;
        --no-sync)         DO_SYNC=0 ;;
        --skip-prebuilts)  EXTRA_ARGS="$EXTRA_ARGS --skip-prebuilts" ;;
        *) echo "Unknown argument: $arg"; exit 2 ;;
    esac
done

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# --- Step 1: Sync Linux -> Mac (deletions happen only on the Mac) --------
if [ "$DO_SYNC" -eq 1 ]; then
    log "Syncing $LOCAL_TREE -> $MAC_HOST:$REMOTE_TREE"
    RSYNC_ARGS=(-a --delete --stats -e "ssh -i $SSH_KEY")
    for ex in "${EXCLUDES[@]}"; do
        RSYNC_ARGS+=(--exclude="$ex")
    done
    rsync "${RSYNC_ARGS[@]}" "$LOCAL_TREE/" "$MAC_HOST:$REMOTE_TREE/" \
        | tail -15
    log "Sync complete."
else
    log "Skipping sync (--no-sync)."
fi

# --- Step 2: Run the build on the Mac, streaming output -------------------
MODE_ARG=""
[ "$BUILD_MODE" = debug ] && MODE_ARG="debug"
log "Starting remote build ($REMOTE_SCRIPT $MODE_ARG$EXTRA_ARGS) on $MAC_HOST ..."
set +e
$SSH "$MAC_HOST" "cd '$REMOTE_TREE' && bash $REMOTE_SCRIPT $MODE_ARG $EXTRA_ARGS"
RC=$?
set -e

# --- Step 3: Report --------------------------------------------------------
if [ "$RC" -eq 0 ]; then
    log "REMOTE BUILD SUCCEEDED (exit 0)"
    $SSH "$MAC_HOST" "ls -lh '$REMOTE_TREE/$OUTPUT_APP/Contents/MacOS/xt7a' 2>/dev/null; lipo -info '$REMOTE_TREE/$OUTPUT_APP/Contents/MacOS/xt7a' 2>/dev/null"
else
    log "REMOTE BUILD FAILED (exit $RC)"
fi
exit "$RC"
