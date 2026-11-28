<#
.SYNOPSIS
    Windows setup helper for OpenSR (analogue of opensr_setup.sh).

.DESCRIPTION
    Prepares game data, decodes DAT files, stages runtime DLLs/plugins for the
    demo and tools, and optionally builds/installs Spix + AnyRPC + GTest.

    Run from the repository root or pass -RepoRoot explicitly.

.PARAMETER Target
    all, data, datfiles, tools, demo, test, spix (default: all)

.PARAMETER Assets
    Path to unpacked SR2 assets (the directory containing DATA, CFG, Music).
    Default: <repo>\..\SR2Image

.PARAMETER Language
    Rus or Eng (default: Rus)

.PARAMETER BuildDir
    CMake build directory, relative to the repo or absolute (default: build)

.PARAMETER BuildType
    Debug, Release, RelWithDebInfo or MinSizeRel (default: Debug)

.PARAMETER QtDir
    Qt msvc2022_64 directory. Auto-detected under C:\Qt when omitted.

.PARAMETER OpenALDir
    OpenAL Soft SDK directory. Auto-detected under C:\ when omitted.

.PARAMETER Mpg123Dir
    mpg123 binary directory (contains libmpg123-0.dll). Auto-detected.

.PARAMETER InstallDir
    Local prefix for Spix/AnyRPC/GTest (default: deps-install)

.PARAMETER RepoRoot
    Repository root. Defaults to the directory containing this script.

.PARAMETER Help
    Show the full script help and exit without performing any setup.

.EXAMPLE
    .\opensr_setup.ps1 -Target demo

.EXAMPLE
    .\opensr_setup.ps1 -Target all -Assets C:\SR2 -Language Eng

.EXAMPLE
    .\opensr_setup.ps1 -Target spix -BuildType Debug

.EXAMPLE
    .\opensr_setup.ps1 -Target test

.EXAMPLE
    .\opensr_setup.ps1 -Help
#>
[CmdletBinding()]
param(
    [ValidateSet('all', 'data', 'datfiles', 'tools', 'demo', 'test', 'spix')]
    [string]$Target = 'all',

    [string]$Assets = '',

    [ValidateSet('Rus', 'Eng')]
    [string]$Language = 'Rus',

    [string]$BuildDir = 'build',

    [ValidateSet('Debug', 'Release', 'RelWithDebInfo', 'MinSizeRel')]
    [string]$BuildType = 'Debug',

    [string]$QtDir = '',
    [string]$OpenALDir = '',
    [string]$Mpg123Dir = '',
    [string]$InstallDir = 'deps-install',

    [string]$RepoRoot = '',

    [switch]$Help
)

if ($Help) {
    Get-Help $PSCommandPath -Full
    exit 0
}

$ErrorActionPreference = 'Stop'

if (-not $RepoRoot) {
    if ($PSScriptRoot) {
        $RepoRoot = $PSScriptRoot
    }
    else {
        $RepoRoot = (Get-Location).Path
    }
}
$RepoRoot = (Resolve-Path -LiteralPath $RepoRoot).Path

function Resolve-FromRepo([string]$Path) {
    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $Path))
}

$BuildPath = Resolve-FromRepo $BuildDir
$InstallPath = Resolve-FromRepo $InstallDir
$DataDir = Join-Path $RepoRoot 'data'
$DatConvert = Join-Path $BuildPath 'tools/DATTools/opensr-dat-convert.exe'
$DatJson = Join-Path $BuildPath 'tools/DATTools/opensr-dat-json.exe'
$ImagePlugin = Join-Path $BuildPath 'ImagePlugin/QtOpenSRImagePlugin.dll'

function Write-Info([string]$Message) {
    Write-Host "[INFO] $Message" -ForegroundColor Green
}

function Write-Warn([string]$Message) {
    Write-Host "[WARN] $Message" -ForegroundColor Yellow
}

function Write-Err([string]$Message) {
    Write-Host "[ERROR] $Message" -ForegroundColor Red
    exit 1
}

