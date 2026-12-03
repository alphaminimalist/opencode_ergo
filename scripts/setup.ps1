# One-time ONLINE setup for Windows (PowerShell 5.1 or 7).
#
#   powershell -ExecutionPolicy Bypass -File scripts\setup.ps1
#   ... -Check             only print the hardware report and recommendation
#   ... -ModelProfile light     force a profile: coder | coder-64k | light
#   ... -WithLight         also install the light fallback used by `lca --light`
#   ... -Restore FILE      reinstall using settings saved by `scripts\settings.ps1 export`
#   ... -NoPath            do not add `lca` to your user PATH
#
# Safe to rerun: it reuses what is already installed and downloads nothing twice.
# It records what it installed in .lca\installed.env so `uninstall.ps1 -Purge`
# removes exactly that and nothing you had before.
param([switch]$Check, [string]$ModelProfile = '', [string]$Restore = '', [switch]$NoPath, [switch]$WithLight)
$ErrorActionPreference = 'Stop'
$LcaHome = Split-Path -Parent $PSScriptRoot
$State = Join-Path $LcaHome '.lca'
$OpenCodeVersion = '2.4.4'
$OllamaAddr = '127.0.0.1:11434'
$ReserveGB = 8   # kept free for Windows, your editor/IDE and a Java or Go build

function Say($m) { Write-Host "`n==> $m" -ForegroundColor Cyan }
function Fail($m) { Write-Host "ERROR: $m" -ForegroundColor Red; exit 1 }
function OllamaUp { try { Invoke-RestMethod "http://$OllamaAddr/api/version" -TimeoutSec 2 | Out-Null; $true } catch { $false } }
# Record a fact about what setup did, keeping the value from the first run.
function MSet($k, $v) {
  New-Item -ItemType Directory -Force $State | Out-Null
  $mf = Join-Path $State 'installed.env'
  if (-not ((Test-Path $mf) -and (Select-String -Quiet -Path $mf -Pattern "^$k="))) { Add-Content -Encoding ASCII $mf "$k=$v" }
}
function Refresh-Path { $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User') }

if ($Restore) {
  if (-not (Test-Path $Restore)) { Fail "settings file not found: $Restore" }
  Say "Restoring settings from $Restore"
  & (Join-Path $PSScriptRoot 'settings.ps1') import $Restore
  if (-not $ModelProfile) { $ModelProfile = & (Join-Path $PSScriptRoot 'settings.ps1') profile $Restore }
}

# ---------------------------------------------------------------- hardware
$cs = Get-CimInstance Win32_ComputerSystem
$cpu = (Get-CimInstance Win32_Processor | Select-Object -First 1)
$ramGB = [math]::Floor($cs.TotalPhysicalMemory / 1GB)
$gpus = (Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name }) -join '; '
$drive = Get-PSDrive -Name ($env:USERPROFILE.Substring(0, 1))
$freeGB = [math]::Floor($drive.Free / 1GB)
$budget = $ramGB - $ReserveGB
if (-not $ModelProfile) {
  # Measured memory use (model + context, text-only alias): coder 6.6 GB, coder-64k 7.6 GB, light 3.7 GB.
  if ($ramGB -ge 24) { $ModelProfile = 'coder-64k' } elseif ($budget -ge 7) { $ModelProfile = 'coder' } else { $ModelProfile = 'light' }
}
switch ($ModelProfile) {
  'coder'     { $base = 'mimo-v2.6:9b'; $tag = 'lca-coder';     $needGB = 9; $desc = 'MiMo V2.6 9B, Q4_K_M, 32k context (about 6.6 GB in memory)' }
  'coder-64k' { $base = 'mimo-v2.6:9b'; $tag = 'lca-coder-64k'; $needGB = 9; $desc = 'MiMo V2.6 9B, Q4_K_M, 64k context (about 7.6 GB in memory)' }
  'light'     { $base = 'bonsai-2:9b';  $tag = 'lca-light';     $needGB = 5; $desc = 'Bonsai 2 9B, ternary weights, 32k context (about 3.7 GB in memory)' }
  default     { Fail "unknown profile '$ModelProfile' (use coder, coder-64k or light)" }
}

