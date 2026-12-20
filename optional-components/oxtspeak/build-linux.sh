#!/bin/bash
###############################################################################
# oxtspeak/build-linux.sh
#
# Builds oxtSpeak.so as a standalone LiveCode external. No engine rebuild
# needed - the V0 external interface resolves engine symbols at load time.
#
# Output:  dist/oxtSpeak.so
#
# Ship it with the Piper payload (see fetch-piper-linux.sh) so that the
# layout on disk looks like:
#   oxtSpeak.so
#   oxtspeak/piper, oxtspeak/lib/, oxtspeak/espeak-ng-data/, oxtspeak/voices/
#
# Usage:
#   bash build-linux.sh
###############################################################################

set -eu

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
cd "$SCRIPT_DIR"

mkdir -p dist build

# libexternal's external.c is plain C - compile it with gcc, everything
# else with g++.
echo "Compiling external glue..."
gcc -O2 -fPIC \
    -I"${PROJECT_ROOT}/libexternal/include" \
    -c "${PROJECT_ROOT}/libexternal/src/external.c" \
    -o build/external.o

echo "Compiling oxtSpeak..."
g++ -O2 -fPIC -std=gnu++11 \
    -I"${PROJECT_ROOT}/libexternal/include" \
    -Isrc \
    -c src/oxtspeak.cpp -o build/oxtspeak.o

g++ -O2 -fPIC -std=gnu++11 \
    -I"${PROJECT_ROOT}/libexternal/include" \
    -Isrc \
    -c src/lnxspeech.cpp -o build/lnxspeech.o

echo "Linking oxtSpeak.so..."
g++ -shared -o dist/oxtSpeak.so \
    build/oxtspeak.o build/lnxspeech.o build/external.o \
    -lpthread -ldl

echo ""
echo "Built: dist/oxtSpeak.so"
ls -lh dist/oxtSpeak.so
