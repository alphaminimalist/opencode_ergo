# Save or restore the assistant's settings (Windows). Same file format as settings.sh.
#   scripts\settings.ps1 export [FILE]   default FILE: ~\lca-settings.json
#   scripts\settings.ps1 import FILE     put saved config back into this repo
# To reinstall everything from a saved file: scripts\setup.ps1 -Restore FILE
param([Parameter(Mandatory = $true)][ValidateSet('export', 'import', 'profile')][string]$Command, [string]$File = '')
$ErrorActionPreference = 'Stop'
$LcaHome = Split-Path -Parent $PSScriptRoot
if (-not $File) { $File = Join-Path $env:USERPROFILE 'lca-settings.json' }
$utf8 = New-Object Text.UTF8Encoding $false

switch ($Command) {
  'export' {
    $prof = @{}
    $pf = Join-Path $LcaHome '.lca\profile.env'
    if (Test-Path $pf) { Get-Content $pf | ForEach-Object { if ($_ -match '^(\w+)=(.*)$') { $prof[$Matches[1]] = $Matches[2] } } }
    $files = [ordered]@{}
    foreach ($d in 'config', 'models') {
      Get-ChildItem -Recurse -File (Join-Path $LcaHome $d) | Sort-Object FullName | ForEach-Object {
        $rel = $_.FullName.Substring($LcaHome.Length + 1).Replace('\', '/')
        $files[$rel] = [IO.File]::ReadAllText($_.FullName)
      }
    }
    $data = [ordered]@{
      format = 'local-coding-assistant-settings'; version = 1
      saved_at = (Get-Date -Format s); saved_on = "Windows $env:PROCESSOR_ARCHITECTURE"
      profile = if ($prof['LCA_PROFILE']) { $prof['LCA_PROFILE'] } else { 'coder' }
      model_tag = if ($prof['LCA_MODEL_TAG']) { $prof['LCA_MODEL_TAG'] } else { 'lca-coder' }
      opencode_version = '2.4.4'; files = $files
    }
    [IO.File]::WriteAllText($File, ($data | ConvertTo-Json -Depth 5), $utf8)
    Write-Host "saved settings to $File"
  }
  { $_ -in 'import', 'profile' } {
    $data = Get-Content $File -Raw | ConvertFrom-Json
    if ($data.format -ne 'local-coding-assistant-settings') { throw "$File is not a local-coding-assistant settings file" }
    if ($Command -eq 'profile') { Write-Output $data.profile; return }
    $stamp = Get-Date -Format yyyyMMddHHmmss
    foreach ($p in $data.files.PSObject.Properties) {
      $parts = $p.Name -split '/'
      # Only ever write inside config/ or models/ of this repository.
      if ($parts[0] -notin 'config', 'models' -or $parts -contains '..') { Write-Host "  skipped unsafe path $($p.Name)"; continue }
      $dest = Join-Path $LcaHome ($parts -join '\')
      if (Test-Path $dest) {
        if ([IO.File]::ReadAllText($dest) -eq $p.Value) { continue }
        Move-Item $dest "$dest.bak.$stamp"
      }
      New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
      [IO.File]::WriteAllText($dest, $p.Value, $utf8)
      Write-Host "  restored $($p.Name)"
    }
    Write-Host "  profile from settings: $($data.profile)"
  }
}
