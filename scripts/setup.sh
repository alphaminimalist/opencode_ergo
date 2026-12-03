#!/usr/bin/env bash
# One-time ONLINE setup for macOS and Linux.
#
#   scripts/setup.sh                        detect hardware, install, download the recommended model
#   scripts/setup.sh --check                only print the hardware report and recommendation
#   scripts/setup.sh --profile light        force a profile: coder | coder-64k | light
#   scripts/setup.sh --with-light           also install the light fallback used by `lca --light`
#   scripts/setup.sh --restore FILE         reinstall using settings saved by `scripts/settings.sh export`
#   scripts/setup.sh --no-path              do not add `lca` to your PATH
#
# Safe to rerun: it reuses what is already installed and downloads nothing twice.
# It records what it installed in .lca/installed.env so `uninstall.sh --purge`
# removes exactly that and nothing you had before.
set -euo pipefail

LCA_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STATE="$LCA_HOME/.lca"
MANIFEST="$STATE/installed.env"
OPENCODE_VERSION="2.4.4"
OLLAMA_ADDR="127.0.0.1:11434"
RESERVE_GB=8   # kept free for the OS, your editor/IDE and a Java or Go build

PROFILE=""; CHECK_ONLY=0; ADD_PATH=1; RESTORE=""; WITH_LIGHT=0
while [ $# -gt 0 ]; do
  case "$1" in
    --check) CHECK_ONLY=1 ;;
    --profile) PROFILE="${2:-}"; shift ;;
    --restore) RESTORE="${2:-}"; shift ;;
    --no-path) ADD_PATH=0 ;;
    --with-light) WITH_LIGHT=1 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARNING: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
# Record a fact about what setup did, keeping the value from the first run.
mset() { mkdir -p "$STATE"; grep -q "^$1=" "$MANIFEST" 2>/dev/null || printf '%s=%s\n' "$1" "$2" >> "$MANIFEST"; }

if [ -n "$RESTORE" ]; then
  [ -f "$RESTORE" ] || die "settings file not found: $RESTORE"
  say "Restoring settings from $RESTORE"
  python3 -I "$LCA_HOME/scripts/lib/settings.py" import "$RESTORE" "$LCA_HOME"
  [ -n "$PROFILE" ] || PROFILE="$(python3 -I "$LCA_HOME/scripts/lib/settings.py" profile "$RESTORE")"
fi

# ---------------------------------------------------------------- hardware
OS="$(uname -s)"; ARCH="$(uname -m)"
case "$OS" in
  Darwin)
    CPU="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)"
    RAM_GB=$(( $(sysctl -n hw.memsize) / 1073741824 ))
    if [ "$ARCH" = "arm64" ]; then GPU="Apple Silicon GPU (Metal), unified memory shared with RAM"; else GPU="$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F': ' '/Chipset Model/{print $2; exit}')"; fi
    ;;
  Linux)
    CPU="$(awk -F': ' '/model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null)"
    [ -n "$CPU" ] || CPU="$(lscpu 2>/dev/null | awk -F': +' '/Model name/{print $2; exit}')"
    RAM_GB=$(( $(awk '/MemTotal/{print $2}' /proc/meminfo) / 1048576 ))
    if command -v nvidia-smi >/dev/null 2>&1; then
      GPU="$(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>/dev/null | head -1)"
    elif command -v rocm-smi >/dev/null 2>&1; then GPU="AMD GPU (ROCm)"
    else GPU="none detected (CPU inference)"; fi
    ;;
  *) die "unsupported OS $OS. On Windows use scripts\\setup.ps1" ;;
esac
CORES="$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo ?)"
FREE_GB=$(( $(df -Pk "$HOME" | awk 'NR==2{print $4}') / 1048576 ))
BUDGET_GB=$(( RAM_GB - RESERVE_GB ))

if [ -z "$PROFILE" ]; then
  # Measured memory use (model + context, text-only alias): coder 6.6 GB, coder-64k 7.6 GB, light 3.7 GB.
  if   [ "$RAM_GB" -ge 24 ]; then PROFILE="coder-64k"
  elif [ "$BUDGET_GB" -ge 7 ]; then PROFILE="coder"
  else PROFILE="light"; fi
fi
case "$PROFILE" in
  coder)     BASE="mimo-v2.6:9b"; TAG="lca-coder";     NEED_GB=9;  DESC="MiMo V2.6 9B, Q4_K_M, 32k context (about 6.6 GB in memory)" ;;
  coder-64k) BASE="mimo-v2.6:9b"; TAG="lca-coder-64k"; NEED_GB=9;  DESC="MiMo V2.6 9B, Q4_K_M, 64k context (about 7.6 GB in memory)" ;;
  light)     BASE="bonsai-2:9b";  TAG="lca-light";     NEED_GB=5;  DESC="Bonsai 2 9B, ternary weights, 32k context (about 3.7 GB in memory)" ;;
  *) die "unknown profile '$PROFILE' (use coder, coder-64k or light)" ;;
