#!/bin/bash
# Build ICU 32-bit static libraries using MSBuild
# Patches VS projects to produce static libraries instead of DLLs

ICU_SRC="icu-67.1"
BUILDDIR="$(pwd)/build"
OUTPUT_DIR="$(pwd)"

cd "${BUILDDIR}"

ICU_SOURCE="${BUILDDIR}/${ICU_SRC}/source"

# Patch VS projects to produce static libraries
for proj in common/common.vcxproj i18n/i18n.vcxproj io/io.vcxproj stubdata/stubdata.vcxproj layoutex/layoutex.vcxproj tools/toolutil/toolutil.vcxproj; do
    projfile="${ICU_SOURCE}/${proj}"
    if [ -f "$projfile" ]; then
        echo "Patching $proj for static library..."
        sed -i 's|<ConfigurationType>DynamicLibrary</ConfigurationType>|<ConfigurationType>StaticLibrary</ConfigurationType>|' "$projfile"
    fi
done

# Add U_STATIC_IMPLEMENTATION to preprocessor defines
PROPSFILE="${ICU_SOURCE}/allinone/Build.Windows.ProjectConfiguration.props"
if [ -f "$PROPSFILE" ]; then
    echo "Adding U_STATIC_IMPLEMENTATION to props..."
    sed -i 's|WINVER=$(Win32_WinNTVersion);|U_STATIC_IMPLEMENTATION;WINVER=$(Win32_WinNTVersion);|' "$PROPSFILE"
fi

# Build using msbuild
MSBUILD=$(cygpath -u 'C:\Program Files (x86)\Microsoft Visual Studio\2017\BuildTools\MSBuild\15.0\Bin\MSBuild.exe')
export MSYS_NO_PATHCONV=1

ICU_ALLINONE_WIN=$(cygpath -w "${ICU_SOURCE}/allinone")

echo "Building ICU common (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/common/common.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "ERROR: ICU common build failed"
    exit 1
fi

echo "Building ICU i18n (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/i18n/i18n.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "ERROR: ICU i18n build failed"
    exit 1
fi

echo "Building ICU io (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/io/io.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "WARNING: ICU io build failed (may not be needed)"
fi

# Build stubdata for sicudt.lib
echo "Building ICU stubdata (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/stubdata/stubdata.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "ERROR: ICU stubdata build failed"
    exit 1
fi

# layoutex depends on the old ICU layout library which was removed in ICU 58+.
# Both sicule.lib (layout) and siculx.lib (layoutex) are empty stubs in the x64
# prebuilts too. We create matching empty stubs below.
echo "ICU layout/layoutex removed in ICU 67 — will create empty stubs"

# Build toolutil for sicutu.lib
echo "Building ICU toolutil (Win32/Release)..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/tools/toolutil/toolutil.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
if [ $? -ne 0 ]; then
    echo "WARNING: ICU toolutil build failed"
fi

unset MSYS_NO_PATHCONV

# Copy static libs with sicu*.lib naming (matching x64 prebuilt convention)
mkdir -p "${OUTPUT_DIR}/lib/win32/i386"

# MSBuild outputs to per-project x86/Release/ dirs
declare -A LIB_MAP=(
    ["common"]="sicuuc"
    ["i18n"]="sicuin"
    ["io"]="sicuio"
    ["stubdata"]="sicudt"
)

for proj in "${!LIB_MAP[@]}"; do
    outname="${LIB_MAP[$proj]}"
    # Handle nested paths (tools/toolutil)
    projname=$(basename "$proj")
    libfile="${ICU_SOURCE}/${proj}/x86/Release/${projname}.lib"
    if [ -f "$libfile" ]; then
        cp "$libfile" "${OUTPUT_DIR}/lib/win32/i386/${outname}.lib"
        echo "Copied: ${outname}.lib"
    fi
done

# toolutil is in tools/toolutil/
TULIB="${ICU_SOURCE}/tools/toolutil/x86/Release/toolutil.lib"
if [ -f "$TULIB" ]; then
    cp "$TULIB" "${OUTPUT_DIR}/lib/win32/i386/sicutu.lib"
    echo "Copied: sicutu.lib"
fi

# sicule.lib (layout) and siculx.lib (layoutex) — ICU layout library was removed
# in ICU 58+. The x64 prebuilts also use empty stubs (built from _empty_stub.obj).
# Create matching empty stubs so the linker is satisfied.
OUTPUT_WIN=$(cygpath -w "${OUTPUT_DIR}/lib/win32/i386")
for stubname in sicule siculx; do
    if [ ! -f "${OUTPUT_DIR}/lib/win32/i386/${stubname}.lib" ]; then
        echo "Creating empty ${stubname}.lib (ICU layout removed in ICU 58+, matching x64 prebuilt)..."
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

# Copy headers
if [ ! -e "${OUTPUT_DIR}/include/unicode" ]; then
    mkdir -p "${OUTPUT_DIR}/include"
    cp -r "${ICU_SOURCE}/common/include"/* "${OUTPUT_DIR}/include/"
    if [ -d "${ICU_SOURCE}/i18n/unicode" ]; then
        cp -r "${ICU_SOURCE}/i18n/unicode" "${OUTPUT_DIR}/include/"
    fi
    echo "Copied ICU headers"
fi

echo ""
echo "ICU 32-bit build complete!"
ls -la "${OUTPUT_DIR}/lib/win32/i386/"
