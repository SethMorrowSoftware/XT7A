@echo off
setlocal enabledelayedexpansion

REM ============================================================================
REM build-win-32-and-64.bat
REM
REM Definitive build script for LiveCode Community 7.4.1 on Windows.
REM
REM Builds BOTH 32-bit (x86) and 64-bit (x86_64) versions:
REM   - 32-bit IDE + standalone + externals
REM   - 64-bit IDE + standalone + externals
REM
REM Keeps everything separate:
REM   - 32-bit project files:  build-win-x86\livecode\
REM   - 64-bit project files:  _build\livecode\
REM   - 32-bit output:         build-win-x86\livecode\Release\
REM   - 64-bit output:         _build\livecode\Release\
REM
REM Deploys to Runtime folder:
REM   Runtime\Windows\x86-32\  (updated standalone + externals)
REM   Runtime\Windows\x86-64\  (updated standalone + externals)
REM   Also deploys 64-bit IDE to the LCC7 deployment folder.
REM
REM Prerequisites:
REM   - Visual Studio 2017 BuildTools
REM   - Python 2.7 at C:\Python27
REM   - ActivePerl at C:\Users\user\AppData\Local\activestate\cache\bin
REM   - Git Bash at C:\Program Files\Git\bin\bash.exe
REM   - 32-bit and 64-bit prebuilt libraries already staged
REM ============================================================================

set "SCRIPT_DIR=%~dp0"
set "X86_BUILD_DIR=%SCRIPT_DIR%build-win-x86"
set "X64_BUILD_DIR=%SCRIPT_DIR%_build"
set "X86_RELEASE=%X86_BUILD_DIR%\livecode\Release"
set "X64_RELEASE=%X64_BUILD_DIR%\livecode\Release"
set "FIRSTBUILD=%SCRIPT_DIR%firstbuild"

REM Deployment folder
set "DEPLOY_ROOT=C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\Runtime\Windows"
set "DEPLOY_X86_32=%DEPLOY_ROOT%\x86-32"
set "DEPLOY_X86_64=%DEPLOY_ROOT%\x86-64"

set "VCVARS=C:\Progra~2\Microsoft Visual Studio\2017\BuildTools\VC\Auxiliary\Build\vcvarsall.bat"

echo.
echo ====================================
echo   LIVECODE UNIFIED BUILD (x86 + x64)
echo ====================================
echo.

REM ============================================================================
REM PART 1: BUILD 32-BIT (x86)
REM ============================================================================
echo === [1/4] Setting up x86 MSVC environment ===
call "%VCVARS%" x86
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to set up x86 build environment
    exit /b 1
)

REM Patch 32-bit server project to add wldap32.lib (needed by libcurl_a.lib for LDAP)
if exist "%X86_BUILD_DIR%\livecode\engine\server.vcxproj" (
    findstr /c:"wldap32.lib" "%X86_BUILD_DIR%\livecode\engine\server.vcxproj" >nul 2>&1
    if !ERRORLEVEL! neq 0 (
        powershell -Command "(Get-Content '%X86_BUILD_DIR%\livecode\engine\server.vcxproj') -replace 'ws2_32.lib;', 'ws2_32.lib;wldap32.lib;' | Set-Content '%X86_BUILD_DIR%\livecode\engine\server.vcxproj'"
        echo Patched server.vcxproj: added wldap32.lib
    )
)

echo.
echo === [2/4] Building 32-bit LiveCode (Release) ===
echo Solution: %X86_BUILD_DIR%\livecode\livecode.sln
echo Output:   %X86_RELEASE%\
echo.

cd /d "%X86_BUILD_DIR%"
msbuild livecode\livecode.sln /t:Rebuild /fl /flp:Verbosity=normal /nologo /p:Configuration=Release /p:Platform=Win32 /m:1
set "X86_EXIT=!ERRORLEVEL!"
cd /d "%SCRIPT_DIR%"

if !X86_EXIT! neq 0 (
    echo ERROR: 32-bit build failed (exit !X86_EXIT!)
    exit /b !X86_EXIT!
)

echo.
echo 32-bit build outputs:
dir /b "%X86_RELEASE%\*.exe" 2>nul
dir /b "%X86_RELEASE%\*.dll" 2>nul

REM Save 32-bit outputs to firstbuild folder before 64-bit build
echo.
echo Moving 32-bit outputs to firstbuild folder...
if exist "%FIRSTBUILD%" rmdir /S /Q "%FIRSTBUILD%"
mkdir "%FIRSTBUILD%" 2>nul
for %%F in ("%X86_RELEASE%\*.exe" "%X86_RELEASE%\*.dll") do (
    copy /Y "%%F" "%FIRSTBUILD%\%%~nxF" >nul
)
echo   Saved to: %FIRSTBUILD%
dir /b "%FIRSTBUILD%\*.exe" 2>nul
dir /b "%FIRSTBUILD%\*.dll" 2>nul

