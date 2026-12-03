#!/usr/bin/env bash
# Undo setup (macOS / Linux).
#
#   scripts/uninstall.sh            remove the lca command, PATH entry, model aliases and
#                                   state; keep Ollama, OpenCode and the downloaded model
#   scripts/uninstall.sh --purge    remove EVERYTHING setup added, leaving no trace:
#                                   saves ~/lca-settings.json first, then removes the models
#                                   it downloaded, OpenCode/Node/Ollama if setup installed
#                                   them, their data folders, the Ollama setting it changed
#                                   (restoring your original), and this repository folder
#     --no-save                     with --purge: do not write ~/lca-settings.json
#     --yes                         do not ask for confirmation
#
# Purge only removes what .lca/installed.env says setup added. Tools you had before
# setup are left alone. Reinstall later with: scripts/setup.sh --restore ~/lca-settings.json
set -uo pipefail
LCA_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="$LCA_HOME/.lca"
PURGE=0; SAVE=1; YES=0
for a in "$@"; do
  case "$a" in --purge) PURGE=1 ;; --no-save) SAVE=0 ;; --yes) YES=1 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;; *) echo "unknown option $a" >&2; exit 2 ;; esac
done
# shellcheck disable=SC1091
[ -f "$STATE/installed.env" ] && . "$STATE/installed.env"
done_() { printf '  removed %s\n' "$*"; }

if [ "$PURGE" = 1 ] && [ "$YES" = 0 ]; then
  echo "This removes everything the local coding assistant setup added, including"
  echo "$LCA_HOME itself. Tools you already had before setup are kept."
  read -r -p "Continue? [y/N] " ans; [ "$ans" = y ] || [ "$ans" = Y ] || exit 0
fi

if [ "$PURGE" = 1 ] && [ "$SAVE" = 1 ]; then
  echo "Saving settings"
  python3 -I "$LCA_HOME/scripts/lib/settings.py" export "$HOME/lca-settings.json" "$LCA_HOME"
fi

echo "Removing the lca command"
if [ -L "$HOME/.local/bin/lca" ] && [ "$(readlink "$HOME/.local/bin/lca")" = "$LCA_HOME/bin/lca" ]; then
  rm "$HOME/.local/bin/lca" && done_ "~/.local/bin/lca"
  rmdir "$HOME/.local/bin" 2>/dev/null && done_ "empty ~/.local/bin"
fi
for rc in "$HOME/.zshrc" "$HOME/.bashrc"; do
  if grep -q "# >>> local-coding-assistant >>>" "$rc" 2>/dev/null; then
    # Remove the marked block and the blank line setup put before it.
    python3 -I -c 'import re,sys; p=sys.argv[1]; s=open(p).read(); open(p,"w").write(re.sub(r"\n?# >>> local-coding-assistant >>>\n.*?# <<< local-coding-assistant <<<\n?", "", s, flags=re.S))' "$rc"
    done_ "PATH block from $rc"
    [ "$PURGE" = 1 ] && rm -f "$rc.bak.lca"
  fi
done

if command -v ollama >/dev/null 2>&1; then
  echo "Removing model aliases"
  for m in lca-coder lca-coder-64k lca-light; do ollama rm "$m" >/dev/null 2>&1 && done_ "alias $m"; done
fi

if [ "$PURGE" = 0 ]; then
  rm -rf "$STATE" && done_ "$STATE"
  echo
  echo "Kept: Ollama, OpenCode, the downloaded model, ~/.ollama/server.json."
  echo "Remove everything with: $0 --purge"
  exit 0
fi

# ------------------------------------------------------------------ purge
echo "Removing downloaded models"
for m in mimo-v2.6:9b bonsai-2:9b; do
  key="PULLED_$(printf '%s' "$m" | tr -c 'A-Za-z0-9' '_')"
  if [ "${!key:-0}" = 1 ] && command -v ollama >/dev/null 2>&1; then ollama rm "$m" >/dev/null 2>&1 && done_ "model $m"; fi
done

# Stop an Ollama server started by lca/setup for this user, so files can be removed.
pkill -u "$(id -u)" -f "ollama serve" 2>/dev/null && done_ "running ollama serve"

echo "Restoring Ollama settings"
SJ="$HOME/.ollama/server.json"
case "${SERVER_JSON:-none}" in
  created) rm -f "$SJ" && done_ "$SJ (setup created it)" ;;
  backup:*) B="${SERVER_JSON#backup:}"; [ -f "$B" ] && mv "$B" "$SJ" && echo "  restored your original $SJ" ;;
esac
if [ "${OLLAMA_HOME_EXISTED:-1}" = 0 ]; then rm -rf "$HOME/.ollama" && done_ "~/.ollama (did not exist before setup)"; fi

if [ "${OPENCODE_INSTALLED_BY_LCA:-0}" = 1 ] && command -v npm >/dev/null 2>&1; then
  echo "Removing OpenCode"
  npm uninstall -g @opencode/cli >/dev/null 2>&1 && done_ "OpenCode (npm @opencode/cli)"
fi
if [ "${OPENCODE_DATA_EXISTED:-1}" = 0 ]; then
  for d in "$HOME/.local/share/opencode" "$HOME/.local/state/opencode" "$HOME/.cache/opencode" "$HOME/.config/opencode" "${TMPDIR:-/tmp}/opencode"; do
    [ -e "$d" ] && rm -rf "$d" && done_ "$d"
  done
else
  echo "  kept OpenCode data folders: they existed before setup (your own OpenCode use)"
fi

if [ "${NODE_INSTALLED_BY_LCA:-0}" = brew ]; then brew uninstall node >/dev/null 2>&1 && done_ "Node.js (Homebrew)"; fi

case "${OLLAMA_INSTALLED_BY_LCA:-none}" in
  brew)
    echo "Removing Ollama"
    brew uninstall ollama >/dev/null 2>&1 && done_ "Ollama (Homebrew)" ;;
  linux-script)
    echo "Removing Ollama (Ollama's documented Linux uninstall; asks for sudo)"
    sudo systemctl stop ollama 2>/dev/null; sudo systemctl disable ollama 2>/dev/null
    sudo rm -f /etc/systemd/system/ollama.service
    OB="$(command -v ollama)"
    [ -n "$OB" ] && sudo rm -rf "$(dirname "$(dirname "$OB")")/lib/ollama" && sudo rm -f "$OB"
    sudo userdel ollama 2>/dev/null; sudo groupdel ollama 2>/dev/null
    sudo rm -rf /usr/share/ollama
    done_ "Ollama service, binary, libraries and service user" ;;
esac

echo "Removing $LCA_HOME"
[ "$SAVE" = 1 ] && echo "Your settings are in $HOME/lca-settings.json. Reinstall later with: scripts/setup.sh --restore ~/lca-settings.json"
cd / && exec rm -rf -- "$LCA_HOME"
