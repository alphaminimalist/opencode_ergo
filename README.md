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

## How it works

Setup runs once while you are online. After that everything stays on your computer:
`lca` starts a local model server (Ollama) and the agent (OpenCode), and the agent works
on your project files through a small set of tools. Nothing it uses can reach the internet.

```mermaid
flowchart TB
    setup["<b>Once, while online</b><br/>scripts/setup.sh<br/>(Windows: setup.ps1)<br/>installs Ollama and OpenCode,<br/>downloads one model"]

    subgraph pc["Your computer: every day, offline"]
        you(["You, in any project folder"]) -->|"lca"| launcher["bin/lca launcher"]
        launcher -->|"starts if needed"| ollama["Ollama<br/>127.0.0.1:11434 only"]
        launcher -->|"--standalone + this repo's config"| oc["OpenCode 2.4.4<br/>Explain / Edit modes"]
        oc <-->|"local provider"| ollama
        ollama --- model[("lca-coder<br/>MiMo V2.6 9B Q4_K_M<br/>text-only, 32k context")]
        oc -->|"read, glob, grep"| proj[("Your project files")]
        oc -->|"edit: Edit mode only,<br/>after you approve"| proj
        oc -->|"shell, checked by<br/>permission rules"| build["go / mvn / gradle test<br/>git status / diff / log"]
        build --> proj
    end

    setup -.-> pc

    net(("Internet")):::blocked
    oc -.-x|"cloud models, web search,<br/>web fetch, sharing,<br/>update checks: all off"| net
    build -.-x|"git push: always blocked<br/>curl, git pull: ask first"| net

    classDef blocked fill:#fde8e8,stroke:#c0392b,color:#7b241c
```

Each question runs as a loop. The model asks for a tool, the permission rules decide
whether it runs, the real output goes back to the model, and it repeats until the model
answers (at most 20 steps):

```mermaid
flowchart TD
    q(["You ask a question"]) --> mode{"Which mode?"}
    mode -->|"Explain (default)"| ro["Tools offered: read, glob,<br/>grep, shell. No editing."]
    mode -->|"Edit (press Tab)"| rw["Same tools, plus<br/>edit and write"]
    ro --> send
    rw --> send
    send["OpenCode sends the instructions,<br/>tools and conversation so far<br/>to the local model"] --> reply{"The model replies with"}
    reply -->|"an answer"| done(["Short answer first,<br/>then the evidence (file, line,<br/>real output), then the fix"])
    reply -->|"a tool call"| rules{"Permission rules<br/>(last match wins)"}
    rules -->|"allow"| run["Runs on your machine:<br/>tests, file reads, git status / diff / log"]
    rules -->|"ask"| you{"You approve?"}
    rules -->|"deny"| no["Refused: git push,<br/>web access, editing in Explain mode"]
    you -->|"yes"| run
    you -->|"no"| no
    run --> back["The real output goes back to the model"]
    no --> back
    back --> steps{"20 steps used<br/>for this question?"}
    steps -->|"no"| send
    steps -->|"yes"| done
    done --> follow(["Ask a follow-up:<br/>same session, same memory"])
    follow --> mode

    ask_note["<b>Asks first:</b><br/>any other command,<br/>writing a file (> or tee),<br/>$(...), deletes, curl,<br/>every edit in Edit mode"]
    ask_note -.- you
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
`grep`, `git status/diff/log/show`, ...) run without asking, including with `2>&1` or
`2>/dev/null`. Any other shell command asks first, and so does anything that could
write a file or run something else: `>` or `tee`, `$(...)`, `go test -exec`,
`git diff --output`. (A `>` inside a quoted search pattern, as in `grep "<version>"`,
also asks: the rules cannot tell it from a redirect.) `git push` is always blocked.
Each question is limited to 20 tool steps, so a confused model cannot loop forever. Answers lead with a short answer, then evidence
(file, line, real output), then the fix. Ask "go deeper" for more.

Other commands:

```bash
lca --light          # use the lighter fallback model for this session (install it once
                     #   while online: scripts/setup.sh --with-light, Windows -WithLight)
