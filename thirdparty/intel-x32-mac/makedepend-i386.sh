#!/bin/bash
#
# makedepend-i386.sh - MAKEDEPPROG-compatible wrapper around clang -M.
#
# OpenSSL 1.0.1's build system invokes the dependency generator in
# makedepend style:
#
#     $(MAKEDEPPROG) -- <compiler-flags> <source-files>
#
# Everything after the literal "--" is meant to be passed through to the
# compiler, but clang treats post-"--" arguments as input files, which
# breaks "make depend" (clang: error: no such file or directory: '-D...').
#
# This wrapper strips the "--" separators and forwards the remaining
# arguments to clang -M. SDK_PATH must be exported by the caller.

set -u
SDK_PATH="${SDK_PATH:-$(xcrun --sdk macosx --show-sdk-path)}"

args=()
for a in "$@"; do
    [ "$a" = "--" ] && continue
    args+=("$a")
done

exec clang -arch i386 -isysroot "$SDK_PATH" -M "${args[@]}"
