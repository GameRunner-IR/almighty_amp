param(
  [string]$Flutter = "C:\flutter3501\bin\flutter.bat",
  [switch]$SkipBuild
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

$buildDir = Join-Path $root 'build\windows\x64\runner\Release'
$assetsDir = Join-Path $root 'windows\runner\msix_assets'
$template = Join-Path $assetsDir 'AppxManifest.template.xml'
$manifestPath = Join-Path $buildDir 'AppxManifest.xml'
$makeappx = 'C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\makeappx.exe'
$outDir = Join-Path $root 'build\windows\msix'
$outMsix = Join-Path $outDir 'AlmightyAmp_2.2.1.0_x64.msix'

if (!(Test-Path $makeappx)) { throw "makeappx.exe not found: $makeappx" }
if (!(Test-Path $template)) { throw "Manifest template not found: $template" }

if (-not $SkipBuild) {
  & $Flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw "flutter build windows failed ($LASTEXITCODE)" }
}

if (!(Test-Path (Join-Path $buildDir 'AlmightyAmp.exe'))) {
  throw "Release build not found: $buildDir\AlmightyAmp.exe. Run a Windows Release build first."
}

# Copy MSIX visual assets into the packaged layout.
$imagesDir = Join-Path $buildDir 'Images'
New-Item -ItemType Directory -Force -Path $imagesDir | Out-Null
Copy-Item -Path (Join-Path $assetsDir '*.png') -Destination $imagesDir -Force

# Copy manifest with exact Store identity.
Copy-Item -Path $template -Destination $manifestPath -Force

New-Item -ItemType Directory -Force -Path $outDir | Out-Null
if (Test-Path $outMsix) { Remove-Item -Force $outMsix }

& $makeappx pack /d $buildDir /p $outMsix /o
if ($LASTEXITCODE -ne 0) { throw "makeappx pack failed ($LASTEXITCODE)" }

Write-Host "MSIX created: $outMsix"

