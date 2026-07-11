# Build patched obs-ffmpeg.dll from OBS 32.1.2 + patch.
# Output: dist/obs-ffmpeg.dll

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Patch = Join-Path $Root "patches\obs-ffmpeg-stop-crash.patch"
$ObsDir = Join-Path $Root ".build\obs-studio"
$BuildDir = Join-Path $ObsDir "build"
$DistDir = Join-Path $Root "dist"
$ObsTag = "32.1.2"

$env:Path = "C:\Program Files\CMake\bin;" + $env:Path

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Git is required."
}
if (-not (Get-Command cmake -ErrorAction SilentlyContinue)) {
    throw "CMake is required. Install: winget install Kitware.CMake"
}

if (-not (Test-Path $ObsDir)) {
    Write-Host "==> Cloning OBS Studio $ObsTag..."
    New-Item -ItemType Directory -Force -Path (Split-Path $ObsDir) | Out-Null
    git clone --depth 1 --branch $ObsTag https://github.com/obsproject/obs-studio.git $ObsDir
    Set-Location $ObsDir
    git submodule update --init --depth 1 plugins/obs-browser plugins/obs-websocket
    git submodule update --init --depth 1 deps/libdshowcapture/src
    Set-Location $Root
}

Set-Location $ObsDir
Write-Host "==> Applying patch..."
git checkout -- plugins/obs-ffmpeg/obs-ffmpeg-output.c plugins/obs-ffmpeg/obs-ffmpeg-output.h 2>$null
git apply --check $Patch
git apply $Patch

Write-Host "==> Configuring (first run downloads ~1GB deps)..."
cmake -S $ObsDir -B $BuildDir -G "Visual Studio 17 2022" -A x64 `
    -DENABLE_UI=OFF -DENABLE_SCRIPTING=OFF -DENABLE_BROWSER=OFF -DENABLE_HEVC=ON

Write-Host "==> Building obs-ffmpeg..."
cmake --build $BuildDir --config Release --target obs-ffmpeg --parallel

$BuiltDll = Join-Path $BuildDir "plugins\obs-ffmpeg\Release\obs-ffmpeg.dll"
if (-not (Test-Path $BuiltDll)) {
    $BuiltDll = Get-ChildItem -Path (Join-Path $BuildDir "plugins\obs-ffmpeg") -Filter obs-ffmpeg.dll -Recurse |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not (Test-Path $BuiltDll)) {
    throw "Built obs-ffmpeg.dll not found."
}

New-Item -ItemType Directory -Force -Path $DistDir | Out-Null
Copy-Item $BuiltDll (Join-Path $DistDir "obs-ffmpeg.dll") -Force
Write-Host "==> Done: $DistDir\obs-ffmpeg.dll ($((Get-Item $BuiltDll).Length) bytes)"
Set-Location $Root
