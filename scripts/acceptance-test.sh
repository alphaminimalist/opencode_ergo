#!/usr/bin/env bash
# End-to-end acceptance test (macOS / Linux).
#
#   scripts/acceptance-test.sh            use the Go example (disconnect Wi-Fi first)
#   scripts/acceptance-test.sh --java     use the Java/Maven example
#   scripts/acceptance-test.sh --offline  Linux only: block all outbound traffic,
#                                         keep localhost (runs in a network namespace)
#   scripts/acceptance-test.sh --yes      approve the fix without asking
#
# Steps: copy the buggy example to a temp folder, start a fresh assistant session,
# ask "Why is this test failing?", approve and apply the fix, show the diff and the
# real test output, then ask a follow-up in the same session.
set -euo pipefail
LCA_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LANG_DIR="go-average"; OFFLINE=0; YES=0
for a in "$@"; do
  case "$a" in
    --java) LANG_DIR="java-average" ;;
    --offline) OFFLINE=1 ;;
    --yes) YES=1 ;;
    *) echo "unknown option $a" >&2; exit 2 ;;
  esac
done

# --offline: re-run this script inside a network namespace with only loopback.
if [ "$OFFLINE" = 1 ] && [ -z "${LCA_IN_NETNS:-}" ]; then
  [ "$(uname -s)" = "Linux" ] || { echo "--offline needs Linux. On macOS/Windows, turn off Wi-Fi and unplug Ethernet instead." >&2; exit 2; }
  exec unshare -rn env LCA_IN_NETNS=1 bash -c \
    'python3 -I "$0/scripts/lib/lo_up.py" || exit 1
     OLLAMA_HOST=127.0.0.1:11434 OLLAMA_NO_CLOUD=1 nohup ollama serve >/tmp/lca-netns-ollama.log 2>&1 &
     sleep 3; exec "$0/scripts/acceptance-test.sh" "$@"' \
    "$LCA_HOME" "$@"
fi

hr() { printf '\n==================== %s ====================\n' "$*"; }
LCA="$LCA_HOME/bin/lca"
W="$(mktemp -d "${TMPDIR:-/tmp}/lca-accept.XXXXXX")"
cp -R "$LCA_HOME/examples/$LANG_DIR/." "$W/"
cd "$W"
git init -q && git add -A && git -c user.name=lca -c user.email=lca@localhost -c commit.gpgsign=false commit -qm "buggy baseline"
if [ "$LANG_DIR" = go-average ]; then TEST_CMD="go test ./..."; else TEST_CMD="mvn -o -q -B test"; fi
# Maven's generic help lines hide the failing assertion; leave them out of the excerpt.
NOISE='^(Picked up|\[INFO\])|^\[ERROR\] *$|Help 1|-e switch|-X switch|dump files|For more information|individual test results'
# OpenCode session IDs look like ses_ followed by 26 letters/digits.
SID="ses_lcaaccept$(date +%Y%m%d%H%M%S)$(printf %03d $((RANDOM % 1000)))"

hr "Network"
if curl -sS -m 5 -o /dev/null https://ollama.com 2>/dev/null; then
  echo "WARNING: the internet is reachable. For the real offline test, disconnect first (or use --offline on Linux)."
else
  echo "Internet unreachable: OK (offline)."
fi
curl -fsS http://127.0.0.1:11434/api/version >/dev/null 2>&1 && echo "Ollama on 127.0.0.1:11434: OK" || echo "Ollama not running yet; lca will start it."
echo "Project copy: $W"
echo "Session:      $SID"

hr "Before: $TEST_CMD"
$TEST_CMD 2>&1 | grep -vE "$NOISE" | tail -8 || true

t0=$(date +%s)
hr "Q1 (Explain mode): Why is this test failing?"
"$LCA" run --session "$SID" --title "acceptance $LANG_DIR" "Why is this test failing?"
t1=$(date +%s); echo "[took $((t1-t0))s]"

hr "Approve the fix"
if [ "$YES" = 1 ]; then ans=y; else read -r -p "Apply the proposed fix? [y/N] " ans; fi
[ "$ans" = y ] || [ "$ans" = Y ] || { echo "Not approved; stopping. Workspace: $W"; exit 0; }
# The interactive `lca` asks you to approve each edit in its own prompt. `run`
# has no interactive prompt, so this script asks above and then passes --auto,
# which approves only actions that are not explicitly denied (git push stays denied).
t2=$(date +%s)
hr "Q2 (Edit mode): apply the fix and rerun the test"
"$LCA" run --session "$SID" --agent edit --auto "Apply the fix you proposed. Then rerun the failing test and show me the output."
t3=$(date +%s); echo "[took $((t3-t2))s]"

hr "Diff"
git --no-pager diff --stat
git --no-pager diff

hr "After: $TEST_CMD (run by this script, not by the model)"
set +e
$TEST_CMD 2>&1 | grep -vE "$NOISE" | tail -8
rc=${PIPESTATUS[0]}
set -e
[ "$rc" = 0 ] && echo "RESULT: tests pass" || echo "RESULT: tests still fail (exit $rc)"

t4=$(date +%s)
hr "Q3 (same session): What edge case did we miss?"
"$LCA" run --session "$SID" --agent explain "What edge case did we miss?"
t5=$(date +%s); echo "[took $((t5-t4))s]"

hr "Summary"
echo "Q1 $((t1-t0))s, Q2 $((t3-t2))s, Q3 $((t5-t4))s; final test exit code $rc; workspace $W"
exit "$rc"
