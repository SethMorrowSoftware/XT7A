#!/bin/bash
# Build ICU 58.2 32-bit static libraries using MSBuild
# Source: prebuilt/build/icu-58.2/icu/source
# Output: prebuilt/lib/win32/i386 (then copied to x86)
#
# ICU 58 uses uint16_t for UChar (matching LiveCode's unichar_t).
# The layout library was removed in ICU 58, so sicule.lib and siculx.lib
# are empty stubs matching the existing x64 prebuilts.

ICU_SRC_ROOT="icu-58.2/icu"
BUILDDIR="$(pwd)/build"
OUTPUT_DIR="$(pwd)"

cd "${BUILDDIR}"

ICU_SOURCE="${BUILDDIR}/${ICU_SRC_ROOT}/source"

if [ ! -d "${ICU_SOURCE}" ]; then
    echo "ERROR: ICU 58.2 source not found at ${ICU_SOURCE}"
    exit 1
fi

echo "=== Building ICU 58.2 32-bit static libraries ==="
echo "Source: ${ICU_SOURCE}"
echo ""

# Patch VS projects to produce static libraries instead of DLLs
for proj in common/common.vcxproj i18n/i18n.vcxproj io/io.vcxproj stubdata/stubdata.vcxproj tools/toolutil/toolutil.vcxproj; do
    projfile="${ICU_SOURCE}/${proj}"
    if [ -f "$projfile" ]; then
        echo "Patching $proj for static library + static runtime..."
        sed -i 's|<ConfigurationType>DynamicLibrary</ConfigurationType>|<ConfigurationType>StaticLibrary</ConfigurationType>|' "$projfile"
        # Change /MD (MultiThreadedDLL) to /MT (MultiThreaded) to match LiveCode's static runtime
        sed -i 's|MultiThreadedDebugDLL|MultiThreadedDebug|g' "$projfile"
        sed -i 's|MultiThreadedDLL|MultiThreaded|g' "$projfile"
        # Add U_STATIC_IMPLEMENTATION to prevent __declspec(dllimport) prefixes
        if ! grep -q 'U_STATIC_IMPLEMENTATION' "$projfile"; then
            sed -i '/U_STATIC_IMPLEMENTATION/!s|<PreprocessorDefinitions>|<PreprocessorDefinitions>U_STATIC_IMPLEMENTATION;|g' "$projfile"
        fi
    else
        echo "WARNING: $proj not found"
    fi
done

# Add U_STATIC_IMPLEMENTATION to preprocessor defines
PROPSFILE="${ICU_SOURCE}/allinone/Build.Windows.ProjectConfiguration.props"
if [ -f "$PROPSFILE" ]; then
    # Only patch if not already patched
    if ! grep -q 'U_STATIC_IMPLEMENTATION' "$PROPSFILE"; then
        echo "Adding U_STATIC_IMPLEMENTATION to props..."
        sed -i 's|WINVER=$(Win32_WinNTVersion);|U_STATIC_IMPLEMENTATION;WINVER=$(Win32_WinNTVersion);|' "$PROPSFILE"
    fi
fi

# Build using msbuild
MSBUILD=$(cygpath -u 'C:\Program Files (x86)\Microsoft Visual Studio\2017\BuildTools\MSBuild\15.0\Bin\MSBuild.exe')
export MSYS_NO_PATHCONV=1

ICU_ALLINONE_WIN=$(cygpath -w "${ICU_SOURCE}/allinone")

echo ""
echo "Building ICU common (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/common/common.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "ERROR: ICU common build failed"
    exit 1
fi

echo ""
echo "Building ICU i18n (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/i18n/i18n.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "ERROR: ICU i18n build failed"
    exit 1
fi

echo ""
echo "Building ICU io (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/io/io.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "WARNING: ICU io build failed"
fi

echo ""
echo "Building ICU stubdata (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/stubdata/stubdata.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "ERROR: ICU stubdata build failed"
    exit 1
fi

echo ""
echo "Building ICU toolutil (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/tools/toolutil/toolutil.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "WARNING: ICU toolutil build failed"
fi

unset MSYS_NO_PATHCONV

# Copy static libs with sicu*.lib naming (matching x64 prebuilt convention)
mkdir -p "${OUTPUT_DIR}/lib/win32/i386"

