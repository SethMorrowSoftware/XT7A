#!/bin/bash
# Resolve prebuilt dir (this script lives in <root>/prebuilt/)
PREBUILT_DIR="$(cd "$(dirname "$0")" && pwd)"
ICU_SRC="${PREBUILT_DIR}/build/icu-58.2/icu/source"

# Add U_STATIC_IMPLEMENTATION to all ICU 58 project preprocessor defines
# This prevents __declspec(dllimport) prefixes that cause __imp_ unresolved symbols

for proj in common/common.vcxproj i18n/i18n.vcxproj io/io.vcxproj stubdata/stubdata.vcxproj tools/toolutil/toolutil.vcxproj; do
    f="$ICU_SRC/$proj"
    if [ -f "$f" ]; then
        # Add U_STATIC_IMPLEMENTATION to every PreprocessorDefinitions line that doesn't already have it
        sed -i '/U_STATIC_IMPLEMENTATION/!s|<PreprocessorDefinitions>|<PreprocessorDefinitions>U_STATIC_IMPLEMENTATION;|g' "$f"
        echo "Patched: $proj"
    else
        echo "NOT FOUND: $proj"
    fi
done

echo ""
echo "Verifying common.vcxproj:"
grep -n 'U_STATIC_IMPLEMENTATION' "$ICU_SRC/common/common.vcxproj" | head -5
