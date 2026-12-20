@echo off
setlocal enabledelayedexpansion

call "C:\Progra~2\Microsoft Visual Studio\2017\BuildTools\VC\Auxiliary\Build\vcvarsall.bat" x64
if !ERRORLEVEL! neq 0 (
    echo ERROR: Failed to set up x64 build environment
    exit /b 1
)

set "PATH=%PATH%;C:\Users\user\AppData\Local\activestate\cache\bin"

cd /d "%~dp0_build"
msbuild livecode\livecode.sln /t:Rebuild /fl /flp:Verbosity=normal /nologo /p:Configuration=Release /p:Platform=x64 /m:1
set "X64_EXIT=!ERRORLEVEL!"
cd /d "%~dp0"

if !X64_EXIT! neq 0 (
    echo ERROR: 64-bit build failed (exit !X64_EXIT!)
    exit /b !X64_EXIT!
)

echo.
echo 64-bit build outputs:
dir /b "%~dp0_build\livecode\Release\*.exe" 2>nul

REM Deploy standalone
copy /Y "%~dp0_build\livecode\Release\standalone-community.exe" "C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\Runtime\Windows\x86-64\Standalone.exe" >nul
echo   Standalone.exe: deployed

REM Deploy IDE
copy /Y "%~dp0_build\livecode\Release\xt7a.exe" "C:\Users\user\Desktop\LCC7\LiveCode Community 7.1.4\LiveCode-Community.exe" >nul
echo   IDE: deployed

echo.
echo === 64-bit rebuild complete ===

REM Clean up generated IDE log (not needed after build)
if exist "%~dp0ide\environment_log.txt" del /q "%~dp0ide\environment_log.txt" >nul 2>nul