# ICU 58 outputs libs to icu/lib/ (not per-project x86/Release/ like ICU 67)
ICU_LIB_DIR="${BUILDDIR}/${ICU_SRC_ROOT}/lib"

declare -A LIB_MAP=(
    ["common"]="sicuuc"
    ["i18n"]="sicuin"
    ["io"]="sicuio"
    ["toolutil"]="sicutu"
)

for proj in "${!LIB_MAP[@]}"; do
    outname="${LIB_MAP[$proj]}"
    libfile="${ICU_LIB_DIR}/${proj}.lib"
    if [ -f "$libfile" ]; then
        cp "$libfile" "${OUTPUT_DIR}/lib/win32/i386/${outname}.lib"
        echo "Copied: ${outname}.lib ($(stat -c%s "$libfile") bytes)"
    else
        echo "ERROR: ${outname}.lib not found at $libfile"
    fi
done

# stubdata outputs to its own x86/Release/ dir
STUBLIB="${ICU_SOURCE}/stubdata/x86/Release/stubdata.lib"
if [ -f "$STUBLIB" ]; then
    cp "$STUBLIB" "${OUTPUT_DIR}/lib/win32/i386/sicudt.lib"
    echo "Copied: sicudt.lib ($(stat -c%s "$STUBLIB") bytes)"
else
    echo "ERROR: sicudt.lib not found at $STUBLIB"
fi

# sicule.lib (layout) and siculx.lib (layoutex) — layout library was removed
# in ICU 58. The x64 prebuilts also use empty stubs (built from _empty_stub.obj).
# Create matching empty stubs so the linker is satisfied.
OUTPUT_WIN=$(cygpath -w "${OUTPUT_DIR}/lib/win32/i386")
for stubname in sicule siculx; do
    if [ ! -f "${OUTPUT_DIR}/lib/win32/i386/${stubname}.lib" ]; then
        echo "Creating empty ${stubname}.lib (ICU layout removed in ICU 58, matching x64 prebuilt)..."
        cat > /tmp/_icu_empty.c <<'EOF'
void __icu_layout_dummy(void) {}
EOF
        cl_exe=$(cygpath -u 'C:\Program Files (x86)\Microsoft Visual Studio\2017\BuildTools\VC\Tools\MSVC\14.16.27023\bin\HostX86\x86\cl.exe')
        lib_exe=$(cygpath -u 'C:\Program Files (x86)\Microsoft Visual Studio\2017\BuildTools\VC\Tools\MSVC\14.16.27023\bin\HostX86\x86\lib.exe')
        "$cl_exe" /c /Fo"$(cygpath -w /tmp/_icu_empty.obj)" "$(cygpath -w /tmp/_icu_empty.c)" > /dev/null 2>&1
        MSYS_NO_PATHCONV=1 "$lib_exe" "/OUT:${OUTPUT_WIN}\\${stubname}.lib" /MACHINE:X86 "$(cygpath -w /tmp/_icu_empty.obj)"
        rm -f /tmp/_icu_empty.c /tmp/_icu_empty.obj
        echo "Created: ${stubname}.lib"
    fi
done

# Copy headers (ICU 58 headers — matching x64 prebuilts)
if [ ! -e "${OUTPUT_DIR}/include/unicode/uvernum.h" ] || ! grep -q 'U_ICU_VERSION_MAJOR_NUM 58' "${OUTPUT_DIR}/include/unicode/uvernum.h" 2>/dev/null; then
    echo "Installing ICU 58 headers..."
    rm -rf "${OUTPUT_DIR}/include/unicode"
    mkdir -p "${OUTPUT_DIR}/include"
    cp -r "${ICU_SOURCE}/common/unicode" "${OUTPUT_DIR}/include/"
    if [ -d "${ICU_SOURCE}/i18n/unicode" ]; then
        cp -r "${ICU_SOURCE}/i18n/unicode/"* "${OUTPUT_DIR}/include/unicode/"
    fi
    echo "Installed ICU 58 headers"
fi

echo ""
echo "=== ICU 58.2 32-bit build complete! ==="
ls -la "${OUTPUT_DIR}/lib/win32/i386/"