Say 'Hardware'
Write-Host ("  OS / arch     : Windows {0} {1}" -f [Environment]::OSVersion.Version, $env:PROCESSOR_ARCHITECTURE)
Write-Host ("  CPU           : {0} ({1} logical cores)" -f $cpu.Name.Trim(), $cpu.NumberOfLogicalProcessors)
Write-Host ("  Memory        : {0} GB ({1} GB reserved for Windows, editor and builds)" -f $ramGB, $ReserveGB)
Write-Host ("  GPU           : {0}" -f $gpus)
Write-Host ("  Free disk     : {0} GB on {1}:" -f $freeGB, $drive.Name)
Say "Recommendation: profile '$ModelProfile'"
Write-Host "  $desc"
if ($Check) { exit 0 }
if ($WithLight -and $ModelProfile -ne 'light') { $needGB += 4 }
if ($freeGB -lt $needGB) { Fail "need about $needGB GB free disk for the model; only $freeGB GB free" }

# What existed before the first setup run (used by uninstall -Purge).
MSet 'OPENCODE_DATA_EXISTED' ([int](Test-Path "$env:USERPROFILE\.local\share\opencode"))
MSet 'OLLAMA_HOME_EXISTED' ([int](Test-Path "$env:USERPROFILE\.ollama"))

# ---------------------------------------------------------------- Ollama
Say 'Ollama'
if (Get-Command ollama -ErrorAction SilentlyContinue) { Write-Host "  already installed: $(ollama --version 2>$null | Select-Object -Last 1)"; MSet 'OLLAMA_INSTALLED_BY_LCA' 'none' }
else {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Fail 'winget is missing. Install Ollama from https://ollama.com/download, then rerun' }
  winget install --id Ollama.Ollama -e --accept-source-agreements --accept-package-agreements
  MSet 'OLLAMA_INSTALLED_BY_LCA' 'winget'
  Refresh-Path
}

