# Offline readiness check (Windows). Uses no network except 127.0.0.1.
#   lca doctor
$LcaHome = Split-Path -Parent $PSScriptRoot
$State = Join-Path $LcaHome '.lca'
$OllamaAddr = '127.0.0.1:11434'
$fails = 0
function Ok($m) { Write-Host "  [ok]   $m" }
function Bad($m) { Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:fails++ }
function Info($m) { Write-Host "  [info] $m" }

Write-Host 'Local Coding Assistant: offline check'
$pf = Join-Path $State 'profile.env'
$tag = $null
if (Test-Path $pf) {
  $cfg = @{}; Get-Content $pf | ForEach-Object { if ($_ -match '^(\w+)=(.*)$') { $cfg[$Matches[1]] = $Matches[2] } }
  $tag = $cfg['LCA_MODEL_TAG']; Ok "setup done: profile $($cfg['LCA_PROFILE']), model $tag"
} else { Bad 'setup has not been run (scripts\setup.ps1)' }

if (Get-Command ollama -ErrorAction SilentlyContinue) { Ok 'ollama installed' } else { Bad 'ollama not installed' }
if (Get-Command opencode -ErrorAction SilentlyContinue) { Ok "opencode $(opencode --version)" } else { Bad 'opencode not installed' }

$up = $false
try { Invoke-RestMethod "http://$OllamaAddr/api/version" -TimeoutSec 2 | Out-Null; $up = $true } catch {}
if ($up) {
  Ok "Ollama server answering on $OllamaAddr"
  $listen = Get-NetTCPConnection -LocalPort 11434 -State Listen -ErrorAction SilentlyContinue | Select-Object -ExpandProperty LocalAddress -Unique
  if ($listen -and ($listen | Where-Object { $_ -notin @('127.0.0.1', '::1') })) { Bad "Ollama listens on $($listen -join ', '); remove OLLAMA_HOST=0.0.0.0 so it binds 127.0.0.1 only" }
  elseif ($listen) { Ok "bound to localhost only ($($listen -join ', '))" }
  if ($tag) {
    try {
      $show = Invoke-RestMethod "http://$OllamaAddr/api/show" -Method Post -Body (@{ model = $tag } | ConvertTo-Json) -ContentType 'application/json'
      Ok "model $tag is on disk"
      if ($show.capabilities -contains 'vision') { Info 'model includes the unused image encoder (0.6-0.9 GB more memory); rerun setup to build the text-only alias' }
    }
    catch { Bad "model $tag missing: rerun setup while online" }
  }
} else { Info 'Ollama is not running now (lca starts it automatically)' }

$sj = Join-Path $env:USERPROFILE '.ollama\server.json'
if ((Test-Path $sj) -and ((Get-Content $sj -Raw) -match '"disable_ollama_cloud"\s*:\s*true')) { Ok 'Ollama cloud features disabled' } else { Bad 'Ollama cloud features not disabled: rerun setup' }

foreach ($t in 'git', 'go', 'java', 'mvn', 'gradle') {
  $c = Get-Command $t -ErrorAction SilentlyContinue
  if ($c) { Info "${t}: $($c.Source)" } else { Info "${t}: not installed" }
}
if ($fails -eq 0) { Write-Host 'All checks passed.' } else { Write-Host "$fails check(s) failed."; exit 1 }
