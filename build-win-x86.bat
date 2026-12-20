@echo off
REM ============================================================================
REM build-win-x86.bat
REM
REM Build LiveCode Community 7.4.1 engine for Windows x86 (32-bit) using
REM Visual Studio 2017 BuildTools.
REM
REM Mirrors build-win-x64.bat but for 32-bit. The 32-bit prebuilt libraries
REM are already staged at prebuilt\lib\win32\x86.
REM
REM Steps:
REM   1. Sets up the VS 2017 BuildTools environment for x86
REM   2. Verifies prebuilt x86 libraries are in place
REM   3. Patches fetch-libraries.sh to skip dead online downloads
REM   4. Runs GYP to generate Visual Studio solution files
REM   5. Invokes MSBuild to build the solution
REM
REM Usage:
REM   build-win-x86.bat              Release build (default)
REM   build-win-x86.bat debug        Debug build
REM ============================================================================

setlocal EnableExtensions

REM ---------------------------------------------------------------------------
REM Configuration
REM ---------------------------------------------------------------------------
set BUILDTYPE=%1
if "%BUILDTYPE%"=="" set BUILDTYPE=Release
if /I "%BUILDTYPE%"=="debug" set BUILDTYPE=Debug
if /I "%BUILDTYPE%"=="release" set BUILDTYPE=Release

set "SCRIPT_DIR=%~dp0"
cd /d "%SCRIPT_DIR%"

REM Build output directory
set BUILD_DIR=build-win-x86\livecode

REM Prebuilt library destination (where GYP expects them for target_arch=x86)
set PREBUILT_WIN_DIR=prebuilt\lib\win32\x86

echo.
echo ============================================================
echo  LiveCode Community 7.4.1 - Windows x86 (32-bit) Build
echo  Build Type: %BUILDTYPE%
echo ============================================================
echo.

REM ---------------------------------------------------------------------------
REM Step 1: Set up Visual Studio 2017 BuildTools environment
REM ---------------------------------------------------------------------------
echo === STEP 1: Setting up Visual Studio environment ===
echo.

set "ProgramFilesBase=%ProgramFiles(x86)%"
if "%ProgramFilesBase%"=="" set "ProgramFilesBase=%ProgramFiles%"

if not defined VSDIR set "VSDIR=%ProgramFilesBase%\Microsoft Visual Studio\2017\BuildTools"

set "VCVARS=%VSDIR%\VC\Auxiliary\Build\vcvarsall.bat"
if not exist "%VCVARS%" goto :vs_not_found

call "%VCVARS%" x86

REM Verify cl.exe is available
where cl >nul 2>&1
if errorlevel 1 goto :vs_cl_not_found

echo Visual Studio environment ready.
echo.

REM Re-enable delayed expansion for the rest of the script (safe after vcvars)
setlocal EnableDelayedExpansion

REM Re-set config variables (new setlocal scope)
set BUILDTYPE=%BUILDTYPE%
set "SCRIPT_DIR=%SCRIPT_DIR%"
cd /d "%SCRIPT_DIR%"
set BUILD_DIR=build-win-x86\livecode
set PREBUILT_WIN_DIR=prebuilt\lib\win32\x86

goto :step2

:vs_not_found
echo ERROR: Visual Studio 2017 BuildTools not found.
echo   Looked for: %VCVARS%
echo.
echo Set VSDIR environment variable to your VS 2017 installation.
exit /b 1

:vs_cl_not_found
echo ERROR: Visual Studio environment setup failed - cl.exe not found.
exit /b 1

:step2

REM ---------------------------------------------------------------------------
REM Step 2: Verify prebuilt x86 libraries
REM ---------------------------------------------------------------------------
echo === STEP 2: Verifying prebuilt x86 libraries ===
echo.

set LIBS_OK=1
if not exist "%PREBUILT_WIN_DIR%\libeay32.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\ssleay32.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\libcurl_a.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\sicudt.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\sicuuc.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\sicuin.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\sicule.lib" set LIBS_OK=0
if not exist "%PREBUILT_WIN_DIR%\siculx.lib" set LIBS_OK=0

