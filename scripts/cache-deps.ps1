# Cache a project's build and test dependencies while ONLINE (Windows), so the
# assistant can build and test it offline later.
#   scripts\cache-deps.ps1 C:\path\to\project
#   scripts\cache-deps.ps1 -Check C:\path\to\project   (verify offline, no network)
# It runs the real tests because Maven's dependency:go-offline misses plugins that
# are resolved only while tests run, and Gradle downloads its runtime on first use.
param([switch]$Check, [Parameter(Mandatory = $true)][string]$Project)
Set-Location $Project
$status = 0

if (Test-Path go.mod) {
  Write-Host 'Go module detected'
  if ($Check) {
    $env:GOPROXY = 'off'; go test -count=1 -run '^$' ./... | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Host '  [ok] Go dependencies are cached' } else { Write-Host '  [FAIL] Go needs modules that are not cached. Online, run: go mod download'; $status = 1 }
    Remove-Item Env:GOPROXY
  } else { go mod download; go test -count=1 ./... | Out-Null; Write-Host '  Go modules and build cache warmed' }
}

if (Test-Path pom.xml) {
  Write-Host 'Maven project detected'
  $mvn = if (Test-Path .\mvnw.cmd) { '.\mvnw.cmd' } else { 'mvn' }
  if ($Check) {
    & $mvn -o -q -B '-Dmaven.test.failure.ignore=true' test | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Host '  [ok] Maven can build and run tests offline' } else { Write-Host '  [FAIL] Maven is missing artifacts offline. Online, rerun this script without -Check'; $status = 1 }
  } else {
    & $mvn -B -q dependency:go-offline
    & $mvn -B -q '-Dmaven.test.failure.ignore=true' test
    Write-Host '  Maven cache (~\.m2\repository) warmed'
  }
}

if ((Test-Path build.gradle) -or (Test-Path build.gradle.kts)) {
  Write-Host 'Gradle project detected'
  $g = if (Test-Path .\gradlew.bat) { '.\gradlew.bat' } else { 'gradle' }
  if ($Check) {
    & $g --offline -q test --continue | Out-Null
    if ($LASTEXITCODE -eq 0) { Write-Host '  [ok] Gradle can build and run tests offline' } else { Write-Host "  [warn] Gradle offline test run failed. Expected if tests fail; if it says 'No cached version', rerun online" }
  } else { & $g -q test --continue | Out-Null; Write-Host '  Gradle distribution and dependency cache warmed' }
}
exit $status