function Ensure-Dir([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
}

function Test-OpenALDir([string]$Dir) {
    return (Test-Path -LiteralPath (Join-Path $Dir 'include/AL/al.h')) -and
           (Test-Path -LiteralPath (Join-Path $Dir 'libs/Win64/OpenAL32.lib'))
}

function Find-OpenALDir {
    if ($OpenALDir) {
        $resolved = Resolve-FromRepo $OpenALDir
        if (-not (Test-OpenALDir $resolved)) {
            Write-Err "Invalid OpenAL SDK directory: $resolved (expected include/AL/al.h and libs/Win64/OpenAL32.lib)"
        }
        return $resolved
    }

    $roots = @('C:\', $env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    $candidates = @()
    foreach ($root in $roots) {
        $candidates += Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like '*openal*' -or $_.Name -like '*OpenAL*' }
    }
    $found = $candidates | Where-Object { Test-OpenALDir $_.FullName } | Sort-Object Name -Descending | Select-Object -First 1
    if (-not $found) {
        Write-Err "OpenAL Soft SDK not found. Pass -OpenALDir <path> (must contain include/AL and libs/Win64/OpenAL32.lib)."
    }
    return $found.FullName
}

function Test-Mpg123Dir([string]$Dir) {
    return Test-Path -LiteralPath (Join-Path $Dir 'libmpg123-0.dll')
}

function Find-Mpg123Dir {
    if ($Mpg123Dir) {
        $resolved = Resolve-FromRepo $Mpg123Dir
        if (-not (Test-Mpg123Dir $resolved)) {
            Write-Err "Invalid mpg123 directory: $resolved (expected libmpg123-0.dll)"
        }
        return $resolved
    }

    $roots = @('C:\', $env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ -and (Test-Path -LiteralPath $_) }
    $candidates = @()
    foreach ($root in $roots) {
        $candidates += Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -like '*mpg123*' }
    }
    $found = $candidates | Where-Object { Test-Mpg123Dir $_.FullName } | Sort-Object Name -Descending | Select-Object -First 1
    if ($found) {
        return $found.FullName
    }
    return ''
}

function Test-QtDir([string]$Dir) {
    return Test-Path -LiteralPath (Join-Path $Dir 'bin/windeployqt.exe')
}

function Find-QtDir {
    if ($QtDir) {
        $resolved = Resolve-FromRepo $QtDir
        if (-not (Test-QtDir $resolved)) {
            Write-Err "Invalid Qt directory: $resolved (expected bin/windeployqt.exe)"
        }
        return $resolved
    }

    $qtRoot = 'C:\Qt'
    if (-not (Test-Path -LiteralPath $qtRoot)) {
        Write-Err "Qt not found. Pass -QtDir <C:\Qt\6.x\msvc2022_64>."
    }

    $found = Get-ChildItem -LiteralPath $qtRoot -Directory -ErrorAction SilentlyContinue |
        ForEach-Object {
            $kit = Join-Path $_.FullName 'msvc2022_64'
            if (Test-QtDir $kit) {
                [pscustomobject]@{
                    Version = $_.Name
                    Path    = $kit
                }
            }
        } |
        Sort-Object { try { [version]$_.Version } catch { [version]'0.0.0' } } -Descending |
        Select-Object -First 1

    if (-not $found) {
        Write-Err "No Qt msvc2022_64 kit found under $qtRoot. Pass -QtDir."
    }
    return $found.Path
}

function Get-VsDevCmd {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) {
        Write-Err "vswhere.exe not found; install Visual Studio with the C++ workload."
    }
    $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vsPath) {
        Write-Err "Visual Studio C++ toolset not found."
    }
    $vcvars = Join-Path $vsPath 'VC/Auxiliary/Build/vcvars64.bat'
    if (-not (Test-Path -LiteralPath $vcvars)) {
        Write-Err "vcvars64.bat not found under $vsPath"
    }
    return $vcvars
}

function Invoke-MsvcCommand([string]$Command, [string]$WorkDir = $RepoRoot) {
    $vcvars = Get-VsDevCmd
    $scriptPath = [System.IO.Path]::GetTempFileName() + '.cmd'
    $content = @"
@echo off
call "$vcvars" >nul
cd /d "$WorkDir"
$Command
"@
    Set-Content -LiteralPath $scriptPath -Value $content -Encoding ASCII
    try {
        & cmd.exe /c $scriptPath
        if ($LASTEXITCODE -ne 0) {
            Write-Err "Command failed (exit $LASTEXITCODE): $Command"
        }
    }
    finally {
        Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue
    }
}

