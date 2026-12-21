@echo off
REM ============================================================================
REM build-win-x64.bat
REM
REM Build LiveCode Community 7.4.1 engine (xt7a.exe) for Windows
REM x64 using Visual Studio 2017 BuildTools.
REM
REM This script mirrors the functionality of build-linux-x64.sh and the 9.6.3
REM Windows build process. It:
REM   1. Sets up the VS 2017 BuildTools environment for x64
REM   2. Fetches the prebuilt x64 libs (OpenSSL 3.5, Curl 8, ICU 58) with
REM      tools\prebuilts.py into prebuilt\lib\win32\x64 (where GYP expects
REM      them); needs Python 3.8 or later
REM   4. Patches fetch-libraries.sh to skip dead online downloads
REM   5. Locates Python and Perl
REM   6. Runs GYP to generate Visual Studio solution files
REM   7. Invokes MSBuild to build the "development" target (xt7a.exe)
REM
REM tools\build-windows.ps1 is the build CI runs, with Visual Studio 2022,
REM which is also what the prebuilt libraries are built with.
REM
REM Usage:
REM   build-win-x64.bat              Release build (default)
REM   build-win-x64.bat debug        Debug build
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
set BUILD_DIR=_build\livecode

REM Prebuilt library destination (where GYP expects them)
REM GYP target_arch=x64 maps to this directory path
set PREBUILT_WIN_DIR=prebuilt\lib\win32\x64


echo.
echo ============================================================
echo  LiveCode Community 7.4.1 - Windows x64 Build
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

set "VCVARS=%VSDIR%\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VCVARS%" goto :vs_not_found

call "%VCVARS%"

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
set BUILD_DIR=_build\livecode
set PREBUILT_WIN_DIR=prebuilt\lib\win32\x64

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
REM Step 2: Fetch the prebuilt x64 libraries (OpenSSL, Curl, ICU)
REM ---------------------------------------------------------------------------
REM tools\prebuilts.py downloads the set named in prebuilt\versions\xt7a
REM (OpenSSL 3.5, Curl 8, ICU 58), checks each archive's SHA-256 and unpacks
REM it into prebuilt\lib\win32\x64, where GYP expects the libraries. It
REM needs Python 3.8 or later. This replaces the OpenSSL 1.1.1g and
REM curl 7.51.0 libraries that were copied from LiveCode 9.6.3 into
REM thirdparty\Windows-libraries-x64: neither gets security fixes any more.
echo === STEP 2: Fetching prebuilt x64 libraries ===
echo.

set PY3=
for %%P in (python python3 py) do (
    if not defined PY3 (
        %%P -c "import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)" >nul 2>&1
        if not errorlevel 1 set PY3=%%P
    )
)
if not defined PY3 (
    echo ERROR: Python 3.8 or later is needed to fetch the prebuilt libraries
    echo   ^(tools\prebuilts.py^). Install it or add it to PATH.
    exit /b 1
)

%PY3% tools\prebuilts.py fetch win32-x64
if errorlevel 1 (
    echo.
    echo ERROR: Fetching the prebuilt libraries failed.
    exit /b 1
)

set LIBS_OK=1
for %%L in (libeay32.lib ssleay32.lib libcurl_a.lib sicudt.lib sicuuc.lib sicuin.lib sicule.lib siculx.lib) do (
    if not exist "%PREBUILT_WIN_DIR%\%%L" set LIBS_OK=0
)
if "%LIBS_OK%"=="0" (
    echo ERROR: Required prebuilt x64 libraries missing from %PREBUILT_WIN_DIR%
    exit /b 1
)
echo Prebuilt x64 libraries are in %PREBUILT_WIN_DIR%.
echo.

REM ---------------------------------------------------------------------------
REM Step 4: Patch fetch-libraries.sh to skip dead online downloads
REM ---------------------------------------------------------------------------
echo === STEP 4: Patching fetch-libraries.sh ===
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
REM Step 5: Locate Python and Perl
REM ---------------------------------------------------------------------------
echo === STEP 5: Checking build tools ===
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
echo.

REM ---------------------------------------------------------------------------
REM Step 6: Run GYP to generate Visual Studio solution
REM ---------------------------------------------------------------------------
echo === STEP 6: GYP configuration ===
echo.

REM Create build output directory
mkdir "%BUILD_DIR%" 2>nul

echo Running GYP to generate Visual Studio solution...
echo.

REM Invoke GYP directly (7.4.1 has no config.py, so we call gyp_main.py)
REM Using -Gmsvs_version=2015 because 7.4.1's GYP does not support 2017.
REM VS 2017 BuildTools can build VS 2015 format projects.
set GYP_ARGS=--format=msvs --depth=. --generator-output=%BUILD_DIR% -Gmsvs_version=2015 -DOS=win -Dperl=%PERL% -Dtarget_arch=x64 livecode.gyp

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
REM Step 7: Build with MSBuild
REM ---------------------------------------------------------------------------
echo === STEP 7: Building with MSBuild ===
echo.

set MSBUILD_PLATFORM=x64

echo Configuration: %BUILDTYPE%
echo Platform:      %MSBUILD_PLATFORM%
echo Target:        development ^(produces xt7a.exe^)
echo.

REM Build the solution (no /t: flag - building solution builds all projects
REM including the 'development' project that produces xt7a.exe)
msbuild "%BUILD_DIR%\livecode.sln" ^
    /fl /flp:logfile=build_errors.log /flp:Verbosity=normal /nologo /m:1 ^
    /p:Configuration=%BUILDTYPE% ^
    /p:Platform=%MSBUILD_PLATFORM%

set BUILD_EXIT=%ERRORLEVEL%

echo.
if "%BUILD_EXIT%"=="0" (
    echo ============================================================
    echo  BUILD SUCCEEDED
    echo  Output: %BUILD_DIR%\win-x64-bin\xt7a.exe
    echo ============================================================
) else (
    echo ============================================================
    echo  BUILD FAILED ^(exit code %BUILD_EXIT%^)
    echo  Check build log: build_errors.log
    echo ============================================================
)

exit /b %BUILD_EXIT%
