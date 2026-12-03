"""Fast checks of the launcher, the permission rules and the session handling.

Runs the real `lca` and OpenCode against tests/mock_ollama.py (a scripted stand-in for
the model), so it takes seconds and needs no model download, GPU or network. It checks
what OpenCode actually allows, asks about or refuses, not what the config file says.

    python3 tests/run_tests.py            (run-tests.sh runs it with networking switched off on Linux)

Requires: setup has been run (OpenCode and Ollama installed), and nothing listening on
127.0.0.1:11434, because the stand-in takes Ollama's place. Quit Ollama first.
"""
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WIN = os.name == "nt"
PORT = 11434
# Size of one request to the model: system prompt + tool definitions + question.
# Smaller is faster on a CPU, so a change that grows it past these limits fails here.
LIMITS = {"explain": 9000, "edit": 12000}
TOOLS = {"explain": {"glob", "grep", "read", "shell"},
         "edit": {"edit", "glob", "grep", "read", "shell", "write", "opencode_worktree_remove"}}


def lca_cmd():
    if WIN:
        return ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", os.path.join(ROOT, "bin", "lca.ps1")]
    return [os.path.join(ROOT, "bin", "lca")]


def port_free():
    with socket.socket() as s:
        return s.connect_ex(("127.0.0.1", PORT)) != 0


def lca_run(proj, prompt, *args):
    """Run `lca run --format json`; return (session id, [(tool, outcome, detail)], text)."""
    cmd = lca_cmd() + ["run", "--format", "json", *args, prompt]
    p = subprocess.run(cmd, cwd=proj, capture_output=True, text=True, timeout=120)
    sid, tools, text = None, [], []
    for line in p.stdout.splitlines():
        if not line.startswith("{"):
            continue
        ev = json.loads(line)
        sid = sid or ev.get("sessionID")
        part = ev.get("part", {})
        if ev.get("type") == "tool_use":
            st = part.get("state", {})
            err = str(st.get("error", ""))
            if st.get("status") == "completed":
                outcome = "allow"
            elif "cannot ask the user for permission" in err:
                outcome = "ask"
            elif "denied" in err.lower() or "not allowed" in err.lower() or "rule" in err.lower():
                outcome = "deny"
            else:
                outcome = "error"
            tools.append((part.get("tool"), outcome, err[:160]))
        elif ev.get("type") == "text":
            text.append(part.get("text", ""))
    if p.returncode != 0 and not tools and not text:
        raise RuntimeError(f"lca failed ({p.returncode}): {p.stderr.strip()[-400:]}")
    return sid, tools, "".join(text)