esac

say "Hardware"
printf '  OS / arch     : %s %s\n' "$OS" "$ARCH"
printf '  CPU           : %s (%s cores)\n' "$CPU" "$CORES"
printf '  Memory        : %s GB (%s GB reserved for OS, editor and builds)\n' "$RAM_GB" "$RESERVE_GB"
printf '  GPU           : %s\n' "${GPU:-unknown}"
printf '  Free disk     : %s GB in %s\n' "$FREE_GB" "$HOME"
say "Recommendation: profile '$PROFILE'"
printf '  %s\n' "$DESC"
[ "$CHECK_ONLY" = 1 ] && exit 0
[ "$WITH_LIGHT" = 1 ] && [ "$PROFILE" != light ] && NEED_GB=$(( NEED_GB + 4 ))
[ "$FREE_GB" -ge "$NEED_GB" ] || die "need about $NEED_GB GB free disk for the model; only $FREE_GB GB free"

# What existed before the first setup run (used by uninstall --purge).
[ -d "$HOME/.local/share/opencode" ] && mset OPENCODE_DATA_EXISTED 1 || mset OPENCODE_DATA_EXISTED 0
[ -d "$HOME/.ollama" ] && mset OLLAMA_HOME_EXISTED 1 || mset OLLAMA_HOME_EXISTED 0

# ---------------------------------------------------------------- Ollama
say "Ollama"
if command -v ollama >/dev/null 2>&1; then
  echo "  already installed: $(ollama --version 2>/dev/null | tail -1)"
  mset OLLAMA_INSTALLED_BY_LCA none
elif [ "$OS" = "Darwin" ]; then
  command -v brew >/dev/null 2>&1 || die "install Homebrew (https://brew.sh) or the Ollama app (https://ollama.com/download), then rerun"
  brew install ollama
  mset OLLAMA_INSTALLED_BY_LCA brew
else
  echo "  installing with the official script (asks for sudo)"
  curl -fsSL https://ollama.com/install.sh | sh
  mset OLLAMA_INSTALLED_BY_LCA linux-script
fi

# Turn off Ollama's cloud models and web search for this user (Ollama's documented switch).
mkdir -p "$HOME/.ollama"
SJ="$HOME/.ollama/server.json"
if [ -f "$SJ" ] && grep -q '"disable_ollama_cloud"[[:space:]]*:[[:space:]]*true' "$SJ"; then
  echo "  cloud features already disabled in $SJ"
  mset SERVER_JSON none
else
  if [ -f "$SJ" ]; then
    BAK="$SJ.bak.$(date +%Y%m%d%H%M%S)"; cp "$SJ" "$BAK"; mset SERVER_JSON "backup:$BAK"
  else
    mset SERVER_JSON created
  fi
  python3 - "$SJ" <<'PY' 2>/dev/null || echo '{"disable_ollama_cloud": true}' > "$SJ"
import json, os, sys
p = sys.argv[1]
d = json.load(open(p)) if os.path.exists(p) and os.path.getsize(p) else {}
d["disable_ollama_cloud"] = True
json.dump(d, open(p, "w"), indent=2)
PY
  echo "  disabled Ollama cloud features in $SJ"
fi

export OLLAMA_HOST="$OLLAMA_ADDR"
if ! curl -fsS "http://$OLLAMA_ADDR/api/version" >/dev/null 2>&1; then
  mkdir -p "$STATE"
  OLLAMA_NO_CLOUD=1 nohup ollama serve >"$STATE/ollama.log" 2>&1 &
  for _ in $(seq 1 30); do curl -fsS "http://$OLLAMA_ADDR/api/version" >/dev/null 2>&1 && break; sleep 1; done
fi
curl -fsS "http://$OLLAMA_ADDR/api/version" >/dev/null 2>&1 || die "Ollama is not answering on $OLLAMA_ADDR"

