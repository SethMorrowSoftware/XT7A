#!/bin/bash
# Resolve prebuilt dir (this script lives in <root>/prebuilt/)
PREBUILT_DIR="$(cd "$(dirname "$0")" && pwd)"
ICU_SRC="${PREBUILT_DIR}/build/icu-58.2/icu/source"
for proj in common/common.vcxproj i18n/i18n.vcxproj io/io.vcxproj stubdata/stubdata.vcxproj tools/toolutil/toolutil.vcxproj; do
    f="$ICU_SRC/$proj"
    if [ -f "$f" ]; then
        sed -i 's|MultiThreadedDebugDLL|MultiThreadedDebug|g' "$f"
        sed -i 's|MultiThreadedDLL|MultiThreaded|g' "$f"
        echo "Patched: $proj"
    else
        echo "NOT FOUND: $proj"
    fi
done
echo "Verifying..."
grep -r 'RuntimeLibrary' "$ICU_SRC/common/common.vcxproj" | head -4
