#!/usr/bin/env bash
# Offline readiness check (macOS / Linux). Uses no network except 127.0.0.1.
#   lca doctor            check the assistant
#   lca doctor <project>  also check that project's build dependencies are cached
LCA_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="$LCA_HOME/.lca"
OLLAMA_ADDR="127.0.0.1:11434"
fails=0
ok()   { printf '  [ok]   %s\n' "$*"; }
bad()  { printf '  [FAIL] %s\n' "$*"; fails=$((fails+1)); }
info() { printf '  [info] %s\n' "$*"; }

echo "Local Coding Assistant: offline check"
if [ -f "$STATE/profile.env" ]; then . "$STATE/profile.env"; ok "setup done: profile $LCA_PROFILE, model $LCA_MODEL_TAG"
else bad "setup has not been run (scripts/setup.sh)"; fi

command -v ollama >/dev/null && ok "ollama $(ollama --version 2>/dev/null | grep -o '[0-9][0-9.]*' | tail -1)" || bad "ollama not installed"
command -v opencode >/dev/null && ok "opencode $(opencode --version 2>/dev/null)" || bad "opencode not installed"

if curl -fsS "http://$OLLAMA_ADDR/api/version" >/dev/null 2>&1; then
  ok "Ollama server answering on $OLLAMA_ADDR"
  if command -v lsof >/dev/null; then
    L="$(lsof -nP -iTCP:11434 -sTCP:LISTEN 2>/dev/null | awk 'NR>1{print $9}' | sort -u | tr '\n' ' ')"
  else
    L="$(ss -ltn 2>/dev/null | awk '$4 ~ /:11434$/{print $4}' | tr '\n' ' ')"
  fi
  case "$L" in *127.0.0.1:11434*|*localhost:11434*|*"[::1]:11434"*) ok "bound to localhost only ($L)";;
    "") info "could not read the listen address";;
    *) bad "Ollama listens on $L; unset OLLAMA_HOST=0.0.0.0 so it binds 127.0.0.1 only";; esac
  if [ -n "${LCA_MODEL_TAG:-}" ]; then
    curl -fsS "http://$OLLAMA_ADDR/api/show" -d "{\"model\":\"$LCA_MODEL_TAG\"}" >/dev/null 2>&1 \
      && ok "model $LCA_MODEL_TAG is on disk" || bad "model $LCA_MODEL_TAG missing: rerun setup while online"
    if curl -fsS "http://$OLLAMA_ADDR/api/show" -d "{\"model\":\"$LCA_MODEL_TAG\"}" 2>/dev/null | grep -q '"vision"'; then
      info "model includes the unused image encoder (0.6-0.9 GB more memory); rerun setup to build the text-only alias"
    fi
  fi
else
  info "Ollama is not running now (lca starts it automatically)"
fi
grep -q '"disable_ollama_cloud"[[:space:]]*:[[:space:]]*true' "$HOME/.ollama/server.json" 2>/dev/null \
  && ok "Ollama cloud features disabled (~/.ollama/server.json)" || bad "Ollama cloud features not disabled: rerun setup"

for t in git go java mvn gradle; do
  command -v "$t" >/dev/null && info "$t: $(command -v "$t")" || info "$t: not installed"
done

P="${1:-}"
if [ -n "$P" ]; then
  echo "Project: $P"
  "$LCA_HOME/scripts/cache-deps.sh" --check "$P" || fails=$((fails+1))
fi

[ "$fails" -eq 0 ] && echo "All checks passed." || { echo "$fails check(s) failed."; exit 1; }
