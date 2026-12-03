# Local Coding Assistant

A coding assistant that runs entirely on your own computer. You talk to it in plain
English in any project folder; it reads your code, runs your tests, explains the root
cause like a senior developer pairing with you, and edits files only after you approve.

- **Offline after setup.** Inference runs in [Ollama](https://ollama.com) on `127.0.0.1`.
  The agent is [OpenCode](https://opencode.ai) 2.4.4. Cloud providers, web search, web
  fetch, sharing and update checks are switched off.
- **Free.** No accounts, API keys or per-token charges. Model weights are MIT or Apache 2.0.
- **macOS, Linux and Windows.**

Everyday use, in any project folder:

```bash
lca
```

## Setup (once, while online)

Each script detects your OS, CPU, memory, GPU and free disk, picks a model profile,
installs only what is missing, and downloads **only the selected model**.

**macOS / Linux**

```bash
git clone https://github.com/alphaminimalist/opencode_ergo ~/local-coding-assistant
```

```bash
~/local-coding-assistant/scripts/setup.sh
```

**Windows (PowerShell)**

```powershell
git clone https://github.com/alphaminimalist/opencode_ergo $HOME\local-coding-assistant
```

```powershell
powershell -ExecutionPolicy Bypass -File $HOME\local-coding-assistant\scripts\setup.ps1
```

Then open a new terminal so `lca` is on your PATH, and cache your projects' build
dependencies while you are still online (see [Offline builds](#offline-builds)):

```bash
~/local-coding-assistant/scripts/cache-deps.sh ~/code/my-service
```

Preview the hardware report and recommendation without installing anything:
`scripts/setup.sh --check` (Windows: `setup.ps1 -Check`).

Requirements: Node.js 20+ (setup installs it with Homebrew or winget if missing), and on
Linux `curl`, `python3` and `sudo` for Ollama's installer. Java, Maven, Gradle and Go are
your own tools; the assistant uses whatever is installed.

## Using it

```bash
cd ~/code/my-service
lca
```

Type questions in plain English. The session remembers everything you said until you
quit, so follow-ups work:

- "Why is this test failing?"
- "Where is the order total calculated, and who calls it?"
- "Explain this stack trace" (paste it)
- "Write a test for the empty-list case."
- "What edge case did we miss?"

**Two modes.** Press **Tab** to switch.

| Mode | What it can do | Approval |
| --- | --- | --- |
| **Explain** (default) | Read files, search, run build and test commands, propose a fix as a diff | Editing files is blocked |
| **Edit** | Everything in Explain, plus change files and rerun tests | OpenCode asks you to approve every file change |

In both modes, test commands (`go test`, `mvn test`, `./mvnw test`, `gradle test`,
`./gradlew test`, plus `--offline`/`-o` forms) and read-only commands (`ls`, `cat`,
`grep`, `git status/diff/log`, ...) run without asking. Any other shell command, and
any command that redirects output into a file (`>`), asks first. `git push` is always blocked. Answers lead with a short answer, then evidence
(file, line, real output), then the fix. Ask "go deeper" for more.

Other commands:

```bash
lca --light          # use the lighter fallback model for this session
lca run "question"   # one question, no full-screen interface (for scripts)
lca doctor           # check everything needed offline is in place
lca doctor ~/code/x  # ... and that project's build dependencies are cached
```

## Model choice

Setup reserves **8 GB** for the OS, your editor or IDE, and a Java or Go build, and picks
the strongest model that fits the rest:

| Profile | When | Model (Ollama tag) | Quantization | Download | Context | Memory in use (measured) |
| --- | --- | --- | --- | --- | --- | --- |
| `coder` **(default)** | 15–23 GB RAM | MiMo V2.6 Distill Qwen 9B (`mimo-v2.6:9b`) | Q4_K_M | 6.55 GB (5.63 GB weights + 0.92 GB vision projector) | 32,768 | 7.4 GB |
| `coder-64k` | 24 GB+ RAM | same weights | Q4_K_M | same file, no extra download | 65,536 | 8.9 GB |
| `light` (fallback) | under 15 GB RAM, or `--profile light` | Bonsai 2 9B (`bonsai-2:9b`) | ternary (Q2_0) | 3.18 GB | 32,768 | 3.7 GB |

- Installed disk use: model as above; Ollama about 2.5 GB on Linux (includes GPU
  libraries); OpenCode about 255 MB.
- Licenses: MiMo V2.6 is **MIT**, Bonsai 2 is **Apache 2.0**. Both allow commercial and
  freelance use. The license text ships with each model (`ollama show mimo-v2.6:9b --license`).
- The `lca-*` names are Ollama aliases created from `models/*.Modelfile`. They share the
  downloaded weights and only fix the context window.
- Thinking mode is turned off (`reasoning_effort: none`), which is several times faster
  on a laptop for the same answers on this kind of task.

### Why this model

Chosen by actually running the candidates with tool calls on a 16 GB, 4-core, CPU-only
test machine (December 2026). A chat answer alone was not accepted as proof:

| Candidate | License | Result |
| --- | --- | --- |
| `mimo-v2.6:9b` | MIT | **Picked.** Correct first move: ran `go test ./stats/` and read the test file in parallel. Read prompts at ~45 tokens/s. |
| `ornith-1.5:9b` | MIT | Valid tool call but a poor first step (searched the whole filesystem for `go.mod`). |
| `bonsai-2:9b` | Apache 2.0 | Correct tool call, half the memory, but read prompts 4x slower on x86 (~12 tokens/s). Kept as the light fallback. |
| `rnj-1:8b` | Apache 2.0 | Crashed on load in Ollama 0.40.19; also limited to a 32k context. |

Larger tool-capable models (Qwen 3.8 27B, 17.7 GB; Qwen 3.6 35B, 22.6 GB; 26–40B
mixture-of-experts coders, 18–25 GB) do not fit next to an IDE and a build on 16 GB.

### Your machines (estimates, not measured)

- **16 GB mini PC:** `coder` profile. Speed depends heavily on the CPU and whether it
  has a supported GPU. Expect speeds at or above the test machine's below if it has
  8+ modern cores; an integrated GPU usually does not help.
- **Apple Silicon MacBook Pro:** runs on the GPU through Metal, typically several to
  10x+ faster than the CPU-only numbers below. With 24 GB+ unified memory setup picks
  `coder-64k`. With 36 GB+ you could try a larger model such as `qwen3.8:27b`
  (17.7 GB download) by editing a Modelfile; this repo does not test that.

## Measured on the test machine

All numbers below are from the test machine used to build this repo: **4-core Intel Xeon
@ 2.3 GHz, 15 GB RAM, no GPU, Linux** (a cloud VM, roughly a low-end mini PC). The
acceptance test ran with **all outbound traffic blocked** (Linux network namespace,
localhost only).

| Measurement | Result |
| --- | --- |
| Memory used by the model, `coder` profile (32k context) | 7.4 GB (`ollama ps`); peak process RSS 7.67 GB |
| Memory used by the model, `coder-64k` | 8.9 GB |
| Prompt reading speed | 44–47 tokens/s |
| Answer writing speed | ~3.4 tokens/s |
| First step of a session (reads ~8,000 tokens of instructions + tool definitions) | ~3 minutes |
| "Why is this test failing?" (ran `go test`, read 2 files, explained) | 417 s, correct root cause and fix |
| "Apply the fix" in Edit mode (edit + rerun tests) | 324 s, one-line diff, tests pass |
| "What edge case did we miss?" (same session) | correct answer: empty slice |

Acceptance-test diff produced by the assistant:

```diff
 func Average(values []int) float64 {
-	return float64(Sum(values) / len(values))
+	return float64(Sum(values)) / float64(len(values))
 }
```

and `go test ./...` afterwards: `ok  example.com/go-average/stats`.

**Known weaknesses seen in testing** (small local model):

- It sometimes runs extra exploratory commands (`ls`, `git status`) before the test.
- It can misread its own evidence: on the follow-up it said the empty case "panics",
  but after the fix it returns NaN; its own test output showed no panic. Check claims
  against the output it quotes.
- When an action is refused it may retry the same action several times.

## Offline and privacy

| What | How it is switched off |
| --- | --- |
| Cloud models in OpenCode | `policies`: every provider denied except `ollama` (no cloud fallback) |
| Hosted "free" OpenCode models | `OPENCODE_DISABLE_FREE_MODELS=1` + the policy above |
| Model catalog download | `OPENCODE_DISABLE_MODELS_FETCH=1` |
| Update checks | `OPENCODE_DISABLE_AUTOUPDATE=1`, `"update": "disable"` |
| Web search / web fetch | `"websearch": false`, `webfetch`/`websearch` permissions denied |
| Code-mode JavaScript (has `fetch`) | `execute` permission denied |
| Session sharing | `"share": "disabled"` |
| Language-server downloads | `OPENCODE_DISABLE_LSP_DOWNLOAD=true` |
| Ollama cloud models / web search | `disable_ollama_cloud: true` in `~/.ollama/server.json`, and `OLLAMA_NO_CLOUD=1` when `lca` starts Ollama |
| Network exposure | Ollama listens on `127.0.0.1:11434` only (`lca doctor` checks) |

OpenCode is run with `--standalone`, so these settings apply to a private server for
your terminal and nothing keeps running in the background after you quit.

Telemetry: OpenCode sends logs and traces only if you set `OTEL_EXPORTER_OTLP_ENDPOINT`.
Ollama says it does not see prompts or data when run locally. The **Ollama desktop apps
on macOS and Windows check for updates** when online; that is harmless offline. To stop
it, quit the app and let `lca` start `ollama serve` itself, or install the CLI only
(Homebrew on macOS).

## Offline builds

The model runs offline, but your build tool may want to download dependencies the first
time. Cache them while online, per project:

```bash
scripts/cache-deps.sh ~/code/my-service          # Windows: scripts\cache-deps.ps1 C:\code\my-service
scripts/cache-deps.sh --check ~/code/my-service  # verify an offline build works
```

| Tool | What the script does | Offline command the assistant runs |
| --- | --- | --- |
| Go | `go mod download`, then builds and runs tests once | `go test ./...` (checked with `GOPROXY=off`) |
| Maven / Spring Boot | `dependency:go-offline`, **then a real `mvn test`** | `mvn -o test` or `./mvnw -o test` |
| Gradle | runs `test` once (downloads the Gradle distribution too) | `./gradlew --offline test` |

Maven's `dependency:go-offline` on its own is **not enough**: it misses plugins resolved
only while tests run (Surefire's JUnit provider). Verified on the Java example: after
`go-offline` alone, `mvn -o test` failed with *"surefire-junit-platform ... has not been
downloaded from it before"*; after one online `mvn test`, it worked offline.

If a dependency is still missing offline, the build fails with an error like the one
above, and the assistant is instructed to say that the cause is a missing cached
dependency (not your code) and what to run once you are online.

## Acceptance test

Copies a tiny project with a deliberate bug (`Average` uses integer division) into a temp
folder, then in one fresh session: asks "Why is this test failing?", applies the fix after
you approve, shows the diff and the real test output, and asks "What edge case did we miss?".

```bash
scripts/acceptance-test.sh            # Go example; disconnect Wi-Fi first
scripts/acceptance-test.sh --java     # Java/Maven example (cache deps first)
scripts/acceptance-test.sh --offline  # Linux: blocks all outbound traffic, keeps localhost
```

Windows: `scripts\acceptance-test.ps1 [-Java]`. The script asks before applying the fix.
(In the interactive `lca`, OpenCode asks for each edit itself.)

## Uninstall, and keeping your settings

Setup records what it actually installed in `.lca/installed.env`, so uninstalling removes
exactly that and leaves anything you had before alone.

```bash
scripts/uninstall.sh            # remove lca, PATH entry, model aliases; keep tools and model
scripts/uninstall.sh --purge    # remove everything setup added, leaving no trace
```

Windows: `scripts\uninstall.ps1` and `scripts\uninstall.ps1 -Purge`.

`--purge` first saves your settings to **`~/lca-settings.json`** (about 13 KB: profile,
model, OpenCode config, mode prompts, Modelfiles; no model weights, sessions or
credentials). It then removes:

| Change setup made | Purge does |
| --- | --- |
| `lca` on PATH (symlink `~/.local/bin/lca`, marked block in `~/.zshrc`/`~/.bashrc`; Windows user PATH entry) | removes them |
| `lca-*` model aliases; model weights setup downloaded | deletes them (models you already had are kept) |
| `~/.ollama/server.json` (`disable_ollama_cloud`) | restores your original, or deletes it if setup created it |
| Ollama, Node.js, OpenCode, if setup installed them | uninstalls them (Homebrew, Ollama's documented Linux steps, winget, npm) |
| OpenCode data folders (sessions, cache), if they did not exist before setup | deletes them |
| this repository folder | deletes it |

Add `--no-save` to skip the settings file, `--yes` to skip the confirmation.

Save settings at any time, and restore them:

```bash
scripts/settings.sh export                       # writes ~/lca-settings.json
scripts/setup.sh --restore ~/lca-settings.json   # reinstall with the same profile and config
```

Windows: `scripts\settings.ps1 export` and `scripts\setup.ps1 -Restore ~\lca-settings.json`.

Your global OpenCode config (`~/.config/opencode`) is never touched. `lca` passes this
repo's `config/opencode.jsonc` through `OPENCODE_CONFIG`, so plain `opencode` keeps
working as before. Project `AGENTS.md` files are still honoured.

## Repository layout

```text
bin/lca, bin/lca.ps1, bin/lca.cmd   everyday offline launcher
config/opencode.jsonc               OpenCode config: local provider only, modes, permissions
config/prompts/{explain,edit}.md    how each mode works and answers
models/*.Modelfile                  context-window aliases for the Ollama models
scripts/setup.{sh,ps1}              one-time online setup
scripts/cache-deps.{sh,ps1}         cache Go/Maven/Gradle dependencies for offline builds
scripts/doctor.{sh,ps1}             offline readiness check (lca doctor)
scripts/acceptance-test.{sh,ps1}    end-to-end test
scripts/uninstall.{sh,ps1}          undo setup (--purge removes everything)
scripts/settings.{sh,ps1}           save/restore settings (~/lca-settings.json)
examples/go-average, java-average   tiny projects with a deliberate bug
```

## Troubleshooting

- **"model ... is not installed"**: rerun setup while online.
- **It is slow**: on CPU-only machines the first step of each session reads about 8,000
  tokens of instructions and tool definitions (about 3 minutes on the 4-core test
  machine). Later steps reuse that work. Close other heavy apps, or use `lca --light`.
- **It asks permission for a command**: expected for commands not on the allow-list in
  `config/opencode.jsonc`. Approve once, or add a rule there.
- **Answers look wrong**: a 9B model is far below cloud models on hard, multi-file
  problems. Point it at specific files ("read OrderService.java and its test") and keep
  requests small.
- **npm permissions error on Linux**: configure a user-level npm prefix
  (`npm config set prefix ~/.local`) and rerun setup.
