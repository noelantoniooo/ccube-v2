# publish.ps1
# ----------------------------------------------------------------------------
# Builds a DEPLOYABLE copy of C-Cube for the plant PC.
#
# The output is "self-contained": the .NET runtime is bundled inside, so the
# plant PC needs NOTHING installed - no .NET, no Visual Studio. Just copy the
# whole 'publish' folder across and run CCube.exe.
#
# HOW TO RUN (from the CCubev2 folder):
#     .\scripts\publish.ps1
#
# Options:
#     .\scripts\publish.ps1 -SingleFile   (bundle into one big CCube.exe)
#     .\scripts\publish.ps1 -SingleFile -Zip
#         (also zip it into dist\CCube-v2-YYYYMMDD.zip - one file to hand over)
#
# Every publish also includes README-FIRST.txt (from docs\QUICK-START.txt),
# ccube-schema.sql, and the InExpress validate procedure (usp_ValidateCase.sql),
# so whoever receives the folder knows how to set it up.
# ----------------------------------------------------------------------------

param(
    [switch]$SingleFile,
    [switch]$Zip,
    [string]$Output = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
if ($Output -eq "") { $Output = "$root\publish" }

# Close any running copy and wipe the old output so we get a clean package.
Get-Process -Name "CCube" -ErrorAction SilentlyContinue | Stop-Process -Force
if (Test-Path $Output) { Remove-Item $Output -Recurse -Force }

Write-Host "Publishing C-Cube (self-contained, win-x64)..." -ForegroundColor Cyan

$args = @(
    "publish", "$root\CCube\CCube.csproj",
    "-c", "Release",
    "-r", "win-x64",
    "--self-contained", "true",
    "-p:DebugType=none",
    "-o", $Output,
    "--nologo"
)
if ($SingleFile) {
    $args += "-p:PublishSingleFile=true"
    $args += "-p:IncludeNativeLibrariesForSelfExtract=true"
}

dotnet @args

if ($LASTEXITCODE -ne 0) {
    Write-Host "`nPublish FAILED." -ForegroundColor Red
    exit 1
}

# Ship the set-up guide, the history-table script and the InExpress validate
# procedure alongside the exe, so the whole database side can be set up from
# the hand-over folder.
Copy-Item "$root\docs\QUICK-START.txt" "$Output\README-FIRST.txt"
Copy-Item "$root\database\01-ccube-schema.sql" "$Output\ccube-schema.sql"
Copy-Item "$root\docs\inexpress\usp_ValidateCase.sql" "$Output\usp_ValidateCase.sql"
Copy-Item "$root\docs\inexpress\usp_ValidateCase_reference.sql" "$Output\usp_ValidateCase_reference.sql"

Write-Host "`nDone. Deployable app is in:`n  $Output" -ForegroundColor Green
Write-Host "Copy that whole folder to the plant PC and run CCube.exe." -ForegroundColor Green

if ($Zip) {
    $distDir = "$root\dist"
    New-Item -ItemType Directory -Force -Path $distDir | Out-Null
    $zipPath = "$distDir\CCube-v2-$(Get-Date -Format 'yyyyMMdd').zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    Write-Host "`nZipping..." -ForegroundColor Cyan
    Compress-Archive -Path "$Output\*" -DestinationPath $zipPath
    Write-Host "Zip ready to hand over:`n  $zipPath" -ForegroundColor Green
}