REM ============================================================================
REM PART 2: BUILD 64-BIT (x86_64)
REM ============================================================================
echo.
echo === [3/4] Setting up x64 MSVC environment ===
call "%VCVARS%" x64
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to set up x64 build environment
    exit /b 1
)

REM Add Perl to PATH (needed by encode_errors custom build step)
set "PATH=%PATH%;C:\Users\user\AppData\Local\activestate\cache\bin"

echo.
echo === [4/4] Building 64-bit LiveCode (Release) ===
echo Solution: %X64_BUILD_DIR%\livecode\livecode.sln
echo Output:   %X64_RELEASE%\
echo.

cd /d "%X64_BUILD_DIR%"
msbuild livecode\livecode.sln /t:Rebuild /fl /flp:Verbosity=normal /nologo /p:Configuration=Release /p:Platform=x64 /m:1
set "X64_EXIT=!ERRORLEVEL!"
cd /d "%SCRIPT_DIR%"

if !X64_EXIT! neq 0 (
    echo ERROR: 64-bit build failed (exit !X64_EXIT!)
    exit /b !X64_EXIT!
)

echo.
echo 64-bit build outputs:
dir /b "%X64_RELEASE%\*.exe" 2>nul
dir /b "%X64_RELEASE%\*.dll" 2>nul

REM ============================================================================
REM PART 3: DEPLOY TO RUNTIME FOLDER
REM ============================================================================
echo.
echo ====================================
echo   DEPLOYING TO RUNTIME FOLDER
echo ====================================
echo.

REM --- Deploy x86-32 ---
echo Deploying x86-32...
mkdir "%DEPLOY_X86_32%" 2>nul

REM Standalone (named "Standalone" without extension, as per LiveCode convention)
if exist "%X86_RELEASE%\standalone-community.exe" (
    copy /Y "%X86_RELEASE%\standalone-community.exe" "%DEPLOY_X86_32%\Standalone" >nul
    echo   Standalone: updated
) else (
    echo   WARNING: standalone-community.exe not found
)

REM Externals
mkdir "%DEPLOY_X86_32%\Externals" 2>nul
for %%E in (revbrowser.dll revdb.dll revfont.dll revspeech.dll revvideograbber.dll revxml.dll revzip.dll) do (
    if exist "%X86_RELEASE%\%%E" (
        copy /Y "%X86_RELEASE%\%%E" "%DEPLOY_X86_32%\Externals\%%E" >nul
        echo   External: %%E
    )
)

REM Database Drivers
mkdir "%DEPLOY_X86_32%\Externals\Database Drivers" 2>nul
for %%D in (dbmysql.dll dbodbc.dll dbpostgresql.dll dbsqlite.dll) do (
    if exist "%X86_RELEASE%\%%D" (
        copy /Y "%X86_RELEASE%\%%D" "%DEPLOY_X86_32%\Externals\Database Drivers\%%D" >nul
        echo   DB Driver: %%D
    )
)

REM CEF process
if exist "%X86_RELEASE%\revbrowser-cefprocess.exe" (
    mkdir "%DEPLOY_X86_32%\Externals\CEF" 2>nul
    copy /Y "%X86_RELEASE%\revbrowser-cefprocess.exe" "%DEPLOY_X86_32%\Externals\CEF\revbrowser-cefprocess.exe" >nul
    echo   CEF process: updated
)

REM Support
mkdir "%DEPLOY_X86_32%\Support" 2>nul
for %%S in (revpdfprinter.dll revsecurity.dll) do (
    if exist "%X86_RELEASE%\%%S" (
        copy /Y "%X86_RELEASE%\%%S" "%DEPLOY_X86_32%\Support\%%S" >nul
        echo   Support: %%S
    )
)

REM --- Deploy x86-64 ---
echo.
echo Deploying x86-64...
mkdir "%DEPLOY_X86_64%" 2>nul

REM Standalone (named "Standalone.exe" for 64-bit)
if exist "%X64_RELEASE%\standalone-community.exe" (
    copy /Y "%X64_RELEASE%\standalone-community.exe" "%DEPLOY_X86_64%\Standalone.exe" >nul
    echo   Standalone.exe: updated
) else (
    echo   WARNING: standalone-community.exe not found
)

REM IDE (64-bit) - replace the main LiveCode-Community.exe
set "DEPLOY_IDE=C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\LiveCode-Community.exe"
if exist "%X64_RELEASE%\xt7a.exe" (
    copy /Y "%X64_RELEASE%\xt7a.exe" "%DEPLOY_IDE%" >nul
    echo   IDE (LiveCode-Community.exe): updated
) else (
    echo   WARNING: 64-bit xt7a.exe not found
)

REM Externals
mkdir "%DEPLOY_X86_64%\Externals" 2>nul
for %%E in (revbrowser.dll revdb.dll revfont.dll revspeech.dll revvideograbber.dll revxml.dll revzip.dll) do (
    if exist "%X64_RELEASE%\%%E" (
        copy /Y "%X64_RELEASE%\%%E" "%DEPLOY_X86_64%\Externals\%%E" >nul
        echo   External: %%E
    )
)

