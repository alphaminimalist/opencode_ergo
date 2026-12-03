#!/usr/bin/env bash
# Cache a project's build and test dependencies while ONLINE, so the assistant can
# build and test it offline later (macOS / Linux).
#
#   scripts/cache-deps.sh <project>          download and warm caches (online)
#   scripts/cache-deps.sh --check <project>  verify an offline build/test works (no network)
#
# Why it runs the real tests: Maven's dependency:go-offline misses plugins that are
# resolved only while tests run (for example the JUnit provider for Surefire), and
# Gradle downloads its distribution and test runtime on first use.
set -uo pipefail
CHECK=0
[ "${1:-}" = "--check" ] && { CHECK=1; shift; }
P="${1:?usage: cache-deps.sh [--check] <project-folder>}"
cd "$P" || exit 2

run() { printf '  $ %s\n' "$*"; "$@"; }
status=0

if [ -f go.mod ]; then
  echo "Go module detected"
  if [ "$CHECK" = 1 ]; then
    GOPROXY=off run go test -count=1 -run '^$' ./... >/dev/null \
      && echo "  [ok] Go dependencies are cached (GOPROXY=off build succeeded)" \
      || { echo "  [FAIL] Go needs modules that are not cached. Online, run: go mod download"; status=1; }
  else
    run go mod download && run go test -count=1 ./... >/dev/null 2>&1; echo "  Go modules and build cache warmed"
  fi
fi

if [ -f pom.xml ]; then
  echo "Maven project detected"
  MVN=mvn; [ -x ./mvnw ] && MVN=./mvnw
  if [ "$CHECK" = 1 ]; then
    run $MVN -o -q -B -Dmaven.test.failure.ignore=true test >/dev/null 2>&1 \
      && echo "  [ok] Maven can build and run tests offline" \
      || { echo "  [FAIL] Maven is missing artifacts offline. Online, run: $0 $P"; status=1; }
  else
    run $MVN -B -q dependency:go-offline
    run $MVN -B -q -Dmaven.test.failure.ignore=true test   # resolves test-time plugins
    echo "  Maven cache (~/.m2/repository) warmed"
  fi
fi

if [ -f build.gradle ] || [ -f build.gradle.kts ]; then
  echo "Gradle project detected"
  G=gradle; [ -x ./gradlew ] && G=./gradlew
  if [ "$CHECK" = 1 ]; then
    run $G --offline -q test --continue >/dev/null 2>&1 \
      && echo "  [ok] Gradle can build and run tests offline" \
      || echo "  [warn] Gradle offline test run failed. That is expected if tests fail; if the output mentions 'No cached version', rerun $0 $P online"
  else
    run $G -q test --continue >/dev/null 2>&1; echo "  Gradle distribution and dependency cache (~/.gradle) warmed"
  fi
fi

[ -f go.mod ] || [ -f pom.xml ] || [ -f build.gradle ] || [ -f build.gradle.kts ] || echo "No go.mod, pom.xml or build.gradle found in $P"
exit $status