function Link-File([string]$Source, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Force
    }
    try {
        New-Item -ItemType HardLink -Path $Destination -Target $Source -ErrorAction Stop | Out-Null
        return
    }
    catch { }
    try {
        New-Item -ItemType SymbolicLink -Path $Destination -Target $Source -ErrorAction Stop | Out-Null
        return
    }
    catch { }
    Copy-Item -LiteralPath $Source -Destination $Destination -Force
}

function Link-Dir([string]$Source, [string]$Destination) {
    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Recurse -Force
    }
    try {
        New-Item -ItemType Junction -Path $Destination -Target $Source -ErrorAction Stop | Out-Null
        return
    }
    catch { }
    try {
        New-Item -ItemType SymbolicLink -Path $Destination -Target $Source -ErrorAction Stop | Out-Null
        return
    }
    catch { }
    Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force
}

function Create-DataLinks {
    if (-not $Assets) {
        $Assets = Join-Path (Split-Path -Parent $RepoRoot) 'SR2Image'
    }
    $assetsPath = Resolve-FromRepo $Assets
    if (-not (Test-Path -LiteralPath $assetsPath)) {
        Write-Err "Assets directory not found: $assetsPath. Pass -Assets <path>."
    }

    $assetsData = Join-Path $assetsPath 'DATA'
    if (-not (Test-Path -LiteralPath $assetsData)) {
        Write-Err "DATA directory not found: $assetsData"
    }

    Ensure-Dir $DataDir

    Write-Info "Linking .pkg files from $assetsData"
    $packages = Get-ChildItem -LiteralPath $assetsData -Recurse -File -Filter '*.pkg'
    if (-not $packages) {
        Write-Warn "No .pkg files found in $assetsData"
    }
    foreach ($package in $packages) {
        Link-File $package.FullName (Join-Path $DataDir $package.Name)
    }

    $assetsMusic = Join-Path $assetsPath 'Music'
    if (Test-Path -LiteralPath $assetsMusic) {
        Write-Info "Linking Music directory"
        Link-Dir $assetsMusic (Join-Path $DataDir 'Music')
    }
    else {
        Write-Warn "Music directory not found: $assetsMusic"
    }

    Write-Info "Data links created successfully."
}

function Process-DatFiles {
    if (-not $Assets) {
        $Assets = Join-Path (Split-Path -Parent $RepoRoot) 'SR2Image'
    }
    $assetsPath = Resolve-FromRepo $Assets
    if (-not (Test-Path -LiteralPath $assetsPath)) {
        Write-Err "Assets directory not found: $assetsPath. Pass -Assets <path>."
    }

    if (-not (Test-Path -LiteralPath $DatConvert)) {
        Write-Err "opensr-dat-convert not found: $DatConvert. Build DATTools first."
    }
    if (-not (Test-Path -LiteralPath $DatJson)) {
        Write-Err "opensr-dat-json not found: $DatJson. Build DATTools first."
    }

    $cfg = Join-Path $assetsPath 'CFG'
    $langFile = $Language
    if (-not (Test-Path -LiteralPath (Join-Path $cfg "$langFile.dat"))) {
        $fallback = if ($Language -eq 'Rus') { 'Eng' } else { 'Rus' }
        Write-Warn "$langFile.dat not found, trying fallback: $fallback.dat"
        $langFile = $fallback
        if (-not (Test-Path -LiteralPath (Join-Path $cfg "$langFile.dat"))) {
            Write-Err "Neither $Language.dat nor $fallback.dat found in $cfg"
        }
    }

    Ensure-Dir $DataDir
    $langLower = $langFile.ToLowerInvariant()

    $oldPath = $env:PATH
    $env:PATH = "$(Join-Path $BuildPath 'Ranger');$env:PATH"
    try {
        Write-Info "Decoding DAT files"
        & $DatConvert hd (Join-Path $cfg 'CacheData.dat') (Join-Path $DataDir 'CacheData.dat')
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to decode CacheData.dat" }

        & $DatConvert d (Join-Path $cfg "$langFile.dat") (Join-Path $DataDir "$langLower.dat")
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to decode $langFile.dat" }

        & $DatConvert d (Join-Path $cfg 'Main.dat') (Join-Path $DataDir 'main.dat')
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to decode Main.dat" }

        Write-Info "Converting DAT files to JSON"
        & $DatJson d2j (Join-Path $DataDir 'main.dat') (Join-Path $DataDir 'main.json')
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to convert main.dat to JSON" }

        & $DatJson d2j (Join-Path $DataDir 'CacheData.dat') (Join-Path $DataDir 'CacheData.json')
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to convert CacheData.dat to JSON" }

        & $DatJson d2j (Join-Path $DataDir "$langLower.dat") (Join-Path $DataDir "$langLower.json")
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to convert $langLower.dat to JSON" }
    }
    finally {
        $env:PATH = $oldPath
    }

    Write-Info "DAT files processed successfully."
}