# ---------------------------------------------------------------- model
# install_model BASE TAG: download BASE (once) and create the lca alias TAG from it.
install_model() {
  local base="$1" tag="$2" key mf
  # PULLED_<model>=1 means setup downloaded it, so a purge may delete it.
  key="PULLED_$(printf '%s' "$base" | tr -c 'A-Za-z0-9' '_')"
  if curl -fsS "http://$OLLAMA_ADDR/api/show" -d "{\"model\":\"$base\"}" >/dev/null 2>&1; then mset "$key" 0; else mset "$key" 1; fi
  ollama pull "$base"
  # Make the alias text-only. The base model also ships an image encoder that takes 0.6-0.9 GB
  # of memory and is never used for code: keep the weights (the first FROM line), leave the
  # encoder out, and add our settings (context size) from models/$tag.Modelfile.
  # If that fails for any reason, fall back to the plain alias, which includes the encoder.
  mkdir -p "$STATE"
  mf="$STATE/$tag.Modelfile"
  if ollama show --modelfile "$base" | awk '/^FROM /{if(seen++)next} {print}' >"$mf" \
    && grep -v -E '^[[:space:]]*(#|FROM[[:space:]])' "$LCA_HOME/models/$tag.Modelfile" >>"$mf" \
    && ollama create "$tag" -f "$mf" \
    && curl -fsS "http://$OLLAMA_ADDR/api/show" -d "{\"model\":\"$tag\"}" | grep -q '"tools"'; then
    echo "  created $tag without the unused image encoder"
  else
    echo "  could not build the text-only alias; creating the standard one"
    ollama create "$tag" -f "$LCA_HOME/models/$tag.Modelfile"
  fi
  rm -f "$mf"
}
say "Model: $BASE (only this model is downloaded)"
install_model "$BASE" "$TAG"
if [ "$WITH_LIGHT" = 1 ] && [ "$TAG" != lca-light ]; then
  say "Light fallback for lca --light: bonsai-2:9b"
  install_model bonsai-2:9b lca-light
fi

# ---------------------------------------------------------------- OpenCode
say "OpenCode $OPENCODE_VERSION"
if command -v opencode >/dev/null 2>&1 && opencode --version 2>/dev/null | grep -q "v$OPENCODE_VERSION"; then
  echo "  already installed"
  mset OPENCODE_INSTALLED_BY_LCA 0
else
  command -v opencode >/dev/null 2>&1 && mset OPENCODE_INSTALLED_BY_LCA 0 || mset OPENCODE_INSTALLED_BY_LCA 1
  if ! command -v npm >/dev/null 2>&1; then
    if [ "$OS" = "Darwin" ] && command -v brew >/dev/null 2>&1; then brew install node; mset NODE_INSTALLED_BY_LCA brew
    else die "Node.js (npm) is required to install OpenCode: install Node 20+ from https://nodejs.org or your package manager, then rerun"; fi
  fi
  npm install -g "@opencode/cli@$OPENCODE_VERSION" || die "npm could not install OpenCode. If it is a permissions error, see README 'npm permissions'"
fi
mset NODE_INSTALLED_BY_LCA 0
opencode --version

# ---------------------------------------------------------------- state + PATH
mkdir -p "$STATE"
printf 'LCA_PROFILE=%s\nLCA_MODEL_TAG=%s\n' "$PROFILE" "$TAG" > "$STATE/profile.env"
chmod +x "$LCA_HOME/bin/lca" "$LCA_HOME/scripts/"*.sh

# First OpenCode start while online, so anything it prepares on first use is in place.
say "Checking OpenCode can see the local model"
LCA_MODEL="local/$TAG" OPENCODE_CONFIG="$LCA_HOME/config/opencode.jsonc" \
  OPENCODE_DISABLE_AUTOUPDATE=1 OPENCODE_DISABLE_MODELS_FETCH=1 OPENCODE_DISABLE_FREE_MODELS=1 \
  opencode models --standalone | grep -q "local/$TAG" && echo "  OpenCode lists local/$TAG" \
  || warn "OpenCode did not list local/$TAG; run: $LCA_HOME/bin/lca doctor"

if [ "$ADD_PATH" = 1 ]; then
  say "Adding the lca command"
  mkdir -p "$HOME/.local/bin"
  [ -e "$HOME/.local/bin/lca" ] || mset PATH_LINK "$HOME/.local/bin/lca"
  ln -sf "$LCA_HOME/bin/lca" "$HOME/.local/bin/lca"
  echo "  linked $HOME/.local/bin/lca -> $LCA_HOME/bin/lca"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *)
      RC="$HOME/.bashrc"; [ "$(basename "${SHELL:-}")" = "zsh" ] && RC="$HOME/.zshrc"
      if ! grep -q "# >>> local-coding-assistant >>>" "$RC" 2>/dev/null; then
        [ -f "$RC" ] && cp "$RC" "$RC.bak.lca"
        printf '\n# >>> local-coding-assistant >>>\nexport PATH="$HOME/.local/bin:$PATH"\n# <<< local-coding-assistant <<<\n' >> "$RC"
        mset RC_FILE "$RC"
        echo "  added ~/.local/bin to PATH in $RC (backup: $RC.bak.lca). Open a new terminal."
      fi ;;
  esac
fi

say "Done. Next:"
echo "  1. Optional: cache your project's build dependencies:  $LCA_HOME/scripts/cache-deps.sh /path/to/project"
echo "  2. Check offline readiness:                            lca doctor"
echo "  3. Every day, in any project folder:                    lca"