REM Database Drivers
mkdir "%DEPLOY_X86_64%\Externals\Database Drivers" 2>nul
for %%D in (dbmysql.dll dbodbc.dll dbpostgresql.dll dbsqlite.dll) do (
    if exist "%X64_RELEASE%\%%D" (
        copy /Y "%X64_RELEASE%\%%D" "%DEPLOY_X86_64%\Externals\Database Drivers\%%D" >nul
        echo   DB Driver: %%D
    )
)

REM CEF process
if exist "%X64_RELEASE%\revbrowser-cefprocess.exe" (
    mkdir "%DEPLOY_X86_64%\Externals\CEF" 2>nul
    copy /Y "%X64_RELEASE%\revbrowser-cefprocess.exe" "%DEPLOY_X86_64%\Externals\CEF\revbrowser-cefprocess.exe" >nul
    echo   CEF process: updated
)

REM Support
mkdir "%DEPLOY_X86_64%\Support" 2>nul
for %%S in (revpdfprinter.dll revsecurity.dll) do (
    if exist "%X64_RELEASE%\%%S" (
        copy /Y "%X64_RELEASE%\%%S" "%DEPLOY_X86_64%\Support\%%S" >nul
        echo   Support: %%S
    )
)

REM Copy manifest templates from x86-32 to x86-64 if not present
for %%M in (w32-manifest-template-dpiaware.xml w32-manifest-template-trustinfo.xml w32-manifest-template.xml) do (
    if not exist "%DEPLOY_X86_64%\%%M" (
        if exist "%DEPLOY_X86_32%\%%M" (
            copy /Y "%DEPLOY_X86_32%\%%M" "%DEPLOY_X86_64%\%%M" >nul
            echo   Manifest: %%M
        )
    )
)

REM Copy Externals.txt from x86-32 to x86-64 if not present
if not exist "%DEPLOY_X86_64%\Externals\Externals.txt" (
    if exist "%DEPLOY_X86_32%\Externals\Externals.txt" (
        copy /Y "%DEPLOY_X86_32%\Externals\Externals.txt" "%DEPLOY_X86_64%\Externals\Externals.txt" >nul
        echo   Externals.txt: copied
    )
)

REM Copy Database Drivers.txt from x86-32 to x86-64 if not present
if not exist "%DEPLOY_X86_64%\Externals\Database Drivers\Database Drivers.txt" (
    if exist "%DEPLOY_X86_32%\Externals\Database Drivers\Database Drivers.txt" (
        copy /Y "%DEPLOY_X86_32%\Externals\Database Drivers\Database Drivers.txt" "%DEPLOY_X86_64%\Externals\Database Drivers\Database Drivers.txt" >nul
        echo   Database Drivers.txt: copied
    )
)

REM Copy Sample Icons from x86-32 to x86-64 if not present
if not exist "%DEPLOY_X86_64%\Support\Sample Icons" (
    if exist "%DEPLOY_X86_32%\Support\Sample Icons" (
        xcopy /E /I /Y "%DEPLOY_X86_32%\Support\Sample Icons" "%DEPLOY_X86_64%\Support\Sample Icons" >nul
        echo   Sample Icons: copied
    )
)

REM Copy CEF data files from x86-32 to x86-64 if not present
if not exist "%DEPLOY_X86_64%\Externals\CEF\libcef.dll" (
    if exist "%DEPLOY_X86_32%\Externals\CEF\libcef.dll" (
        echo   WARNING: x86-64 CEF DLLs not built, copying x86-32 CEF files as placeholder
        xcopy /E /I /Y "%DEPLOY_X86_32%\Externals\CEF" "%DEPLOY_X86_64%\Externals\CEF" >nul
    )
)

REM ============================================================================
REM SUMMARY
REM ============================================================================
echo.
echo ====================================
echo   BUILD COMPLETE
echo ====================================
echo.
echo 32-bit (x86):
echo   Build dir:   %X86_BUILD_DIR%\livecode\
echo   Output:      %X86_RELEASE%\
echo   Firstbuild:  %FIRSTBUILD%\
echo   IDE:         %FIRSTBUILD%\xt7a.exe
echo   Standalone:  %DEPLOY_X86_32%\Standalone
echo.
echo 64-bit (x86_64):
echo   Build dir:   %X64_BUILD_DIR%\livecode\
echo   Output:      %X64_RELEASE%\
echo   IDE:         %X64_RELEASE%\xt7a.exe
echo   Deployed:    %DEPLOY_IDE%
echo   Standalone:  %DEPLOY_X86_64%\Standalone.exe
echo.
echo Runtime folder structure:
dir /b "%DEPLOY_ROOT%"
echo.
echo x86-32 contents:
dir /b "%DEPLOY_X86_32%"
echo.
echo x86-64 contents:
dir /b "%DEPLOY_X86_64%"
echo.
echo === build-win-32-and-64.bat finished ===

cd /d "%SCRIPT_DIR%"