if "%LIBS_OK%"=="0" (
    echo ERROR: Required prebuilt x86 libraries missing from %PREBUILT_WIN_DIR%
    echo   Expected: libeay32.lib, ssleay32.lib, libcurl_a.lib,
    echo             sicudt.lib, sicuuc.lib, sicuin.lib, sicule.lib, siculx.lib
    exit /b 1
)

echo Prebuilt x86 libraries verified at %PREBUILT_WIN_DIR%.
echo.

REM ---------------------------------------------------------------------------
REM Step 3: Patch fetch-libraries.sh to skip dead online downloads
REM ---------------------------------------------------------------------------
echo === STEP 3: Patching fetch-libraries.sh ===
echo.

findstr /C:"LOCAL-PATCH" prebuilt\fetch-libraries.sh >nul 2>&1
if errorlevel 1 (
    echo Patching fetch-libraries.sh to skip dead livecode.com downloads...

    REM Prepend early-exit to fetch-libraries.sh
    echo # LOCAL-PATCH: skip-dead-downloads> "%TEMP%\_fetch_patch.txt"
    echo echo "fetch-libraries.sh patched: skipping dead online downloads.">> "%TEMP%\_fetch_patch.txt"
    echo exit 0>> "%TEMP%\_fetch_patch.txt"
    copy /b "%TEMP%\_fetch_patch.txt"+"prebuilt\fetch-libraries.sh" "prebuilt\fetch-libraries.sh.tmp" >nul
    move /y "prebuilt\fetch-libraries.sh.tmp" "prebuilt\fetch-libraries.sh" >nul
    del "%TEMP%\_fetch_patch.txt" 2>nul

    echo fetch-libraries.sh patched.
) else (
    echo fetch-libraries.sh already patched.
)
echo.

REM ---------------------------------------------------------------------------
REM Step 4: Locate Python and Perl
REM ---------------------------------------------------------------------------
echo === STEP 4: Checking build tools ===
echo.

REM Locate Python
where python >nul 2>&1
if errorlevel 1 (
    if exist C:\Python27\python.exe (
        set PYTHON=C:\Python27\python.exe
    ) else if exist C:\Python26\python.exe (
        set PYTHON=C:\Python26\python.exe
    ) else (
        echo ERROR: Could not locate Python. Install Python 2.x or add to PATH.
        exit /b 1
    )
) else (
    set PYTHON=python
)
echo Python: %PYTHON%

REM Locate Perl
where perl >nul 2>&1
if errorlevel 1 (
    if exist C:\perl\bin\perl.exe (
        set PERL=C:/perl/bin/perl.exe
    ) else (
        echo WARNING: Perl not found in PATH. GYP generation may fail.
        echo   If you have Perl, ensure it is in PATH or at C:\perl\bin\
        set PERL=perl
    )
) else (
    set PERL=perl
)
echo Perl:   %PERL%

REM Add Perl to PATH (needed by encode_errors custom build step)
where perl >nul 2>&1
if errorlevel 1 (
    if exist "C:\Users\user\AppData\Local\activestate\cache\bin\perl.exe" (
        set "PATH=%PATH%;C:\Users\user\AppData\Local\activestate\cache\bin"
        echo Added ActiveState Perl to PATH
    )
)
echo.

REM ---------------------------------------------------------------------------
REM Step 5: Run GYP to generate Visual Studio solution
REM ---------------------------------------------------------------------------
echo === STEP 5: GYP configuration ===
echo.

REM Create build output directory
mkdir "%BUILD_DIR%" 2>nul

echo Running GYP to generate Visual Studio solution...
echo.

