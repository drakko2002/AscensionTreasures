# Syntax gate + lint for every addon Lua file.
# Usage: .\tools\check.ps1   (run from repo root or anywhere)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$toolDir = "C:\Users\drakk\tools\lua51"
if (Test-Path $toolDir) { $env:Path += ";$toolDir" }

$failed = $false
$files = @('AscensionTreasures', 'QuestSync') | ForEach-Object {
    Get-ChildItem -Path (Join-Path $repo $_) -Recurse -Filter *.lua
}
foreach ($f in $files) {
    & luac5.1.exe -p $f.FullName
    if ($LASTEXITCODE -ne 0) { $failed = $true; Write-Host "SYNTAX FAIL: $($f.FullName)" -ForegroundColor Red }
}
if (-not $failed) { Write-Host "luac5.1 -p: all $($files.Count) files OK" -ForegroundColor Green }

Push-Location $repo
& luacheck.exe AscensionTreasures QuestSync --no-color
if ($LASTEXITCODE -ne 0) { $failed = $true }
Pop-Location

if ($failed) { exit 1 } else { Write-Host "All checks passed." -ForegroundColor Green }
