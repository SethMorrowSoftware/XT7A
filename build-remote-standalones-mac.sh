#!/bin/bash
#
# build-remote-standalones-mac.sh - Sync this Linux tree to the Apple Silicon
# Mac and run build-standalones-mac.sh there remotely.
#
# Builds the macOS standalone engines (x86_64 + arm64 Standalone.app) and
# installs them into ide/Tools/Runtime/Mac OS X/{x86-64,arm64}/ on the Mac.
#
# This machine is the source of truth. Changes are pushed one-way:
#   Linux -> Mac. Files are only ever modified/deleted ON THE MAC.
#
# Output: ide/Tools/Runtime/Mac OS X/*/Standalone.app  (on the Mac)
#
# Usage:
#   bash build-remote-standalones-mac.sh            # sync + release build
#   bash build-remote-standalones-mac.sh debug      # sync + debug build
#   bash build-remote-standalones-mac.sh --no-sync  # build only, skip sync
#
set -e

# --- Configuration -------------------------------------------------------
MAC_HOST="build@10.255.255.254"
LOCAL_TREE="/home/user/CascadeProjects/Livecode-Community-7.4.1"
REMOTE_TREE="/Users/xtdev/Cascade/Livecode-Community-7.4.1"


# Local overrides — real hosts/paths go in untracked *.local files (gitignored).
_d="$(cd "$(dirname "$0")" && pwd)"
[ -f "$_d/build-remote.local" ] && . "$_d/build-remote.local"
[ -f "$_d/$(basename "$0" .sh).local" ] && . "$_d/$(basename "$0" .sh).local"
unset _d

REMOTE_SCRIPT="build-standalones-mac.sh"

# Directories excluded from the sync (build outputs + Mac junk files)
EXCLUDES=(_build _cache .git .DS_Store)

# --- Args ----------------------------------------------------------------
BUILD_MODE="release"
DO_SYNC=1
for arg in "$@"; do
    case "$arg" in
        debug)      BUILD_MODE="debug" ;;
        --no-sync)  DO_SYNC=0 ;;
        *) echo "Unknown argument: $arg"; exit 2 ;;
    esac
done

log() { echo "[$(date '+%H:%M:%S')] $*"; }

# --- Step 1: Sync Linux -> Mac (deletions happen only on the Mac) --------
if [ "$DO_SYNC" -eq 1 ]; then
    log "Syncing $LOCAL_TREE -> $MAC_HOST:$REMOTE_TREE"
    RSYNC_ARGS=(-a --delete --stats)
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
log "Starting remote build ($REMOTE_SCRIPT $BUILD_MODE) on $MAC_HOST ..."
set +e
ssh "$MAC_HOST" "cd '$REMOTE_TREE' && bash $REMOTE_SCRIPT $BUILD_MODE"
RC=$?
set -e

# --- Step 3: Report --------------------------------------------------------
if [ "$RC" -eq 0 ]; then
    log "REMOTE BUILD SUCCEEDED (exit 0)"
    ssh "$MAC_HOST" "ls -ld '$REMOTE_TREE/ide/Tools/Runtime/Mac OS X/x86-64/Standalone.app' '$REMOTE_TREE/ide/Tools/Runtime/Mac OS X/arm64/Standalone.app' 2>/dev/null"
else
    log "REMOTE BUILD FAILED (exit $RC)"
fi
exit "$RC"
