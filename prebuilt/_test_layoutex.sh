#!/bin/bash
export MSYS_NO_PATHCONV=1
MSBUILD=$(cygpath -u 'C:\Program Files (x86)\Microsoft Visual Studio\2017\BuildTools\MSBuild\15.0\Bin\MSBuild.exe')
ICU_SOURCE="$(pwd)/build/icu-67.1/source"
ICU_ALLINONE_WIN=$(cygpath -w "${ICU_SOURCE}/allinone")

echo "Building layoutex..."
"$MSBUILD" "$(cygpath -w "${ICU_SOURCE}/layoutex/layoutex.vcxproj")" /p:Configuration=Release /p:Platform=Win32 /p:PlatformToolset=v141 "/p:SolutionDir=${ICU_ALLINONE_WIN}\\" /m:1 2>&1
