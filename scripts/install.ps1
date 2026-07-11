# Install dist/obs-ffmpeg.dll into OBS. Run as Administrator. Close OBS first.

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$Source = Join-Path $Root "dist\obs-ffmpeg.dll"
$Target = "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll"
$Backup = "C:\Program Files\obs-studio\obs-plugins\64bit\obs-ffmpeg.dll.bak"

if (Get-Process obs64 -ErrorAction SilentlyContinue) {
    throw "Close OBS first, then run this script again."
}
if (-not (Test-Path $Source)) {
    throw "Missing $Source - run scripts\build.ps1 first."
}
if (-not (Test-Path $Target)) {
    throw "OBS not found at $Target"
}

if (-not (Test-Path $Backup)) {
    Copy-Item $Target $Backup -Force
    Write-Host "Backed up original to obs-ffmpeg.dll.bak"
}

Copy-Item $Source $Target -Force
Write-Host "Installed patched obs-ffmpeg.dll. Reopen OBS and test record/stop."
