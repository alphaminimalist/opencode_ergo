"""A scripted stand-in for Ollama, for fast deterministic tests of the assistant.

It answers the Ollama and OpenAI-compatible endpoints OpenCode uses, but instead of
running a model it follows instructions embedded in the user's message:

    RUN: <command>              ask OpenCode to run this shell command
    EDIT: <path>                ask OpenCode to overwrite <path> with "edited by mock"
    SAY: <text>                 reply with this text and stop

After a tool result comes back it replies "MOCK-RESULT: <status>" and stops, so a test
can read whether the action was allowed, asked or denied from OpenCode's own output.
Every request body is saved to the capture directory for inspection.

    python3 mock_ollama.py --port 11434 --capture /tmp/captures
"""
import argparse
import json
import os
import re
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

MODELS = ["lca-coder:latest", "lca-coder-64k:latest", "lca-light:latest"]
ARGS = None
COUNTER = [0]


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return "".join(p.get("text", "") for p in content if isinstance(p, dict))
    return ""


def decide(messages, tools):
    """Return ("tool", name, arguments) or ("text", reply)."""
    last = messages[-1] if messages else {}
    if last.get("role") == "tool":
        return ("text", "MOCK-RESULT: " + text_of(last.get("content"))[:300].replace("\n", " "))
    user = next((text_of(m.get("content")) for m in reversed(messages) if m.get("role") == "user"), "")
    names = {t.get("function", {}).get("name"): t.get("function", {}) for t in tools or []}
    m = re.search(r"RUN: (.+)", user, re.S)
    if m:
        shell = next((n for n in names if n in ("shell", "bash")), "shell")
        return ("tool", shell, {"command": m.group(1).strip()})
    m = re.search(r"EDIT: (\S+)", user)
    if m:
        # Uses the write tool even when it is not offered, to check that OpenCode refuses it.
        return ("tool", "write", {"path": m.group(1), "content": "edited by mock\n"})
    m = re.search(r"SAY: (.+)", user)
    return ("text", m.group(1).strip() if m else "MOCK-OK")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def send_json(self, obj, code=200):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_HEAD(self):
        self.send_response(200)
        self.end_headers()

    def do_GET(self):
        p = self.path.split("?")[0]
        if p == "/api/version":
            return self.send_json({"version": "0.40.19"})
        if p == "/api/tags":
            return self.send_json({"models": [{"name": n, "model": n, "size": 1, "digest": "mock", "modified_at": "2026-12-01T00:00:00Z",
                                                "details": {"family": "qwen35", "parameter_size": "9B", "quantization_level": "Q4_K_M"}} for n in MODELS]})
        if p == "/api/ps":
            return self.send_json({"models": []})
        if p == "/v1/models":
            return self.send_json({"object": "list", "data": [{"id": n, "object": "model", "owned_by": "mock"} for n in MODELS]})
        return self.send_json({"ok": True})

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n) if n else b"{}"
        try:
            req = json.loads(raw or b"{}")
        except ValueError:
            req = {}
        p = self.path.split("?")[0]
        if p == "/api/show":
            name = req.get("model") or req.get("name") or ""
            ctx = 65536 if "64k" in name else 32768
            return self.send_json({"capabilities": ["completion", "tools"], "details": {"family": "qwen35"},
                                   "model_info": {"general.architecture": "qwen35", "qwen35.context_length": ctx},
                                   "parameters": f"num_ctx {ctx}"})
        if p.endswith("/chat/completions"):
            COUNTER[0] += 1
            if ARGS.capture:
                os.makedirs(ARGS.capture, exist_ok=True)
                with open(os.path.join(ARGS.capture, f"req-{COUNTER[0]:03d}.json"), "w") as f:
                    json.dump(req, f, indent=1)
            return self.chat(req)
        return self.send_json({"ok": True})

    def chat(self, req):
        kind = decide(req.get("messages", []), req.get("tools"))
        model = req.get("model", "lca-coder:latest")
        cid = f"chatcmpl-mock{COUNTER[0]}"
        if kind[0] == "tool":
            delta = {"role": "assistant", "content": None, "tool_calls": [{"index": 0, "id": f"call_mock{COUNTER[0]}", "type": "function",
                     "function": {"name": kind[1], "arguments": json.dumps(kind[2])}}]}
            finish = "tool_calls"
        else:
            delta = {"role": "assistant", "content": kind[1]}
            finish = "stop"
        usage = {"prompt_tokens": 10, "completion_tokens": 5, "total_tokens": 15}
        if not req.get("stream"):
            msg = dict(delta)
            return self.send_json({"id": cid, "object": "chat.completion", "created": int(time.time()), "model": model,
                                   "choices": [{"index": 0, "message": msg, "finish_reason": finish}], "usage": usage})
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        chunks = [{"choices": [{"index": 0, "delta": delta, "finish_reason": None}]},
                  {"choices": [{"index": 0, "delta": {}, "finish_reason": finish}], "usage": usage}]
        for c in chunks:
            c.update({"id": cid, "object": "chat.completion.chunk", "created": int(time.time()), "model": model})
            self.wfile.write(b"data: " + json.dumps(c).encode() + b"\n\n")
        self.wfile.write(b"data: [DONE]\n\n")
        self.wfile.flush()


def main():
    global ARGS
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=11434)
    ap.add_argument("--capture", default="")
    ARGS = ap.parse_args()
    ThreadingHTTPServer(("127.0.0.1", ARGS.port), Handler).serve_forever()


if __name__ == "__main__":
    main()
