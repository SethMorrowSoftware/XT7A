#!/bin/bash
#
# package-remote-snowleopard.sh - Assemble the 32-bit Intel macOS
# distribution on the Snow Leopard VM's Desktop and pull the DMG back.
#
#   1. rsync the x64 skeleton (/home/user/Desktop/xt7a-741-x64, read-only)
#      to the VM Desktop — it supplies all non-binary content
#   2. rsync this tree's assemble-mac106.sh (already synced by the build
#      script, but cheap to guarantee)
#   3. run assemble-mac106.sh on the VM — merges skeleton + i386 binaries
#      into xt7a-mac32/xt7a.app and creates the DMG
#   4. pull the DMG back to ~/Desktop (distinct name — never overwrites
#      the mini's xt7a-7_4_1-x32-MacIntel.dmg)
#
# Usage:
#   bash package-remote-snowleopard.sh
#
set -e

MAC_HOST="sl-vm"
LOCAL_TREE="/home/user/CascadeProjects/Livecode-Community-7.4.1"
REMOTE_TREE="Desktop/Livecode-Community-7.4.1"
SKEL="/home/user/Desktop/xt7a-741-x64"
# Hidden destination keeps the VM Desktop tidy — the visible artifacts are
# xt7a-mac32/ and the DMG only.
SKEL_DEST="Desktop/.xt7a-741-x64-skel"
DMG_NAME="xt7a-7_4_1-x32-MacIntel-106.dmg"

log() { echo "[$(date '+%H:%M:%S')] $*"; }

[ -d "$SKEL" ] || { log "ERROR: skeleton $SKEL not found"; exit 1; }

# --- connectivity ------------------------------------------------------------
SSH_UP=0
for i in 1 2 3 4 5; do
    if ssh "$MAC_HOST" -o BatchMode=yes 'echo SSH-OK' 2>/dev/null | grep -q SSH-OK; then SSH_UP=1; break; fi
    log "ssh attempt $i failed — retrying in 10s..."; sleep 10
done
[ "$SSH_UP" -eq 0 ] && { log "Cannot reach sl-vm."; exit 1; }

# --- Step 1: push the skeleton (read-only on the host side) -------------------
log "Syncing skeleton $SKEL -> $MAC_HOST:$SKEL_DEST (one-way)"
rsync -a --delete --exclude '.DS_Store' -e "ssh -o BatchMode=yes" \
    "$SKEL/" "$MAC_HOST:$SKEL_DEST/" | tail -5
log "Skeleton sync complete."

# --- Step 2: run the assembler on the VM --------------------------------------
scp -o BatchMode=yes -q "$LOCAL_TREE/assemble-mac106.sh" "$MAC_HOST:$REMOTE_TREE/"
log "Running assemble-mac106.sh on $MAC_HOST ..."
ssh "$MAC_HOST" -o BatchMode=yes \
    "cd '$REMOTE_TREE' && chmod +x assemble-mac106.sh && bash assemble-mac106.sh"
RC=$?
[ "$RC" -ne 0 ] && { log "ASSEMBLY FAILED (exit $RC)"; exit "$RC"; }

# --- Step 3: pull the DMG back -------------------------------------------------
log "Pulling $DMG_NAME back to ~/Desktop ..."
scp -o BatchMode=yes "$MAC_HOST:Desktop/$DMG_NAME" "/home/user/Desktop/$DMG_NAME" \
    && log "DMG at /home/user/Desktop/$DMG_NAME" \
    || log "WARNING: DMG pull failed — bundle remains on VM Desktop at xt7a-mac32/xt7a.app"

log "PACKAGE COMPLETE"
