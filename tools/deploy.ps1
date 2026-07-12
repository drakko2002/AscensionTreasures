# Deploy addons from the repo to the live Ascension AddOns folder.
# Usage: .\tools\deploy.ps1
# After deploying, type /reload in-game (keep /console scriptErrors 1 on while testing).
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$src = Join-Path $repo 'AscensionTreasures_v0.5'
$dst = 'C:\Ascension\Launcher\resources\ascension-live\Interface\AddOns'

if (-not (Test-Path $dst)) { throw "AddOns folder not found: $dst" }

foreach ($addon in @('AscensionTreasures', 'QuestSync')) {
    # /MIR keeps the game copy an exact mirror of the repo copy.
    # SavedVariables live in WTF\, not here, so player progress is never touched.
    robocopy (Join-Path $src $addon) (Join-Path $dst $addon) /MIR /NJH /NJS /NDL /NFL | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "robocopy failed for $addon (code $LASTEXITCODE)" }
    Write-Host "deployed $addon" -ForegroundColor Green
}
$global:LASTEXITCODE = 0
Write-Host "Done. Now /reload in-game." -ForegroundColor Cyan
