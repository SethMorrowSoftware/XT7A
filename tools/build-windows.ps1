<#
.SYNOPSIS
Builds the XT7-A engines and externals for Windows.

.DESCRIPTION
The same steps run on a developer's PC and in CI (.github/workflows/build-windows.yml):

  1. fetch the prebuilt OpenSSL, Curl and ICU libraries (tools/prebuilts.py)
  2. generate the Visual Studio solution with gyp (Python 3)
  3. build it with MSBuild, Visual Studio 2022's v143 toolset by default

The engines and externals land in win-<arch>-bin\ at the top of the tree.
Needs Visual Studio 2022 (or its Build Tools) with the C++ workload, Python 3.8
or later and Perl (Git for Windows' Perl is found by itself).

.EXAMPLE
tools\build-windows.ps1
tools\build-windows.ps1 -Arch x86 -Configuration Debug
tools\build-windows.ps1 -Jobs 4 -LowPriority
#>
param(
    [ValidateSet('x64', 'x86')] [string] $Arch = 'x64',
    [ValidateSet('Release', 'Debug')] [string] $Configuration = 'Release',
    [string] $Toolset = '143',
    [int] $Jobs = 0,
    [switch] $LowPriority,
    [switch] $SkipFetch
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Find-Python {
    foreach ($name in 'python', 'python3', 'py') {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue
        if ($cmd) {
            & $cmd.Source -c "import sys; sys.exit(0 if sys.version_info >= (3, 8) else 1)" 2>$null
            if ($LASTEXITCODE -eq 0) { return $cmd.Source }
        }
    }
    throw 'Python 3.8 or later is needed (gyp and tools/prebuilts.py run on it).'
}

function Find-MSBuild {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path $vswhere)) { throw 'Visual Studio 2022 or its Build Tools are not installed.' }
    $path = & $vswhere -latest -products * -requires Microsoft.Component.MSBuild -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
    if (-not $path) { throw 'MSBuild was not found by vswhere.' }
    return $path
}

# gyp's actions call "perl", and run shell scripts through util\invoke-unix.bat,
# which needs Cygwin or Git for Windows' bash and cygpath. Git for Windows'
# usr\bin has all three; it goes last on the PATH so that it shadows nothing.
$gitUsrBin = Join-Path $env:ProgramFiles 'Git\usr\bin'
$needPerl = -not (Get-Command perl -ErrorAction SilentlyContinue)
$needCygpath = -not (Get-Command cygpath -ErrorAction SilentlyContinue)
if ($needPerl -or $needCygpath) {
    if (Test-Path (Join-Path $gitUsrBin 'cygpath.exe')) {
        $env:PATH = "$env:PATH;$gitUsrBin"
    } elseif ($needPerl) {
        throw 'Perl is needed: install Strawberry Perl or Git for Windows.'
    } elseif (-not (Test-Path 'C:\Cygwin64\bin\bash.exe')) {
        throw 'A bash with cygpath is needed: install Git for Windows or Cygwin.'
    }
}

$python = Find-Python
$msbuild = Find-MSBuild
$platform = if ($Arch -eq 'x64') { 'x64' } else { 'Win32' }
$prebuiltName = "win32-$Arch"
$buildDir = "_build\win-$Arch"

Write-Host "== XT7-A Windows build: $Arch $Configuration, toolset v$Toolset"

if (-not $SkipFetch) {
    Write-Host '== Fetching prebuilt libraries'
    & $python tools/prebuilts.py fetch $prebuiltName
    if ($LASTEXITCODE -ne 0) { throw 'Fetching the prebuilt libraries failed.' }
}

Write-Host '== Generating the Visual Studio solution'
& $python gyp/gyp_main.py --format=msvs --depth=. "--generator-output=$buildDir" `
    -Gmsvs_version=2015 -DOS=win -Dperl=perl "-Dtarget_arch=$Arch" `
    "-Dmsvs_compiler_version=$Toolset" livecode.gyp
if ($LASTEXITCODE -ne 0) { throw 'gyp failed.' }

Write-Host '== Building'
$jobsArg = if ($Jobs -gt 0) { "/m:$Jobs" } else { '/m' }
$logFile = Join-Path $root "$buildDir\msbuild.log"
$msbuildArgs = @("$buildDir\livecode.sln", '/nologo', $jobsArg, "/p:Configuration=$Configuration",
          "/p:Platform=$platform", '/v:minimal', "/flp:logfile=$logFile;verbosity=normal")
$proc = Start-Process $msbuild -ArgumentList $msbuildArgs -NoNewWindow -PassThru
$null = $proc.Handle
if ($LowPriority) { $proc.PriorityClass = 'BelowNormal' }
$proc.WaitForExit()
if ($proc.ExitCode -ne 0) {
    throw "MSBuild failed with exit code $($proc.ExitCode); the log is $logFile"
}

Write-Host "== Done: win-$Arch-bin (engines are also in $buildDir\$Configuration)"
Get-ChildItem "win-$Arch-bin" -Filter *.exe | ForEach-Object { Write-Host "   $($_.Name)" }
