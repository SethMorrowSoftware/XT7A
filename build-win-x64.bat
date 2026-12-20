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
REM   2. Copies prebuilt x64 libs from 9.6.3 to thirdparty\Windows-libraries-x64
REM      (one-time copy; livecode.com download links are dead)
REM   3. Stages libs from Windows-libraries-x64 to prebuilt\lib\win32\x64
REM      (where GYP expects them)
REM   4. Creates stub libraries for ICU components not in 9.6.3
REM   5. Patches fetch-libraries.sh to skip dead online downloads
REM   6. Runs GYP to generate Visual Studio solution files
REM   7. Invokes MSBuild to build the "development" target (xt7a.exe)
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

REM 9.6.3 reference project (relative path)
set REF_963=Livecode-9.6.3\livecode

REM Build output directory
set BUILD_DIR=_build\livecode

REM Prebuilt library destination (where GYP expects them)
REM GYP target_arch=x64 maps to this directory path
set PREBUILT_WIN_DIR=prebuilt\lib\win32\x64

REM User's Windows-specific library storage
set WIN_LIB_STORE=thirdparty\Windows-libraries-x64

REM 9.6.3 prebuilt source directories
set REF_OPENSSL=%REF_963%\prebuilt\unpacked\OpenSSL\x86_64-win32-v141_static_release
set REF_CURL=%REF_963%\prebuilt\unpacked\Curl\x86_64-win32-v141_static_release
set REF_ICU=%REF_963%\prebuilt\unpacked\ICU\x86_64-win32-v141_static_release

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
set REF_963=Livecode-9.6.3\livecode
set BUILD_DIR=_build\livecode
set PREBUILT_WIN_DIR=prebuilt\lib\win32\x64
set WIN_LIB_STORE=thirdparty\Windows-libraries-x64
set REF_OPENSSL=%REF_963%\prebuilt\unpacked\OpenSSL\x86_64-win32-v141_static_release
set REF_CURL=%REF_963%\prebuilt\unpacked\Curl\x86_64-win32-v141_static_release
set REF_ICU=%REF_963%\prebuilt\unpacked\ICU\x86_64-win32-v141_static_release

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
REM Step 2: Copy prebuilt x64 libraries from 9.6.3 to Windows-libraries-x64
REM ---------------------------------------------------------------------------
echo === STEP 2: Copying prebuilt x64 libraries from 9.6.3 ===
echo.

REM Check if libraries are already in the Windows-libraries-x64 store
set NEEDS_COPY=0
if not exist "%WIN_LIB_STORE%\libeay32.lib" set NEEDS_COPY=1
if not exist "%WIN_LIB_STORE%\ssleay32.lib" set NEEDS_COPY=1
if not exist "%WIN_LIB_STORE%\libcurl_a.lib" set NEEDS_COPY=1
if not exist "%WIN_LIB_STORE%\sicudt.lib" set NEEDS_COPY=1
if not exist "%WIN_LIB_STORE%\revsecurity.def" set NEEDS_COPY=1

