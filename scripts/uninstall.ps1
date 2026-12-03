# Undo setup (Windows).
#   scripts\uninstall.ps1          remove the PATH entry, model aliases and state; keep tools and model
#   scripts\uninstall.ps1 -Purge   remove EVERYTHING setup added, leaving no trace: saves
#                                  ~\lca-settings.json first, then removes the models it downloaded,
#                                  OpenCode/Node/Ollama if setup installed them, their data folders,
#                                  the Ollama setting it changed (restoring yours), and this folder
#     -NoSave   with -Purge: do not write ~\lca-settings.json
#     -Yes      do not ask for confirmation
# Reinstall later with: scripts\setup.ps1 -Restore ~\lca-settings.json
param([switch]$Purge, [switch]$NoSave, [switch]$Yes)
$LcaHome = Split-Path -Parent $PSScriptRoot
$State = Join-Path $LcaHome '.lca'
$m = @{}
$mf = Join-Path $State 'installed.env'
if (Test-Path $mf) { Get-Content $mf | ForEach-Object { if ($_ -match '^(\w+)=(.*)$') { $m[$Matches[1]] = $Matches[2] } } }
function Removed($x) { Write-Host "  removed $x" }

if ($Purge -and -not $Yes) {
  Write-Host "This removes everything the local coding assistant setup added, including $LcaHome. Tools you had before setup are kept."
  if ((Read-Host 'Continue? [y/N]') -notin 'y', 'Y') { exit 0 }
}
if ($Purge -and -not $NoSave) { & (Join-Path $PSScriptRoot 'settings.ps1') export }

$bin = Join-Path $LcaHome 'bin'
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($userPath -split ';') -contains $bin) {
  [Environment]::SetEnvironmentVariable('Path', (($userPath -split ';' | Where-Object { $_ -and $_ -ne $bin }) -join ';'), 'User')
  Removed "$bin from your user PATH"
}
if (Get-Command ollama -ErrorAction SilentlyContinue) {
  foreach ($a in 'lca-coder', 'lca-coder-64k', 'lca-light') { ollama rm $a 2>$null | Out-Null; if ($LASTEXITCODE -eq 0) { Removed "alias $a" } }
}
if (-not $Purge) {
  Remove-Item -Recurse -Force $State -ErrorAction SilentlyContinue; Removed $State
  Write-Host "Kept: Ollama, OpenCode, the downloaded model. Remove everything with: $PSCommandPath -Purge"
  exit 0
}

foreach ($model in 'mimo-v2.6:9b', 'bonsai-2:9b') {
  $key = 'PULLED_' + ($model -replace '[^A-Za-z0-9]', '_')
  if ($m[$key] -eq '1' -and (Get-Command ollama -ErrorAction SilentlyContinue)) { ollama rm $model 2>$null | Out-Null; Removed "model $model" }
}
Get-Process ollama, 'ollama app' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue

$sj = Join-Path $env:USERPROFILE '.ollama\server.json'
$sjState = if ($m['SERVER_JSON']) { $m['SERVER_JSON'] } else { 'none' }
if ($sjState -eq 'created') { Remove-Item -Force $sj -ErrorAction SilentlyContinue; Removed "$sj (setup created it)" }
elseif ($sjState -like 'backup:*') { $b = $sjState.Substring(7); if (Test-Path $b) { Move-Item -Force $b $sj; Write-Host "  restored your original $sj" } }
if ($m['OLLAMA_HOME_EXISTED'] -eq '0') { Remove-Item -Recurse -Force (Join-Path $env:USERPROFILE '.ollama') -ErrorAction SilentlyContinue; Removed '~\.ollama' }

if ($m['OPENCODE_INSTALLED_BY_LCA'] -eq '1' -and (Get-Command npm -ErrorAction SilentlyContinue)) { npm uninstall -g '@opencode/cli' | Out-Null; Removed 'OpenCode (npm @opencode/cli)' }
if ($m['OPENCODE_DATA_EXISTED'] -eq '0') {
  foreach ($d in "$env:USERPROFILE\.local\share\opencode", "$env:USERPROFILE\.local\state\opencode", "$env:USERPROFILE\.cache\opencode", "$env:USERPROFILE\.config\opencode", "$env:LOCALAPPDATA\opencode", "$env:APPDATA\opencode") {
    if (Test-Path $d) { Remove-Item -Recurse -Force $d; Removed $d }
  }
} else { Write-Host '  kept OpenCode data folders: they existed before setup' }
if ($m['NODE_INSTALLED_BY_LCA'] -eq 'winget') { winget uninstall --id OpenJS.NodeJS.LTS -e | Out-Null; Removed 'Node.js (winget)' }
if ($m['OLLAMA_INSTALLED_BY_LCA'] -eq 'winget') { winget uninstall --id Ollama.Ollama -e | Out-Null; Removed 'Ollama (winget)' }

if (-not $NoSave) { Write-Host "Your settings are in ~\lca-settings.json. Reinstall later with: scripts\setup.ps1 -Restore ~\lca-settings.json" }
Set-Location $env:USERPROFILE
# Delete this folder after the script exits (a running script cannot delete its own folder on Windows).
Start-Process cmd.exe -ArgumentList "/c timeout /t 2 >nul & rmdir /s /q `"$LcaHome`"" -WindowStyle Hidden
Write-Host "Removing $LcaHome"
