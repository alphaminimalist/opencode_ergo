# End-to-end acceptance test (Windows). Disconnect Wi-Fi/Ethernet first.
#   powershell -ExecutionPolicy Bypass -File scripts\acceptance-test.ps1 [-Java] [-Yes]
# Copies the buggy example to a temp folder, asks "Why is this test failing?",
# applies the fix after you approve, shows the diff and real test output, then asks
# a follow-up in the same session.
param([switch]$Java, [switch]$Yes)
$ErrorActionPreference = 'Stop'
$LcaHome = Split-Path -Parent $PSScriptRoot
$lca = Join-Path $LcaHome 'bin\lca.ps1'
$example = if ($Java) { 'java-average' } else { 'go-average' }
function Hr($m) { Write-Host "`n==================== $m ====================" -ForegroundColor Cyan }

$W = Join-Path ([IO.Path]::GetTempPath()) ("lca-accept-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
Copy-Item -Recurse (Join-Path $LcaHome "examples\$example") $W
Set-Location $W
git init -q; git add -A; git -c user.name=lca -c user.email=lca@localhost -c commit.gpgsign=false commit -qm 'buggy baseline'
$testCmd = if ($Java) { { mvn -o -q -B test } } else { { go test ./... } }
# Maven's generic help lines hide the failing assertion; leave them out of the excerpt.
$noise = '^(Picked up|\[INFO\])|^\[ERROR\] *$|Help 1|-e switch|-X switch|dump files|For more information|individual test results'
$sid = 'ses_lcaaccept' + (Get-Date -Format yyyyMMddHHmmss) + (-join ((97..122) | Get-Random -Count 3 | ForEach-Object { [char]$_ }))

Hr 'Network'
try { Invoke-WebRequest https://ollama.com -TimeoutSec 5 -UseBasicParsing | Out-Null; Write-Host 'WARNING: the internet is reachable. Disconnect for the real offline test.' -ForegroundColor Yellow }
catch { Write-Host 'Internet unreachable: OK (offline).' }
Write-Host "Project copy: $W`nSession:      $sid"

Hr 'Before'
& $testCmd 2>&1 | Where-Object { "$_" -notmatch $noise } | Select-Object -Last 8

$t0 = Get-Date
Hr 'Q1 (Explain mode): Why is this test failing?'
& $lca run --session $sid --title "acceptance $example" 'Why is this test failing?'
Write-Host ("[took {0:N0}s]" -f ((Get-Date) - $t0).TotalSeconds)

Hr 'Approve the fix'
$ans = if ($Yes) { 'y' } else { Read-Host 'Apply the proposed fix? [y/N]' }
if ($ans -notin 'y', 'Y') { Write-Host "Not approved; stopping. Workspace: $W"; exit 0 }
# The interactive `lca` asks you to approve each edit. `run` cannot prompt, so this
# script asks above and then passes --auto (explicit deny rules still apply).
$t1 = Get-Date
Hr 'Q2 (Edit mode): apply the fix and rerun the test'
& $lca run --session $sid --agent edit --auto 'Apply the fix you proposed. Then rerun the failing test and show me the output.'
Write-Host ("[took {0:N0}s]" -f ((Get-Date) - $t1).TotalSeconds)

Hr 'Diff'
git --no-pager diff

Hr 'After (run by this script, not by the model)'
& $testCmd 2>&1 | Where-Object { "$_" -notmatch $noise } | Select-Object -Last 8
$rc = $LASTEXITCODE
if ($rc -eq 0) { Write-Host 'RESULT: tests pass' -ForegroundColor Green } else { Write-Host "RESULT: tests still fail (exit $rc)" -ForegroundColor Red }

$t2 = Get-Date
Hr 'Q3 (same session): What edge case did we miss?'
& $lca run --session $sid --agent explain 'What edge case did we miss?'
Write-Host ("[took {0:N0}s]" -f ((Get-Date) - $t2).TotalSeconds)
exit $rc
