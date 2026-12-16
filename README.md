# claude-hygiene

**Stop context rot, apology loops, and surprise CLI regressions in Claude.**

A small toolkit of copy-paste prompts, a live context meter, and safe update settings for Claude Desktop, claude.ai, Cowork, and Claude Code. Install in about two minutes. Undo in one command.

---

## The three problems this fixes

### 1. Context rot ("lost in the middle")
Long sessions get worse, quietly. Research on long-context models (Liu et al., *Lost in the Middle*, 2023) found that models use information at the start and end of a long input far better than information buried in the middle. In a long chat, your original instructions end up in that middle. Claude starts forgetting constraints you set an hour ago, re-solving things you already decided, and drifting off spec.

You don't notice until it's expensive, because nothing tells you the session is past its useful life.

### 2. The apology trap
Claude makes a mistake. You point it out. It says "you're absolutely right, that's on me" and tries again, often making a similar mistake. Every round adds more failure and more apology into the transcript, and the model keeps reading that pattern as context for its next reply. More correcting tends to lock the loop in deeper. The way out is a short, neutral correction or a clean restart.

### 3. Daily CLI regressions
Claude Code updates fast, and auto-update means a release that breaks your workflow can land overnight. Rolling back has real traps: the `stable` channel won't downgrade you, Claude may refuse to change its own install, and the VS Code extension can quietly undo your rollback.

---

## What's in the box

| | **Claude Desktop / claude.ai / Cowork** | **Claude Code CLI** |
|---|---|---|
| **Context rot** | The **40% Proxy Rule** in your profile: Claude warns you after 12 message pairs, ~3,000+ words of pasted material, or a topic switch, since the app shows no token meter | **`context-monitor.sh`** (or `.ps1` on Windows) as a live status line showing real context usage, with a loud warning at 40% |
| **Apology loops** | Profile rule: one neutral sentence on what went wrong, then the fix; recommend a reset after a repeat mistake | Same prompts work here; plus the 2-step recovery prompts to rebuild a clean spec from a broken session |
| **Hallucinated details** | Strict grounding rule: "I do not have that information" instead of guessing | Same, via the recovery prompts and `REVISION_SPEC.md` |
| **Session drift** | Project Instructions: one task per thread, Handoff Summary format for starting fresh | `REVISION_SPEC.md` as the anchor for every fresh session |
| **Bad updates** | Not applicable (the app updates server side) | **`stable` channel** by default, **locked** mode after a rollback, step-by-step rollback guide |
| **"Should I update yet?"** | Not applicable | **`/stable-status`** skill: checks release notes and public bug reports against what you like about your version, then says Stay put, Worth moving, or Move soon |

### Files

```text
claude-hygiene/
├── install.sh                        macOS / Linux / Git Bash installer
├── install.ps1                       Windows PowerShell installer
├── app-and-cowork/
│   ├── profile-preferences.md        Guardrails + 40% rule for your profile
│   └── project-instructions.md       One-task threads + Handoff Summary format
├── prompts/
│   ├── 01-extract-user-specs.md      Run in the broken session
│   └── 02-synthesize-build-spec.md   Run in a fresh session -> REVISION_SPEC.md
├── claude-code-configs/
│   ├── settings-stable.json          Take only well-tested releases
│   └── settings-locked.json          Freeze your version after a rollback
├── claude-code-skills/
│   └── stable-status/                /stable-status: is a newer version worth it?
├── scripts/
│   ├── context-monitor.sh            Live context meter (bash)
│   └── context-monitor.ps1           Live context meter (Windows PowerShell)
└── docs/
    └── ROLLBACK-AND-UPDATES.md       Rollback commands, traps, and FAQ
```

---

## Quickstart

### Claude Code (one command)

**macOS / Linux / Git Bash:**

```bash
git clone https://github.com/humblecoachai/claude-hygiene.git
cd claude-hygiene
chmod +x install.sh
./install.sh
```

**Windows (PowerShell, no Git Bash or WSL needed):**

