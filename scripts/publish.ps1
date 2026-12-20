# publish.ps1
# ----------------------------------------------------------------------------
# Builds a DEPLOYABLE copy of C-Cube for the plant PC.
#
# The output is "self-contained": the .NET runtime is bundled inside, so the
# plant PC needs NOTHING installed - no .NET, no Visual Studio. Just copy the
# version folder across and run CCube.exe.
#
# Releases are kept side by side under publish\v<version>\ so the previous
# builds stay available. The version comes from CCube\CCube.csproj (<Version>)
# unless you pass -Version explicitly.
#
# HOW TO RUN (from the CCubev2 folder):
#     .\scripts\publish.ps1
#
# Options:
#     .\scripts\publish.ps1 -SingleFile   (bundle into one big CCube.exe)
#     .\scripts\publish.ps1 -SingleFile -Zip
#         (also zip it into dist\CCube-v<version>-YYYYMMDD.zip - one file to hand over)
#     .\scripts\publish.ps1 -Version 1.2.0
#         (override the version from CCube.csproj for this run)
#
# Every publish also includes README-FIRST.txt (from docs\QUICK-START.txt),
# CHANGELOG.txt, ccube-schema.sql, and the InExpress validate procedure
# (usp_ValidateCase.sql), so whoever receives the folder knows how to set it up
# and what changed in the release.
# ----------------------------------------------------------------------------

param(
    [switch]$SingleFile,
    [switch]$Zip,
    [string]$Version = "",
    [string]$Output = ""
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot

# Read the version from the project file if the caller didn't pass one.
if ([string]::IsNullOrWhiteSpace($Version)) {
    [xml]$project = Get-Content "$root\CCube\CCube.csproj"
    $Version = ($project.Project.PropertyGroup.Version | Where-Object { $_ } | Select-Object -First 1)
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $Version = ($project.Project.PropertyGroup.VersionPrefix | Where-Object { $_ } | Select-Object -First 1)
    }
}
if ([string]::IsNullOrWhiteSpace($Version)) {
    Write-Host "Could not read the version from CCube.csproj. Pass -Version x.y.z." -ForegroundColor Red
    exit 1
}
$Version = $Version.Trim().TrimStart('v', 'V')

if ($Output -eq "") { $Output = "$root\publish\v$Version" }

# Close any running copy and wipe ONLY this version's folder, so older
# publish\v<other-version> folders are never touched.
Get-Process -Name "CCube" -ErrorAction SilentlyContinue | Stop-Process -Force
if (Test-Path $Output) { Remove-Item $Output -Recurse -Force }

Write-Host "Publishing C-Cube v$Version (self-contained, win-x64)..." -ForegroundColor Cyan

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

# Ship the logo assets (including the .ico the run screen loads) and the set-up
# guide, changelog, history-table script and InExpress validate procedure
# alongside the exe, so the hand-over folder is complete.
New-Item -ItemType Directory -Force -Path "$Output\Assets" | Out-Null
Copy-Item "$root\CCube\Assets\*" "$Output\Assets" -Recurse -Force
Copy-Item "$root\docs\QUICK-START.txt" "$Output\README-FIRST.txt"
if (Test-Path "$root\CHANGELOG.txt") {
    Copy-Item "$root\CHANGELOG.txt" "$Output\CHANGELOG.txt"
}
Copy-Item "$root\database\01-ccube-schema.sql" "$Output\ccube-schema.sql"
Copy-Item "$root\docs\inexpress\usp_ValidateCase.sql" "$Output\usp_ValidateCase.sql"

Write-Host "`nDone. Deployable app v$Version is in:`n  $Output" -ForegroundColor Green
Write-Host "Copy that whole folder to the plant PC and run CCube.exe." -ForegroundColor Green

if ($Zip) {
    $distDir = "$root\dist"
    New-Item -ItemType Directory -Force -Path $distDir | Out-Null
    $zipPath = "$distDir\CCube-v$Version-$(Get-Date -Format 'yyyyMMdd').zip"
    if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
    Write-Host "`nZipping..." -ForegroundColor Cyan
    Compress-Archive -Path "$Output\*" -DestinationPath $zipPath
    Write-Host "Zip ready to hand over:`n  $zipPath" -ForegroundColor Green
}
