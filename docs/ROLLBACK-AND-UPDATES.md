# Rolling Back Claude Code (and Keeping It Rolled Back)

A new Claude Code release broke something you depend on. This guide gets you back to a version that worked, keeps it there, and tells you when it's safe to move forward again.

It covers the five things that trip people up:

1. [The CLI app is not the AI model](#1-the-cli-app-is-not-the-ai-model)
2. [Finding a good version by date](#2-finding-a-good-version-by-date)
3. [Using `!` to run the rollback yourself](#3-using--to-run-the-rollback-yourself)
4. [Why `stable` won't save you if you're already on a bad build](#4-why-stable-wont-save-you-if-youre-already-on-a-bad-build)
5. [The VS Code extension trap](#5-the-vs-code-extension-trap)

Then a [quick FAQ](#faq) at the end.

---

## 1. The CLI app is not the AI model

When you roll back `@anthropic-ai/claude-code`, you're downgrading the **terminal program on your computer**: the interface, the tools it gives Claude, how it handles permissions, hooks, the status line, and so on.

You are **not** downgrading the model. Opus 5.5, Sonnet 5.5, Haiku 5.5, and the rest live on Anthropic's servers. An older CLI still talks to the same current models.

So:

- If the problem is **how the app behaves** (a broken command, a hook that stopped firing, a UI bug, a new permission prompt loop), a rollback can fix it.
- If the problem is **how the model answers**, a rollback won't change much. Switch models any time with `/model` inside Claude Code, and use the session hygiene tools in this repo.

Check what you're running now:

```bash
claude --version
```

---

## 2. Finding a good version by date

Don't guess version numbers. Ask npm when each one was published, then pick the last release from before your problems started:

```bash
npm view @anthropic-ai/claude-code time --json
```

You'll get a list of `"version": "date"` pairs. Find the last version published before the day things went wrong.

Two more useful lookups:

```bash
# Every published version, oldest to newest
npm view @anthropic-ai/claude-code versions --json

# Which version each release channel currently points to
npm view @anthropic-ai/claude-code dist-tags
```

Tip: going back two or three days before the bad release is usually enough. You don't need to go back a month.

---

## 3. Using `!` to run the rollback yourself

If you ask Claude to roll itself back, it may refuse, ask for extra permission, or get blocked. Claude Code protects its own install and its own `~/.claude/settings.json` from being changed by the AI, which is a good thing.

The workaround: type `!` at the start of your message inside Claude Code. Anything after `!` runs as a shell command **as you**, not as Claude.

```text
! npm i -g @anthropic-ai/claude-code@<version>
```

Replace `<version>` with the number you picked in step 2. Then fully quit Claude Code and start it again so the old version loads. Confirm with:

```text
! claude --version
```

If you installed Claude Code with the native installer instead of npm, run `claude install --help` to see how to install a specific version for your setup.

---

## 4. Why `stable` won't save you if you're already on a bad build

Setting this in `~/.claude/settings.json`:

```json
{
  "autoUpdatesChannel": "stable"
}
```

tells Claude Code to only take releases that have been out for a while instead of every new one. That's the right long-term setting.

But it **does not downgrade you**. If you're already on a newer build from the `latest` channel, `stable` simply holds you where you are until `stable` catches up to (and passes) your version. You keep the bug the whole time.

The fix is three steps:

**Step 1. Roll back by hand** (section 3 above).

**Step 2. Lock updates** so nothing reinstalls the bad version overnight. Add this to `~/.claude/settings.json` (or run `./install.sh` / `.\install.ps1` and choose **locked**):

```json
{
  "env": {
    "DISABLE_AUTOUPDATER": "1",
    "DISABLE_UPDATES": "1"
  }
}
```

`DISABLE_AUTOUPDATER` is the documented switch that stops Claude Code from updating itself. `DISABLE_UPDATES` is included as a second belt; if your version doesn't recognize it, it's simply ignored.

**Step 3. Remove the lock in 7 to 10 days.** By then a fixed release has usually reached `stable`. Run the installer again and choose **stable**: it sets the stable channel and removes both lock keys for you. Or delete the two `DISABLE_` lines by hand.

Put a reminder on your calendar. A forgotten lock means you silently miss every fix and security update after it.

Not sure the newer version is actually better for how you work? Run `/stable-status` (see the [README](../README.md#deciding-when-to-move-off-a-locked-version-stable-status)). It checks the release notes and public bug reports against what you like about your current version and tells you to stay put or move.

---

## 5. The VS Code extension trap

The Claude Code extension for VS Code can update itself and bring a newer Claude Code along with it, quietly undoing your rollback.

Turn that off:

1. Open VS Code.
2. Click the **Extensions** icon in the left sidebar (or press `Ctrl+Shift+X`, `Cmd+Shift+X` on Mac).
3. Find **Claude Code** in your installed extensions.
4. Click the **gear icon** next to it.
5. Uncheck **Auto Update**.

While you're in that gear menu, **Install Specific Version...** lets you pick an older extension build if the extension itself is the problem.

Turn Auto Update back on when you remove your CLI lock in step 3 above.

---

## FAQ

**I rolled back but `claude --version` still shows the new one.**
Fully quit every Claude Code window and terminal, then open a new one. If it still shows the new version, you may have two installs (one from npm, one from the native installer). Run `which claude` (macOS/Linux) or `where claude` (Windows) to see which one runs first.

**Will rolling back lose my settings, history, or memory files?**
No. Those live in `~/.claude/` and your project folders. Reinstalling the CLI doesn't touch them.

**Will I lose access to the newest models?**
No. Models are served from Anthropic's side. Use `/model` to pick one. A very old CLI might not list a model that came out after it, which is one more reason not to roll back further than you need.

**How do I undo what the installer changed?**
The installer saved your original file as `~/.claude/settings.json.bak`. Copy it back:

```bash
cp ~/.claude/settings.json.bak ~/.claude/settings.json
```

```powershell
Copy-Item "$env:USERPROFILE\.claude\settings.json.bak" "$env:USERPROFILE\.claude\settings.json" -Force
```

**`stable` or locked: which should I leave on day to day?**
`stable`. Locked is a short-term tool for the week after a rollback.