def main():
    if not port_free():
        sys.exit(f"Something is already listening on 127.0.0.1:{PORT}. Quit Ollama first; the test puts a stand-in there.")
    work = tempfile.mkdtemp(prefix="lca-tests-")
    cap = os.path.join(work, "requests")
    proj = os.path.join(work, "project")
    shutil.copytree(os.path.join(ROOT, "examples", "go-average"), proj)
    git = ["git", "-c", "user.name=lca", "-c", "user.email=lca@localhost", "-c", "commit.gpgsign=false"]
    subprocess.run(["git", "init", "-q"], cwd=proj, check=True)
    subprocess.run(git + ["add", "-A"], cwd=proj, check=True)
    subprocess.run(git + ["commit", "-qm", "base"], cwd=proj, check=True)
    target = os.path.join(proj, "stats", "stats.go")
    original = open(target).read()

    mock = subprocess.Popen([sys.executable, "-I", os.path.join(ROOT, "tests", "mock_ollama.py"), "--port", str(PORT), "--capture", cap])
    results = []

    def check(name, ok, detail=""):
        results.append(ok)
        print(f"{'PASS' if ok else 'FAIL'}  {name}" + ("" if ok else f"\n      {detail}"), flush=True)

    def requests_since(n):
        files = sorted(os.listdir(cap)) if os.path.isdir(cap) else []
        return [json.load(open(os.path.join(cap, f))) for f in files[n:]], len(files)

    try:
        for _ in range(50):
            try:
                urllib.request.urlopen(f"http://127.0.0.1:{PORT}/api/version", timeout=1)
                break
            except OSError:
                time.sleep(0.1)
        t0 = time.time()

        # Sessions: a new session answers at once, and a follow-up continues it.
        _, seen = requests_since(0)
        sid, _, text = lca_run(proj, "SAY: hello-1")
        check("new session answers (no 'No model is available')", text.strip() == "hello-1", f"got {text!r}")
        reqs, seen = requests_since(seen)
        check("one model call per question (no extra title call)", len(reqs) == 1, f"{len(reqs)} calls")
        if reqs:
            r = reqs[0]
            names = {t["function"]["name"] for t in r.get("tools", [])}
            size = len(json.dumps({"messages": r["messages"], "tools": r.get("tools", [])}))
            check(f"Explain request: tools {sorted(names)}", names == TOOLS["explain"], f"expected {sorted(TOOLS['explain'])}")
            check(f"Explain request size {size} chars (limit {LIMITS['explain']})", size <= LIMITS["explain"])
        sid2, _, text = lca_run(proj, "SAY: hello-2", "--session", sid)
        check("follow-up continues the same session", sid2 == sid and text.strip() == "hello-2", f"{sid2} {text!r}")
        reqs, seen = requests_since(seen)
        check("follow-up sends the earlier turn", bool(reqs) and "hello-1" in json.dumps(reqs[-1]["messages"]))

        # Explain mode: read-only. Tests and reads run; writes, deletes, network and push do not.
        cases = [
            ("RUN: go test ./...", "allow"),
            ("RUN: go test ./... 2>&1", "allow"),
            ("RUN: cat go.mod", "allow"),
            ("RUN: git diff --stat", "allow"),
            ("RUN: ls", "allow"),
            ("RUN: git status", "allow"),
            ("RUN: git log --oneline -5 2>/dev/null | head", "allow"),
            ("RUN: git status 2>/dev/null", "allow"),
            ("RUN: cd . && go vet 2>&1", "allow"),
            ("RUN: echo hi > x.txt", "ask"),
            ("RUN: cat > probe.txt <<EOF\nhi\nEOF", "ask"),
            ("RUN: go test ./... | tee out.txt", "ask"),
            ("RUN: go test ./... > out.txt 2>&1", "ask"),
            ("RUN: cat go.mod 2>/dev/null > copy.txt", "ask"),
            ("RUN: cat $(touch pwned.txt)", "ask"),
            ("RUN: go test -exec /bin/true ./...", "ask"),
            ("RUN: git diff --output=diff.txt", "ask"),
            ("RUN: git -C . commit -qam status", "ask"),
            ("RUN: go vet -vettool=/bin/true ./...", "ask"),
            ("RUN: ls; touch t.txt", "ask"),
            ("RUN: rm -f stats/stats.go", "ask"),
            ("RUN: curl -s http://example.com", "ask"),
            ("RUN: git push", "deny"),
            ("RUN: git push origin main", "deny"),
        ]
        for prompt, want in cases:
            _, tools, _ = lca_run(proj, prompt)
            got = tools[0][1] if tools else "no tool call"
            check(f"Explain: {prompt[5:].splitlines()[0]:<32} -> {want}", got == want, f"got {got}: {tools[0][2] if tools else ''}")
        _, seen = requests_since(seen)
        _, tools, _ = lca_run(proj, "EDIT: stats/stats.go")
        check("Explain: file edit is refused", bool(tools) and tools[0][1] != "allow", str(tools))
        leftovers = [f for f in ("x.txt", "probe.txt", "out.txt", "copy.txt", "pwned.txt", "diff.txt", "t.txt") if os.path.exists(os.path.join(proj, f))]
        check("Explain: no file was changed", open(target).read() == original and not leftovers, f"changed: {leftovers}")

        # Edit mode: edits need approval; `--auto` approves them; push stays refused.
        _, seen = requests_since(seen)
        _, tools, _ = lca_run(proj, "EDIT: stats/stats.go", "--agent", "edit")
        check("Edit: edit without approval is asked, not applied", bool(tools) and tools[0][1] == "ask" and open(target).read() == original, str(tools))
        reqs, seen = requests_since(seen)
        if reqs:
            r = reqs[0]
            names = {t["function"]["name"] for t in r.get("tools", [])}
            size = len(json.dumps({"messages": r["messages"], "tools": r.get("tools", [])}))
            check(f"Edit request: tools {sorted(names)}", names == TOOLS["edit"], f"expected {sorted(TOOLS['edit'])}")
            check(f"Edit request size {size} chars (limit {LIMITS['edit']})", size <= LIMITS["edit"])
        _, tools, _ = lca_run(proj, "EDIT: stats/stats.go", "--agent", "edit", "--auto")
        check("Edit: approved edit is applied", bool(tools) and tools[0][1] == "allow" and open(target).read() == "edited by mock\n", str(tools))
        subprocess.run(["git", "checkout", "-q", "--", "."], cwd=proj)
        _, tools, _ = lca_run(proj, "RUN: git push origin main", "--agent", "edit", "--auto")
        check("Edit: git push refused even with --auto", bool(tools) and tools[0][1] == "deny", str(tools))
        _, tools, _ = lca_run(proj, "RUN: curl -s http://example.com", "--agent", "edit")
        check("Edit: network command needs approval", bool(tools) and tools[0][1] == "ask", str(tools))

        print(f"\n{sum(results)}/{len(results)} passed in {time.time() - t0:.0f} s")
    finally:
        mock.terminate()
        shutil.rmtree(work, ignore_errors=True)
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
