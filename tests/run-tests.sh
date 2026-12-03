#!/usr/bin/env bash
# Fast checks (about 30 seconds, no model needed). See tests/run_tests.py.
# On Linux it runs with networking switched off, which also proves nothing needs the internet.
# On macOS quit Ollama first (menu bar icon > Quit), because the test uses its port.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$(uname -s)" = "Linux" ] && command -v unshare >/dev/null 2>&1 && unshare -rn true 2>/dev/null; then
  echo "Running with networking switched off (Linux network namespace)."
  exec unshare -rn bash -c 'python3 -I "$1/scripts/lib/lo_up.py" && exec python3 -I "$1/tests/run_tests.py"' _ "$ROOT"
fi
exec python3 -I "$ROOT/tests/run_tests.py"
