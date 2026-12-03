#!/usr/bin/env bash
# Save or restore the assistant's settings (macOS / Linux).
#   scripts/settings.sh export [FILE]   default FILE: ~/lca-settings.json
#   scripts/settings.sh import FILE     put saved config back into this repo
# To reinstall everything from a saved file: scripts/setup.sh --restore FILE
set -euo pipefail
LCA_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
case "${1:-}" in
  export) python3 -I "$LCA_HOME/scripts/lib/settings.py" export "${2:-$HOME/lca-settings.json}" "$LCA_HOME" ;;
  import) python3 -I "$LCA_HOME/scripts/lib/settings.py" import "${2:?usage: settings.sh import FILE}" "$LCA_HOME" ;;
  *) sed -n '2,5p' "$0"; exit 2 ;;
esac
