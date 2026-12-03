# lca: start the local coding assistant in the current folder (Windows).
# Works offline. Uses only Ollama on 127.0.0.1 and the model chosen by setup.
#
#   lca                 open the assistant in the current folder (Explain mode)
#   lca --light         use the lighter fallback model for this session
#   lca run "question"  ask one question without the full-screen interface
#   lca doctor          check that everything needed offline is in place
$ErrorActionPreference = 'Stop'
$LcaHome = Split-Path -Parent $PSScriptRoot
$State = Join-Path $LcaHome '.lca'
$OllamaAddr = '127.0.0.1:11434'

function Fail($msg) { Write-Host "lca: $msg" -ForegroundColor Red; exit 1 }
function OllamaUp { try { Invoke-RestMethod "http://$OllamaAddr/api/version" -TimeoutSec 2 | Out-Null; $true } catch { $false } }

$rest = @($args)
if ($rest.Count -gt 0 -and $rest[0] -eq 'doctor') { & (Join-Path $LcaHome 'scripts\doctor.ps1'); exit $LASTEXITCODE }

$profileFile = Join-Path $State 'profile.env'
if (-not (Test-Path $profileFile)) { Fail "setup has not been run. Run: $LcaHome\scripts\setup.ps1 (needs internet once)" }
$cfg = @{}
Get-Content $profileFile | ForEach-Object { if ($_ -match '^(\w+)=(.*)$') { $cfg[$Matches[1]] = $Matches[2] } }
$tag = $cfg['LCA_MODEL_TAG']
if ($rest.Count -gt 0 -and $rest[0] -eq '--light') { $tag = 'lca-light'; $rest = $rest[1..($rest.Count)] | Where-Object { $_ } }

if (-not (Get-Command ollama -ErrorAction SilentlyContinue)) { Fail "Ollama is not installed. Run setup while online: $LcaHome\scripts\setup.ps1" }
if (-not (Get-Command opencode -ErrorAction SilentlyContinue)) { Fail "OpenCode is not installed. Run setup while online: $LcaHome\scripts\setup.ps1" }

$env:OLLAMA_HOST = $OllamaAddr
if (-not (OllamaUp)) {
  New-Item -ItemType Directory -Force $State | Out-Null
  # Keep the model loaded 30 minutes after the last question (default 5) and only one model at a time.
  $env:OLLAMA_NO_CLOUD = '1'
  if (-not $env:OLLAMA_KEEP_ALIVE) { $env:OLLAMA_KEEP_ALIVE = '30m' }
  $env:OLLAMA_MAX_LOADED_MODELS = '1'
  Start-Process ollama -ArgumentList 'serve' -WindowStyle Hidden -RedirectStandardError (Join-Path $State 'ollama.log') -RedirectStandardOutput (Join-Path $State 'ollama.out.log')
  for ($i = 0; $i -lt 30 -and -not (OllamaUp); $i++) { Start-Sleep 1 }
  if (-not (OllamaUp)) { Fail "could not start Ollama; see $State\ollama.log" }
}

try { Invoke-RestMethod "http://$OllamaAddr/api/show" -Method Post -Body (@{ model = $tag } | ConvertTo-Json) -ContentType 'application/json' | Out-Null }
catch {
  if ($tag -eq 'lca-light') { Fail "the light model is not installed. Add it once while online: $LcaHome\scripts\setup.ps1 -WithLight" }
  Fail "model '$tag' is not installed. Run setup while online: $LcaHome\scripts\setup.ps1"
}

$env:LCA_MODEL = "local/$tag"
$env:OPENCODE_CONFIG = Join-Path $LcaHome 'config\opencode.jsonc'
$env:OPENCODE_DISABLE_AUTOUPDATE = '1'
$env:OPENCODE_DISABLE_MODELS_FETCH = '1'
$env:OPENCODE_DISABLE_FREE_MODELS = '1'
$env:OPENCODE_DISABLE_LSP_DOWNLOAD = 'true'
$env:OPENCODE_DISABLE_CLAUDE_CODE = '1'

if ($rest.Count -gt 0 -and $rest[0] -eq 'run') {
  $q = if ($rest.Count -gt 1) { @($rest[1..($rest.Count - 1)]) } else { @() }
  # Supplying a title skips the extra model call OpenCode otherwise makes to name the session.
  if (-not ($q | Where-Object { $_ -in '--title', '--session', '-s', '--continue', '-c' })) { $q = @('--title', "lca $(Get-Date -Format 'yyyy-MM-dd HH:mm')") + $q }
  & opencode run --standalone @q
} else {
  & opencode --standalone @rest
}
exit $LASTEXITCODE