```powershell
git clone https://github.com/humblecoachai/claude-hygiene.git
cd claude-hygiene
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

If your PowerShell already allows local scripts, plain `.\install.ps1` works too.

The installer:

1. Backs up your `~/.claude/settings.json` to `settings.json.bak` before touching anything.
2. Installs the context monitor to `~/.claude/scripts/`.
3. Asks you to pick **stable** (recommended) or **locked** update mode and merges only those keys into your settings. Everything else you've configured stays.
4. Offers to turn on the live context meter as your status line.

Restart Claude Code and you'll see something like:

```text
🟢 Opus 5.5 | Context 23% (46k/200k)
```

and once you cross 40%:

```text
⚠️ CONTEXT AT 52%: Consider running /compact or starting a fresh session with REVISION_SPEC.md to prevent context rot.
```

No-prompt installs: `./install.sh --mode stable --statusline yes` or `.\install.ps1 -Mode stable -StatusLine yes`.

**Undo:** `cp ~/.claude/settings.json.bak ~/.claude/settings.json`

### Claude Desktop / claude.ai / Cowork (copy and paste)

These apps don't have a settings file, so this part is manual and takes about a minute:

1. **Profile:** Settings > Profile > personal preferences box. Paste the prompt from [`app-and-cowork/profile-preferences.md`](app-and-cowork/profile-preferences.md).
2. **Each Project:** Project Instructions. Paste the prompt from [`app-and-cowork/project-instructions.md`](app-and-cowork/project-instructions.md).

### VS Code users

Open the Extensions panel, find **Claude Code**, click the gear, and uncheck **Auto Update**. Otherwise VS Code can reinstall a newer version over a rollback.

---

## When a session has already gone bad

1. In the broken session, run [**Step 1: Extract Only User Words**](prompts/01-extract-user-specs.md). It pulls out only what *you* said, including every correction, and drops the model's mistakes.
2. Open a fresh session and run [**Step 2: Synthesize Clean Build Spec**](prompts/02-synthesize-build-spec.md) with that output. You get a `REVISION_SPEC.md`.
3. Start every future session on that task by pointing Claude at `REVISION_SPEC.md`.

---

## Rolling back a bad Claude Code release

Short version:

```bash
npm view @anthropic-ai/claude-code time --json     # find a version from before the problem
! npm i -g @anthropic-ai/claude-code@<version>     # run inside Claude Code with the ! prefix
./install.sh --mode locked --statusline no         # freeze it there
```

Then switch back to `stable` in 7 to 10 days. Full walkthrough, the traps, and an FAQ: **[docs/ROLLBACK-AND-UPDATES.md](docs/ROLLBACK-AND-UPDATES.md)**.

---

## Deciding when to move off a locked version: `/stable-status`

Waiting a set number of days tells you a release is old. It doesn't tell you it's better for how you work. `/stable-status` checks the evidence instead:

- **Release notes** for every version between yours and current stable, sorted into changes that could hurt what you like (RISK) and fixes that help it (GAIN). Notes for apps you don't use (IDE extensions, web, Desktop) are dropped.
- **Public bug reports** on the newer version, most agreed-with first, filtered to your keep list and your platform.
- **Security fixes**, the one thing that can justify moving early.
- **Your keep list:** the traits you like about your current version (direct answers, follows your rules, stays on scope, and so on). Edit it in `config.json`.

You get one verdict: **Stay put** (the default), **Worth moving** with the specific gains, or **Move soon** for a security fix that affects you. Ask for the side-by-side test and it runs the same short prompts on both versions with the same model and marks each PASS or FAIL.

It only gives advice. It never installs, unlocks, or changes settings. The script is free (public npm and GitHub data, nothing about you is sent); Claude only reads the filtered report.

**Install** (needs Python 3; the side-by-side test also needs `npx`):

```bash
# macOS / Linux / Git Bash
mkdir -p ~/.claude/skills && cp -r claude-code-skills/stable-status ~/.claude/skills/
```

```powershell
# Windows PowerShell
New-Item -ItemType Directory -Force "$HOME\.claude\skills" | Out-Null
Copy-Item -Recurse claude-code-skills\stable-status "$HOME\.claude\skills\"
```

Open `~/.claude/skills/stable-status/config.json` and set `min_days` (default 7), `locked_since` if you locked updates, and your keep list. Restart Claude Code, then type `/stable-status`.

---

## Context monitor options

Set these as environment variables (in your shell, or in the `env` block of `settings.json`):

| Variable | Default | What it does |
|---|---|---|
| `CLAUDE_CONTEXT_WINDOW` | what Claude Code reports, else `200000` | Window size in tokens. Use `1000000` for 1M-context models. |
| `CLAUDE_CONTEXT_WARN_PCT` | `40` | When the warning kicks in. |

Prefer a nudge after each reply instead of a status line? The script header shows how to wire it as a `Stop` hook with `--hook` (or `-Hook` on Windows). In that mode it stays silent until you pass the threshold.

The bash script needs `jq` or `python3`. The PowerShell script needs nothing extra.

---

## Manual setup (no installer)

Merge the keys from `claude-code-configs/settings-stable.json` **or** `settings-locked.json` into `~/.claude/settings.json` by hand. Merge, don't replace: keep everything already in your file and add the new keys alongside it. JSON doesn't allow comments, so the files contain only the keys.

Then add the status line block from the top of `scripts/context-monitor.sh`.

---

## License

MIT. See [LICENSE](LICENSE).