function Invoke-WindeployQt([string]$Exe) {
    if (-not (Test-Path -LiteralPath $Exe)) {
        Write-Warn "Executable not found, skipping windeployqt: $Exe"
        return
    }
    $qt = Find-QtDir
    $windeployqt = Join-Path $qt 'bin/windeployqt.exe'
    $mode = if ($BuildType -eq 'Debug') { '--debug' } else { '--release' }
    # Without --qmldir windeployqt cannot see the imports used by the QML in
    # qml.qrc, so QtQuick.Window/Controls etc. would not be deployed.
    $qmlDir = Join-Path $RepoRoot 'QML'
    $deployArgs = @($mode, '--no-translations')
    if (Test-Path -LiteralPath $qmlDir) {
        $deployArgs += @('--qmldir', $qmlDir)
    }
    else {
        Write-Warn "QML source directory not found: $qmlDir (QML modules may be missing)"
    }
    $oldPath = $env:PATH
    $env:PATH = "$(Join-Path $qt 'bin');$env:PATH"
    try {
        Write-Info "Deploying Qt runtime for $(Split-Path -Leaf $Exe)"
        & $windeployqt @deployArgs $Exe
        if ($LASTEXITCODE -ne 0) {
            Write-Warn "windeployqt returned $LASTEXITCODE for $Exe"
        }
    }
    finally {
        $env:PATH = $oldPath
    }
}

function Copy-RuntimeDeps([string]$Destination) {
    Ensure-Dir $Destination

    $required = @(
        @{ Name = 'engine.dll'; Path = Join-Path $BuildPath 'Engine/engine.dll' },
        @{ Name = 'world.dll'; Path = Join-Path $BuildPath 'World/world.dll' },
        @{ Name = 'RangerQt.dll'; Path = Join-Path $BuildPath 'Ranger/RangerQt.dll' },
        @{ Name = 'QM.dll'; Path = Join-Path $BuildPath 'QM/QM.dll' }
    )
    foreach ($item in $required) {
        if (-not (Test-Path -LiteralPath $item.Path)) {
            Write-Warn "Missing $($item.Path)"
            continue
        }
        $target = Join-Path $Destination $item.Name
        if ([System.IO.Path]::GetFullPath($item.Path) -eq [System.IO.Path]::GetFullPath($target)) {
            continue
        }
        Copy-Item -LiteralPath $item.Path -Destination $target -Force
    }

    $openal = Find-OpenALDir
    $router = Join-Path $openal 'router/Win64/OpenAL32.dll'
    $soft = Join-Path $openal 'bin/Win64/soft_oal.dll'
    if (Test-Path -LiteralPath $router) {
        Copy-Item -LiteralPath $router -Destination (Join-Path $Destination 'OpenAL32.dll') -Force
    }
    if (Test-Path -LiteralPath $soft) {
        Copy-Item -LiteralPath $soft -Destination (Join-Path $Destination 'soft_oal.dll') -Force
        if (-not (Test-Path -LiteralPath $router)) {
            Copy-Item -LiteralPath $soft -Destination (Join-Path $Destination 'OpenAL32.dll') -Force
        }
    }
    if (-not (Test-Path -LiteralPath (Join-Path $Destination 'OpenAL32.dll'))) {
        Write-Warn "OpenAL32.dll was not staged; audio may be unavailable."
    }

    $mpg = Find-Mpg123Dir
    if ($mpg) {
        Copy-Item -LiteralPath (Join-Path $mpg 'libmpg123-0.dll') -Destination (Join-Path $Destination 'mpg123.dll') -Force
    }
    else {
        Write-Warn "mpg123 not found; MP3 music will be unavailable at runtime."
    }
}

