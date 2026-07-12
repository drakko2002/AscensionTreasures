# One-time dev environment bootstrap (reproducible on a fresh machine).
# Installs Lua 5.1.5 binaries + luacheck to C:\Users\<you>\tools\lua51 and adds it to the user PATH.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$toolDir = Join-Path $env:USERPROFILE 'tools\lua51'
New-Item -ItemType Directory -Force $toolDir | Out-Null

# Lua 5.1.5 Win64 binaries (lua5.1.exe, luac5.1.exe). NOTE: plain sourceforge.net
# download URLs return an HTML page — the master mirror + viasf=1 serves the real file.
$luaZip = Join-Path $toolDir 'lua51.zip'
Invoke-WebRequest -UseBasicParsing -OutFile $luaZip -Uri `
    'https://master.dl.sourceforge.net/project/luabinaries/5.1.5/Tools%20Executables/lua-5.1.5_Win64_bin.zip?viasf=1'
Expand-Archive -Path $luaZip -DestinationPath $toolDir -Force
Remove-Item $luaZip -Confirm:$false

# Standalone luacheck (static exe, no Lua install required)
Invoke-WebRequest -UseBasicParsing -OutFile (Join-Path $toolDir 'luacheck.exe') -Uri `
    'https://github.com/lunarmodules/luacheck/releases/latest/download/luacheck.exe'

$p = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($p -notlike "*$toolDir*") {
    [Environment]::SetEnvironmentVariable('Path', "$p;$toolDir", 'User')
    Write-Host "Added $toolDir to user PATH (restart your shell)." -ForegroundColor Yellow
}

& (Join-Path $toolDir 'lua5.1.exe') -v
& (Join-Path $toolDir 'luac5.1.exe') -v
& (Join-Path $toolDir 'luacheck.exe') --version
Write-Host "Toolchain ready." -ForegroundColor Green
