#!/bin/bash
###############################################################################
# oxtspeak/fetch-piper-linux.sh
#
# Downloads the Piper neural-TTS payload for the Linux build of oxtSpeak.
# The payload lands in dist/oxtspeak/ so that dist/ is a ready-to-ship folder:
#
#   dist/oxtSpeak.so
#   dist/oxtspeak/piper                 + bundled libonnxruntime/espeak libs
#   dist/oxtspeak/espeak-ng-data/
#   dist/oxtspeak/voices/<voice>.onnx(.json)
#
# Usage:
#   bash fetch-piper-linux.sh                          # default voices (US + UK)
#   bash fetch-piper-linux.sh en/en_GB/alba/medium     # specific voice(s) (HF path)
#   bash fetch-piper-linux.sh en/en_US/lessac/medium en/en_GB/alan/medium
###############################################################################

set -eu

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="${SCRIPT_DIR}/dist/oxtspeak"

if [ $# -eq 0 ]; then
    VOICE_PATHS="en/en_US/lessac/medium en/en_GB/alan/medium"
else
    VOICE_PATHS="$*"
fi

PIPER_VERSION="2023.11.14-2"
PIPER_TARBALL="piper_linux_x86_64.tar.gz"
PIPER_URL="https://github.com/rhasspy/piper/releases/download/${PIPER_VERSION}/${PIPER_TARBALL}"
HF_BASE="https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0"

mkdir -p "${PAYLOAD}/voices"

if [ ! -x "${PAYLOAD}/piper" ]; then
    echo "Downloading piper ${PIPER_VERSION} ..."
    TMP_TAR="$(mktemp -u).tar.gz"
    curl -fSL -o "${TMP_TAR}" "${PIPER_URL}"
    tar -xzf "${TMP_TAR}" -C "${PAYLOAD}" --strip-components=1
    rm -f "${TMP_TAR}"
    echo "piper installed."
else
    echo "piper already present."
fi

# Voice name = path minus the leading language dir, e.g.
#   "en/en_US/lessac/medium" -> "en_US-lessac-medium"
for VOICE_PATH in ${VOICE_PATHS}; do
    VOICE_NAME="$(echo "${VOICE_PATH}" | cut -d/ -f2- | tr '/' '-')"

    if [ ! -f "${PAYLOAD}/voices/${VOICE_NAME}.onnx" ]; then
        echo "Downloading voice ${VOICE_NAME} ..."
        curl -fSL -o "${PAYLOAD}/voices/${VOICE_NAME}.onnx" \
            "${HF_BASE}/${VOICE_PATH}/${VOICE_NAME}.onnx"
        curl -fSL -o "${PAYLOAD}/voices/${VOICE_NAME}.onnx.json" \
            "${HF_BASE}/${VOICE_PATH}/${VOICE_NAME}.onnx.json"
        echo "voice ${VOICE_NAME} installed."
    else
        echo "voice ${VOICE_NAME} already present."
    fi
done

echo ""
echo "Payload contents:"
ls -lh "${PAYLOAD}" | grep -v "^total"
ls -lh "${PAYLOAD}/voices"