function Copy-ImagePlugin([string]$Destination) {
    if (-not (Test-Path -LiteralPath $ImagePlugin)) {
        Write-Warn "Image plugin not found: $ImagePlugin"
        return
    }
    $imageDir = Join-Path $Destination 'imageformats'
    Ensure-Dir $imageDir
    Copy-Item -LiteralPath $ImagePlugin -Destination (Join-Path $imageDir 'QtOpenSRImagePlugin.dll') -Force
}

function Setup-Demo {
    $engineDir = Join-Path $BuildPath 'Engine'
    $exe = Join-Path $engineDir 'opensr.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        Write-Err "opensr.exe not found: $exe. Build the project first."
    }

    Invoke-WindeployQt $exe
    Copy-RuntimeDeps $engineDir
    Copy-ImagePlugin $engineDir

    Write-Info "Demo runtime staged in $engineDir"
    Write-Info "Run from the repository root: $exe --test-mode"
}

function Setup-Tools {
    $tools = @(
        @{ Dir = Join-Path $BuildPath 'tools/ResourceViewer'; Exe = 'opensr-resourceviewer.exe'; Images = $true },
        @{ Dir = Join-Path $BuildPath 'tools/PlanetViewer'; Exe = 'opensr-planet-viewer.exe'; Images = $true },
        @{ Dir = Join-Path $BuildPath 'tools/QuestPlayer'; Exe = 'opensr-questplayer.exe'; Images = $false },
        @{ Dir = Join-Path $BuildPath 'tools/DATTools'; Exe = 'opensr-dat-convert.exe'; Images = $false },
        @{ Dir = Join-Path $BuildPath 'tools/DATTools'; Exe = 'opensr-dat-json.exe'; Images = $false }
    )

    foreach ($tool in $tools) {
        $exe = Join-Path $tool.Dir $tool.Exe
        if (-not (Test-Path -LiteralPath $exe)) {
            Write-Warn "Tool not built, skipping: $exe"
            continue
        }
        Invoke-WindeployQt $exe
        Copy-RuntimeDeps $tool.Dir
        if ($tool.Images) {
            Copy-ImagePlugin $tool.Dir
        }
    }

    Write-Info "Tool runtimes staged."
}

function Setup-Spix {
    $depsDir = Join-Path $RepoRoot 'deps'
    Ensure-Dir $depsDir
    Ensure-Dir $InstallPath

    $spixSrc = Join-Path $depsDir 'spix'
    $anyrpcSrc = Join-Path $depsDir 'anyrpc'
    $gtestSrc = Join-Path $depsDir 'googletest'

    if (-not (Test-Path -LiteralPath $spixSrc)) {
        Write-Info "Cloning Spix"
        & git clone --recursive https://github.com/faaxm/spix.git $spixSrc
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to clone Spix" }
    }
    if (-not (Test-Path -LiteralPath $anyrpcSrc)) {
        Write-Info "Cloning AnyRPC"
        & git clone https://github.com/sgieseking/anyrpc.git $anyrpcSrc
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to clone AnyRPC" }
    }
    if (-not (Test-Path -LiteralPath $gtestSrc)) {
        Write-Info "Cloning GTest"
        & git clone --depth 1 --branch v1.15.2 https://github.com/google/googletest.git $gtestSrc
        if ($LASTEXITCODE -ne 0) { Write-Err "Failed to clone GTest" }
    }

    $qt = Find-QtDir

    $anyrpcBuild = Join-Path $anyrpcSrc 'build-msvc'
    $anyrpcCmd = "cmake -G Ninja -S `"$anyrpcSrc`" -B `"$anyrpcBuild`" " +
                 "-DCMAKE_BUILD_TYPE=$BuildType -DCMAKE_INSTALL_PREFIX=`"$InstallPath`" " +
                 "-DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DBUILD_EXAMPLES=OFF -DBUILD_TESTS=OFF " +
                 "-DBUILD_WITH_LOG4CPLUS=OFF -DANYRPC_LIB_BUILD_SHARED=ON && " +
                 "cmake --build `"$anyrpcBuild`" --target install"
    Write-Info "Building AnyRPC ($BuildType)"
    Invoke-MsvcCommand $anyrpcCmd

    $gtestBuild = Join-Path $gtestSrc 'build-msvc'
    $gtestCmd = "cmake -G Ninja -S `"$gtestSrc`" -B `"$gtestBuild`" " +
                "-DCMAKE_BUILD_TYPE=$BuildType -DCMAKE_INSTALL_PREFIX=`"$InstallPath`" " +
                "-Dgtest_force_shared_crt=ON -DINSTALL_GTEST=ON && " +
                "cmake --build `"$gtestBuild`" --target install"
    Write-Info "Building GTest ($BuildType)"
    Invoke-MsvcCommand $gtestCmd

    $spixBuild = Join-Path $spixSrc 'build-msvc'
    $spixCmd = "cmake -G Ninja -S `"$spixSrc`" -B `"$spixBuild`" " +
               "-DCMAKE_BUILD_TYPE=$BuildType -DCMAKE_INSTALL_PREFIX=`"$InstallPath`" " +
               "-DCMAKE_PREFIX_PATH=`"$InstallPath;$qt`" " +
               "-DSPIX_QT_MAJOR=6 -DSPIX_BUILD_EXAMPLES=OFF -DSPIX_BUILD_TESTS=OFF && " +
               "cmake --build `"$spixBuild`" --target install"
    Write-Info "Building Spix ($BuildType)"
    Invoke-MsvcCommand $spixCmd

    $modulesDir = Join-Path $RepoRoot 'cmake/modules'
    Ensure-Dir $modulesDir
    $findAnyRpc = Join-Path $spixSrc 'cmake/modules/FindAnyRPC.cmake'
    if (Test-Path -LiteralPath $findAnyRpc) {
        Copy-Item -LiteralPath $findAnyRpc -Destination (Join-Path $modulesDir 'FindAnyRPC.cmake') -Force
        Write-Info "Copied FindAnyRPC.cmake to cmake/modules"
    }
    else {
        Write-Warn "FindAnyRPC.cmake not found in Spix sources"
    }

    Write-Info "Spix/AnyRPC/GTest installed to $InstallPath"
    Write-Info "Configure the project with: -DCMAKE_PREFIX_PATH=`"$InstallPath;$qt`""
}