lca run "question"   # one question, no full-screen interface (for scripts)
lca doctor           # check everything needed offline is in place
lca doctor ~/code/x  # ... and that project's build dependencies are cached
```

## Model choice

Setup reserves **8 GB** for the OS, your editor or IDE, and a Java or Go build, and picks
the strongest model that fits the rest:

| Profile | When | Model (Ollama tag) | Quantization | Download | Context | Memory in use (measured) |
| --- | --- | --- | --- | --- | --- | --- |
| `coder` **(default)** | 15–23 GB RAM | MiMo V2.6 Distill Qwen 9B (`mimo-v2.6:9b`) | Q4_K_M | 6.55 GB (5.63 GB weights + 0.92 GB image encoder) | 32,768 | 6.6 GB |
| `coder-64k` | 24 GB+ RAM | same weights | Q4_K_M | same file, no extra download | 65,536 | 7.6 GB |
| `light` (fallback) | under 15 GB RAM, or `--profile light` | Bonsai 2 9B (`bonsai-2:9b`) | ternary (Q2_0) | 3.18 GB (incl. 0.62 GB image encoder) | 32,768 | 3.7 GB |

- Installed disk use: model as above; Ollama about 2.5 GB on Linux (includes GPU
  libraries); OpenCode about 255 MB.
- Licenses: MiMo V2.6 is **MIT**, Bonsai 2 is **Apache 2.0**. Both allow commercial and
  freelance use. The license text ships with each model (`ollama show mimo-v2.6:9b --license`).
- The `lca-*` names are Ollama aliases. They share the downloaded weights (no extra
  disk), fix the context window from `models/*.Modelfile`, and **leave out the image
  encoder** both models ship with, which a coding assistant never uses. Measured process
  memory with and without it: `coder` 7.44 → 6.56 GB, `coder-64k` 8.48 → 7.56 GB,
  `light` 4.32 → 3.73 GB. If that step fails on your machine, setup falls back to the
  plain alias and says so.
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
| Memory used by the model, `coder` profile (32k context) | 6.56 GB process RSS (7.44 GB before the image encoder was left out) |
| Memory used by the model, `coder-64k` | 7.56 GB (was 8.48 GB) |
| Memory used by the model, `light` | 3.73 GB (was 4.32 GB) |
| Prompt reading speed | 44–47 tokens/s |
| Answer writing speed | ~3.4 tokens/s |
| First step of a session | ~60 s now (fixed prompt ~1,800 tokens); was ~3 minutes (~5,300 tokens) |
| **Java/Maven** "Why is this test failing?" (ran `mvn test`, read test + code, explained) | **314 s**, correct root cause (integer division) and fix |
| **Java/Maven** "Apply the fix" in Edit mode (edit + rerun `mvn test`) | **244 s**, one-line diff, `BUILD SUCCESS`, confirmed by the script's own test run |
| **Java/Maven** "What edge case did we miss?" (same session, Explain mode) | 937 s; right edge case (empty list) but it said the result is `0.0` (it is `NaN`), and it spent most of the time trying to edit, which Explain mode refused |
| Go "Why is this test failing?" (earlier version of this repo, larger prompt) | 417 s, correct root cause and fix |
| Go "Apply the fix" (earlier version) | 324 s, one-line diff, tests pass |
| Go "What edge case did we miss?" (same session) | correct answer: empty slice |

Acceptance-test diffs produced by the assistant (Java, then Go):

```diff
     public static double average(List<Integer> values) {
-        return sum(values) / values.size();
+        return sum(values) / (double) values.size();
     }
```

```diff
 func Average(values []int) float64 {
-	return float64(Sum(values) / len(values))
+	return float64(Sum(values)) / float64(len(values))
 }
```

and `go test ./...` afterwards: `ok  example.com/go-average/stats`.

**Known weaknesses seen in testing** (small local model):

- It sometimes runs extra exploratory commands (`ls`, `git status`) before the test.
- It can misread its own evidence: on the follow-ups it said the empty case "panics"
  (Go) or "returns 0.0" (Java); after the fix both return NaN. Check claims against the
  output it quotes.
- When an action is refused it retries, even though the prompts tell it not to. In the
  Java run's follow-up (Explain mode) it tried to apply a further change with the edit
  tool and then with `cat > Stats.java <<EOF`; every attempt was refused and no file
  changed. The 20-step limit caps how long this can go on.
- OpenCode's read tool ends every partial read with "Output truncated. Continue reading
  with offset: N". In one Java run the model took that literally and re-read lines
  19-21 one at a time until the step limit, never applying the fix (11 minutes wasted).
  The prompts now tell it to read whole files and that the notice is not an error; the
  rerun read each file once and passed.

### Not yet verified

- **Windows:** the PowerShell scripts (`setup.ps1`, `lca.ps1`, `doctor.ps1`,
  `uninstall.ps1`, `settings.ps1`, `acceptance-test.ps1`) have never been run. Run
  `setup.ps1 -Check`, then setup, then `python tests\run_tests.py`, and report anything odd.
- **macOS:** the shell scripts are written for it and the Linux runs share the same code,
  but nothing has been run on a Mac. Speed figures for Apple Silicon above are estimates.
- **Text-only alias on Windows:** built from the file path `ollama show --modelfile`
  prints. If it fails, setup falls back to the standard alias (0.6–0.9 GB more memory).

## Offline and privacy

| What | How it is switched off |
| --- | --- |
| Cloud models in OpenCode | `policies`: every provider denied except `local`, a fixed provider pointing at `http://127.0.0.1:11434/v1` (no cloud fallback) |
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

## Fast tests (no model needed)

```bash
tests/run-tests.sh
```

Runs the real `lca` and OpenCode against `tests/mock_ollama.py`, a scripted stand-in for
the model, in about a minute. On Linux it runs with networking switched off. It checks
what OpenCode actually does, not what the config says: a new session answers at once,
follow-ups continue the session, test and read commands run (also with `2>&1`), writes
through `>` or `tee`, hidden commands in `$(...)`, deletes and `curl` need approval,
`git push` is refused even with `--auto`, Explain mode cannot edit, Edit mode edits only when approved, each question makes one model call
(no extra title call), and the request sent to the model stays small (tools and size).
Quit Ollama first (macOS: menu bar icon > Quit); the stand-in uses its port. Windows:
`python tests\run_tests.py`.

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
tests/run-tests.sh, run_tests.py    fast checks of permissions and sessions (no model)
tests/mock_ollama.py                scripted stand-in for Ollama used by those checks
```

## Troubleshooting

- **"model ... is not installed"**: rerun setup while online.
- **It is slow**: on CPU-only machines reading the prompt dominates. Each step sends the
  instructions, tool definitions and conversation so far; the fixed part is kept small: about 1,800 tokens in
  Explain mode and 2,400 in Edit mode (it was about 5,300). When `lca` starts Ollama it
  keeps the model loaded for 30 minutes after the last question, so pauses do not cost a
  reload (`ollama stop lca-coder` frees the memory at once; if the Ollama app was already
  running, its own setting, 5 minutes by default, applies). Close other heavy apps, or
  use `lca --light`.
- **"No model is available for session"** (older versions of this repo): fixed. OpenCode's
  built-in Ollama provider listed models only after asking Ollama in the background, so
  the first question could arrive before the list. The config now names the models up
  front.
- **It asks permission for a command**: expected for commands not on the allow-list in
  `config/opencode.jsonc`. Approve once, or add a rule there.
- **Answers look wrong**: a 9B model is far below cloud models on hard, multi-file
  problems. Point it at specific files ("read OrderService.java and its test") and keep
  requests small.
- **npm permissions error on Linux**: configure a user-level npm prefix
  (`npm config set prefix ~/.local`) and rerun setup.