if "%NEEDS_COPY%"=="1" (
    echo Copying prebuilt Windows x64 libraries to %WIN_LIB_STORE%...

    REM Verify 9.6.3 reference exists
    if not exist "%REF_OPENSSL%\lib\libeay32.lib" (
        echo ERROR: 9.6.3 prebuilt libraries not found at:
        echo   %REF_OPENSSL%
        echo.
        echo Ensure the 9.6.3 project is at: %REF_963%
        exit /b 1
    )

    REM Create destination directory
    mkdir "%WIN_LIB_STORE%" 2>nul

    REM Copy OpenSSL libraries
    echo   OpenSSL:
    copy /y "%REF_OPENSSL%\lib\libeay32.lib" "%WIN_LIB_STORE%\libeay32.lib" >nul
    copy /y "%REF_OPENSSL%\lib\ssleay32.lib" "%WIN_LIB_STORE%\ssleay32.lib" >nul
    echo     libeay32.lib, ssleay32.lib

    REM Copy Curl library
    echo   Curl:
    copy /y "%REF_CURL%\lib\libcurl_a.lib" "%WIN_LIB_STORE%\libcurl_a.lib" >nul
    echo     libcurl_a.lib

    REM Copy ICU libraries
    echo   ICU:
    copy /y "%REF_ICU%\lib\sicudt.lib" "%WIN_LIB_STORE%\sicudt.lib" >nul
    copy /y "%REF_ICU%\lib\sicuin.lib" "%WIN_LIB_STORE%\sicuin.lib" >nul
    copy /y "%REF_ICU%\lib\sicuio.lib" "%WIN_LIB_STORE%\sicuio.lib" >nul
    copy /y "%REF_ICU%\lib\sicutu.lib" "%WIN_LIB_STORE%\sicutu.lib" >nul
    copy /y "%REF_ICU%\lib\sicuuc.lib" "%WIN_LIB_STORE%\sicuuc.lib" >nul
    echo     sicudt.lib, sicuin.lib, sicuio.lib, sicutu.lib, sicuuc.lib

    REM Copy revsecurity.def from 9.6.3 build output
    echo   revsecurity.def:
    set REF_REVSEC=%REF_963%\build-win-x86_64\livecode\Release\obj\global_intermediate\src\revsecurity.def
    if exist "!REF_REVSEC!" (
        copy /y "!REF_REVSEC!" "%WIN_LIB_STORE%\revsecurity.def" >nul
        echo     revsecurity.def ^(from 9.6.3 build output^)
    ) else (
        echo     WARNING: 9.6.3 revsecurity.def not found at expected path
        echo     The build may fail when linking revsecurity.dll
    )

    echo Prebuilt libraries copied to %WIN_LIB_STORE%.
) else (
    echo Prebuilt Windows x64 libraries already in %WIN_LIB_STORE%.
)
echo.

REM ---------------------------------------------------------------------------
REM Step 2b: Stage libraries from Windows-libraries-x64 to prebuilt\lib\win32\x64
REM ---------------------------------------------------------------------------
echo === STEP 2b: Staging libraries to prebuilt\lib\win32\x64 ===
echo.

mkdir "%PREBUILT_WIN_DIR%" 2>nul
copy /y "%WIN_LIB_STORE%\*.lib" "%PREBUILT_WIN_DIR%\" >nul 2>&1
if exist "%WIN_LIB_STORE%\revsecurity.def" (
    copy /y "%WIN_LIB_STORE%\revsecurity.def" "%PREBUILT_WIN_DIR%\" >nul
)
echo Libraries staged to %PREBUILT_WIN_DIR%.
echo.

REM ---------------------------------------------------------------------------
REM Step 3: Create stub libraries for ICU layout engine (not in 9.6.3)
REM ---------------------------------------------------------------------------
echo === STEP 3: Creating ICU stub libraries ===
echo.

REM ICU 67.1 removed layout engine libs (sicule, siculx) but 7.4.1 GYP expects them
set NEEDS_STUBS=0
if not exist "%PREBUILT_WIN_DIR%\sicule.lib" set NEEDS_STUBS=1
if not exist "%PREBUILT_WIN_DIR%\siculx.lib" set NEEDS_STUBS=1

if "%NEEDS_STUBS%"=="1" (
    echo Creating stub libraries for sicule.lib and siculx.lib...

    REM Create a minimal empty C file for generating stub .lib files
    echo. > "%TEMP%\_empty_stub.c"

    REM Compile to object file
    cl /c /nologo "%TEMP%\_empty_stub.c" /Fo:"%TEMP%\_empty_stub.obj" 2>nul
    if errorlevel 1 (
        echo ERROR: Failed to compile stub object file.
        del "%TEMP%\_empty_stub.c" 2>nul
        exit /b 1
    )

    REM Create stub .lib files
    lib /nologo /MACHINE:X64 "%TEMP%\_empty_stub.obj" /OUT:"%PREBUILT_WIN_DIR%\sicule.lib"
    lib /nologo /MACHINE:X64 "%TEMP%\_empty_stub.obj" /OUT:"%PREBUILT_WIN_DIR%\siculx.lib"

    REM Also copy stubs to Windows-libraries-x64 store
    copy /y "%PREBUILT_WIN_DIR%\sicule.lib" "%WIN_LIB_STORE%\" >nul 2>&1
    copy /y "%PREBUILT_WIN_DIR%\siculx.lib" "%WIN_LIB_STORE%\" >nul 2>&1

    REM Clean up temp files
    del "%TEMP%\_empty_stub.c" 2>nul
    del "%TEMP%\_empty_stub.obj" 2>nul

    echo Stub libraries created.
) else (
    echo ICU stub libraries already present.
)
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