function Invoke-Tests {
    $qt = Find-QtDir
    $engineDir = Join-Path $BuildPath 'Engine'

    if (-not (Test-Path -LiteralPath (Join-Path $engineDir 'platforms/qwindowsd.dll')) -and
        -not (Test-Path -LiteralPath (Join-Path $engineDir 'platforms/qwindows.dll'))) {
        Write-Warn "Qt platform plugins are missing; run -Target demo first to deploy them."
    }

    $oldPath = $env:PATH
    $oldPluginPath = $env:QT_PLUGIN_PATH
    $oldQmlPath = $env:QML2_IMPORT_PATH

    # The test executables live in build/tests/..., while windeployqt stages
    # Qt DLLs, platform plugins and QML modules next to build/Engine/opensr.exe.
    $env:PATH = "$engineDir;$(Join-Path $BuildPath 'Ranger');$(Join-Path $BuildPath 'QM');" +
                "$(Join-Path $BuildPath 'World');$(Join-Path $qt 'bin');" +
                "$(Join-Path $InstallPath 'lib');$(Join-Path $InstallPath 'bin');$oldPath"
    $env:QT_PLUGIN_PATH = $engineDir
    $env:QML2_IMPORT_PATH = Join-Path $engineDir 'qml'

    try {
        Write-Info "Running CTest from $BuildPath"
        & ctest --test-dir $BuildPath --output-on-failure
        if ($LASTEXITCODE -ne 0) {
            Write-Err "CTest failed with exit code $LASTEXITCODE"
        }
    }
    finally {
        $env:PATH = $oldPath
        $env:QT_PLUGIN_PATH = $oldPluginPath
        $env:QML2_IMPORT_PATH = $oldQmlPath
    }
}

try {
    switch ($Target) {
        'data' { Create-DataLinks }
        'datfiles' { Process-DatFiles }
        'tools' { Setup-Tools }
        'demo' { Setup-Demo }
        'test' { Invoke-Tests }
        'spix' { Setup-Spix }
        'all' {
            Create-DataLinks
            Process-DatFiles
            Setup-Tools
            Setup-Demo
            Invoke-Tests
        }
    }
}
catch {
    Write-Err $_.Exception.Message
}

Write-Info "Setup completed successfully."