# Turn off Ollama's cloud models and web search for this user (Ollama's documented switch).
$ollamaDir = Join-Path $env:USERPROFILE '.ollama'
New-Item -ItemType Directory -Force $ollamaDir | Out-Null
$sj = Join-Path $ollamaDir 'server.json'
if ((Test-Path $sj) -and ((Get-Content $sj -Raw) -match '"disable_ollama_cloud"\s*:\s*true')) {
  MSet 'SERVER_JSON' 'none'
  Write-Host "  cloud features already disabled in $sj"
} else {
  $data = @{}
  if (Test-Path $sj) {
    $bak = "$sj.bak.$(Get-Date -Format yyyyMMddHHmmss)"
    Copy-Item $sj $bak; MSet 'SERVER_JSON' "backup:$bak"
    $obj = Get-Content $sj -Raw | ConvertFrom-Json
    $obj.PSObject.Properties | ForEach-Object { $data[$_.Name] = $_.Value }
  } else { MSet 'SERVER_JSON' 'created' }
  $data['disable_ollama_cloud'] = $true
  # Write UTF-8 without a byte-order mark (Windows PowerShell 5.1's -Encoding UTF8 adds one).
  [IO.File]::WriteAllText($sj, ($data | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
  Write-Host "  disabled Ollama cloud features in $sj"
}

$env:OLLAMA_HOST = $OllamaAddr
if (-not (OllamaUp)) {
  New-Item -ItemType Directory -Force $State | Out-Null
  $env:OLLAMA_NO_CLOUD = '1'
  Start-Process ollama -ArgumentList 'serve' -WindowStyle Hidden -RedirectStandardError (Join-Path $State 'ollama.log') -RedirectStandardOutput (Join-Path $State 'ollama.out.log')
  for ($i = 0; $i -lt 30 -and -not (OllamaUp); $i++) { Start-Sleep 1 }
}
if (-not (OllamaUp)) { Fail "Ollama is not answering on $OllamaAddr" }

# ---------------------------------------------------------------- model
# InstallModel BASE TAG: download BASE (once) and create the lca alias TAG from it.
function InstallModel($base, $tag) {
  $key = 'PULLED_' + ($base -replace '[^A-Za-z0-9]', '_')
  $haveModel = $true
  try { Invoke-RestMethod "http://$OllamaAddr/api/show" -Method Post -Body (@{ model = $base } | ConvertTo-Json) -ContentType 'application/json' | Out-Null } catch { $haveModel = $false }
  MSet $key ([int](-not $haveModel))
  ollama pull $base
  if ($LASTEXITCODE -ne 0) { Fail "could not download $base" }
  # Make the alias text-only. The base model also ships an image encoder that takes 0.6-0.9
  # GB of memory and is never used for code: keep the weights (the first FROM line),
  # leave the encoder out, and add our settings (context size) from models\$tag.Modelfile.
  # If that fails for any reason, fall back to the plain alias, which includes the encoder.
  New-Item -ItemType Directory -Force $State | Out-Null
  $mf = Join-Path $State "$tag.Modelfile"
  $ok = $false
  try {
    $shown = @(ollama show --modelfile $base)
    if ($LASTEXITCODE -eq 0) {
      $seen = $false
      $lines = foreach ($l in $shown) { if ($l -match '^FROM ') { if ($seen) { continue }; $seen = $true }; $l }
      $lines += Get-Content (Join-Path $LcaHome "models\$tag.Modelfile") | Where-Object { $_ -notmatch '^\s*(#|FROM\s)' }
      [IO.File]::WriteAllLines($mf, [string[]]$lines, (New-Object Text.UTF8Encoding $false))
      ollama create $tag -f $mf
      if ($LASTEXITCODE -eq 0) {
        $caps = (Invoke-RestMethod "http://$OllamaAddr/api/show" -Method Post -Body (@{ model = $tag } | ConvertTo-Json) -ContentType 'application/json').capabilities
        $ok = $caps -contains 'tools'
      }
    }
  } catch { $ok = $false }
  Remove-Item -Force $mf -ErrorAction SilentlyContinue
  if ($ok) { Write-Host "  created $tag without the unused image encoder" }
  else {
    Write-Host '  could not build the text-only alias; creating the standard one'
    ollama create $tag -f (Join-Path $LcaHome "models\$tag.Modelfile")
  }
}
Say "Model: $base (only this model is downloaded)"
InstallModel $base $tag
if ($WithLight -and $tag -ne 'lca-light') {
  Say 'Light fallback for lca --light: bonsai-2:9b'
  InstallModel 'bonsai-2:9b' 'lca-light'
}

# ---------------------------------------------------------------- OpenCode
Say "OpenCode $OpenCodeVersion"
$have = (Get-Command opencode -ErrorAction SilentlyContinue) -and ((opencode --version 2>$null) -match "v$OpenCodeVersion")
if ($have) { Write-Host '  already installed'; MSet 'OPENCODE_INSTALLED_BY_LCA' '0' }
else {
  MSet 'OPENCODE_INSTALLED_BY_LCA' ([int](-not (Get-Command opencode -ErrorAction SilentlyContinue)))
  if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    winget install --id OpenJS.NodeJS.LTS -e --accept-source-agreements --accept-package-agreements
    MSet 'NODE_INSTALLED_BY_LCA' 'winget'
    Refresh-Path
  }
  npm install -g "@opencode/cli@$OpenCodeVersion"
  if ($LASTEXITCODE -ne 0) { Fail 'npm could not install OpenCode' }
  Refresh-Path
}
MSet 'NODE_INSTALLED_BY_LCA' '0'
opencode --version

# ---------------------------------------------------------------- state + PATH
New-Item -ItemType Directory -Force $State | Out-Null
"LCA_PROFILE=$ModelProfile`nLCA_MODEL_TAG=$tag" | Set-Content -Encoding ASCII (Join-Path $State 'profile.env')

Say 'Checking OpenCode can see the local model'
$env:LCA_MODEL = "local/$tag"; $env:OPENCODE_CONFIG = Join-Path $LcaHome 'config\opencode.jsonc'
$env:OPENCODE_DISABLE_AUTOUPDATE = '1'; $env:OPENCODE_DISABLE_MODELS_FETCH = '1'; $env:OPENCODE_DISABLE_FREE_MODELS = '1'
if ((opencode models --standalone) -match [regex]::Escape("local/$tag")) { Write-Host "  OpenCode lists local/$tag" }
else { Write-Host "WARNING: OpenCode did not list local/$tag; run: lca doctor" -ForegroundColor Yellow }

if (-not $NoPath) {
  $bin = Join-Path $LcaHome 'bin'
  $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  if (($userPath -split ';') -notcontains $bin) {
    [Environment]::SetEnvironmentVariable('Path', ($userPath.TrimEnd(';') + ';' + $bin), 'User')
    Write-Host "  added $bin to your user PATH. Open a new terminal."
  }
}

Say 'Done. Next:'
Write-Host "  1. Optional: cache your project's build dependencies:  $LcaHome\scripts\cache-deps.ps1 C:\path\to\project"
Write-Host '  2. Check offline readiness:                            lca doctor'
Write-Host '  3. Every day, in any project folder:                    lca'