REM Invoke GYP directly (7.4.1 has no config.py, so we call gyp_main.py)
REM Using -Gmsvs_version=2015 because 7.4.1's GYP does not support 2017.
REM VS 2017 BuildTools can build VS 2015 format projects.
REM Using target_arch=x86 so GYP looks in prebuilt\lib\win32\x86
set GYP_ARGS=--format=msvs --depth=. --generator-output=%BUILD_DIR% -Gmsvs_version=2015 -DOS=win -Dperl=%PERL% -Dtarget_arch=x86 livecode.gyp

echo Command: %PYTHON% gyp\gyp_main.py %GYP_ARGS%
echo.

%PYTHON% gyp\gyp_main.py %GYP_ARGS%
if errorlevel 1 (
    echo.
    echo ERROR: GYP configuration failed.
    exit /b 1
)

echo.
echo GYP configuration complete. Solution generated at: %BUILD_DIR%\livecode.sln
echo.

REM ---------------------------------------------------------------------------
REM Step 5b: Patch server.vcxproj to add wldap32.lib (needed by libcurl_a.lib)
REM ---------------------------------------------------------------------------
echo === STEP 5b: Patching server.vcxproj for wldap32.lib ===
echo.

if exist "%BUILD_DIR%\engine\server.vcxproj" (
    findstr /c:"wldap32.lib" "%BUILD_DIR%\engine\server.vcxproj" >nul 2>&1
    if errorlevel 1 (
        powershell -Command "(Get-Content '%BUILD_DIR%\engine\server.vcxproj') -replace 'ws2_32.lib;', 'ws2_32.lib;wldap32.lib;' | Set-Content '%BUILD_DIR%\engine\server.vcxproj'"
        echo Patched server.vcxproj: added wldap32.lib
    ) else (
        echo server.vcxproj already patched.
    )
)
echo.

REM ---------------------------------------------------------------------------
REM Step 5c: Patch all vcxproj files for Windows XP SP3 targeting
REM ---------------------------------------------------------------------------
echo === STEP 5c: Patching projects for Windows XP SP3 (v140_xp) ===
echo.

powershell -NoProfile -Command "& { $count = 0; Get-ChildItem -Path '%BUILD_DIR%' -Recurse -Filter '*.vcxproj' | ForEach-Object { $c = Get-Content $_.FullName -Raw; $orig = $c; $c = $c -replace '<PlatformToolset>v140</PlatformToolset>', '<PlatformToolset>v140_xp</PlatformToolset>'; $c = $c -replace '<PreprocessorDefinitions>', '<PreprocessorDefinitions>_WIN32_WINNT=0x0501;WINVER=0x0501;'; if ($c -ne $orig) { Set-Content -Path $_.FullName -Value $c -NoNewline; $count++ } }; Write-Host \"Patched $count vcxproj files for XP SP3\" }"
echo.

REM ---------------------------------------------------------------------------
REM Step 6: Build with MSBuild
REM ---------------------------------------------------------------------------
echo === STEP 6: Building with MSBuild ===
echo.

set MSBUILD_PLATFORM=Win32

echo Configuration: %BUILDTYPE%
echo Platform:      %MSBUILD_PLATFORM%
echo.

REM Build the solution
msbuild "%BUILD_DIR%\livecode.sln" ^
    /fl /flp:logfile=build_x86_errors.log /flp:Verbosity=normal /nologo /m:1 ^
    /p:Configuration=%BUILDTYPE% ^
    /p:Platform=%MSBUILD_PLATFORM%

set BUILD_EXIT=%ERRORLEVEL%

echo.
if "%BUILD_EXIT%"=="0" (
    echo ============================================================
    echo  BUILD SUCCEEDED
    echo  Solution: %BUILD_DIR%\livecode.sln
    echo  Output:   %BUILD_DIR%\%BUILDTYPE%\
    echo ============================================================
) else (
    echo ============================================================
    echo  BUILD FAILED ^(exit code %BUILD_EXIT%^)
    echo  Check build log: build_x86_errors.log
    echo ============================================================
)

exit /b %BUILD_EXIT%
