---
name: stable-status
description: Use when the user asks whether to move off their current or locked Claude Code version, says "stable status", "/stable-status", "should I update Claude Code", "is the new version safe", "is stable worth it", or "how far behind am I". Gathers free evidence (release dates, release notes, public bug reports) between their version and current stable, weighs it against their keep list, and gives one verdict (Stay put, Worth moving, or Move soon for security) with the evidence and steps. Optional side-by-side behavior test only on request. Advises only; never updates, unlocks, or installs anything.
argument-hint: "[optional: a specific version to check, or 'compare' for the side-by-side test]"
---

# Stable Status

Tells the user whether a newer Claude Code version is worth leaving the one they have. Their current version wins by default; a newer one has to earn the move with evidence. Read-only.

Settings live in `config.json` next to this file: minimum age for a new version, locked version and date, the traits they like about their current version (the keep list), and their setup. If `locked_since` is empty and they say they locked updates, ask for the date once and offer to save it.

## Steps

1. Run the script from this skill's folder: `python3 ~/.claude/skills/stable-status/scripts/stable_status.py` (use `python` on Windows; add `--target X.Y.Z` for a specific version). The report is about 18 KB. Read the Facts, Gates, and section counts first, then the sections you need. The full uncapped list is in the file the last line names.
2. Weigh the evidence with the rules below and reply in the format below.
3. Only if the user asks for the side-by-side test: say in one line that it downloads a temporary copy of the target version through `npx` and uses a little Claude usage, get a yes, then run the same script with `compare` (same `--target` if any). It runs 3 short tests on both versions with the same model in an empty folder and marks each PASS or FAIL.

## How to decide

- **Stay put** (the default) when any of these hold: the target isn't newer; it's under the minimum age with no real security fix; a RISK note changes how Claude behaves around one of their traits; or open bug reports with real agreement (reactions) describe a problem with one of their traits or their platform on that version.
- **Worth moving** only when all of these hold: past the minimum age, GAIN notes fix something they actually use or a trait they care about, no RISK note touches the keep list in a way that matters, and no well-agreed open bug matches their setup. Name the 2 or 3 specific gains.
- **Move soon** only for a real security fix that affects their setup. Read each security note: keyword hits on other products or crash fixes don't count.
- Judge each note yourself; the keyword sort is a rough first pass and mislabels some. Items for the Desktop app, IDE extensions, web, and Remote Control don't apply to a terminal user, except quality complaints, which can hit every surface.
- Many users blaming the model rather than the app means changing versions won't fix or avoid it. Say so in one line when it shows up.
- Never invent a note, bug, or number. If a lookup failed, say what's missing.

## Reply format (plain words, short)

1. **Verdict** in one line: Stay put, Worth moving, or Move soon, and the one main reason.
2. **Where you stand:** their version, how long locked (if known), current stable and its age vs. their minimum.
3. **Evidence:** up to 3 bullets for and 3 against, linking a bug report only when it's the deciding reason.
4. **Next check:** the date the target clears the minimum, when that's the blocker.
5. **Steps,** only when the verdict is Worth moving or Move soon:
   - Install the new version yourself (Claude Code protects its own install from Claude): type `! npm i -g @anthropic-ai/claude-code@<target>` inside Claude Code. Native installer users: `claude install --help` shows how to pick a version.
   - If updates are locked, remove the two `DISABLE_` lines from `~/.claude/settings.json`, or rerun the claude-hygiene installer and pick stable.
   - Fully close Claude Code, open it again, and confirm with `! claude --version`.
   - Ten-minute keep-list check: one normal task, watching the traits on the keep list. Offer the side-by-side test.
   - Way back if anything's off: install the old version the same way, lock updates again, restart.
   - After a move, update `locked_version` and `locked_since` in `config.json` with the user's okay.

## Rules

- Advice only. Never run an install, unlock, update, or settings change; the user runs those with `!`.
