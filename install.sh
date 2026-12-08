#!/usr/bin/env bash
# =============================================================================
# install.sh  (claude-hygiene)
#
# Safe, interactive installer for macOS, Linux, and Git Bash on Windows.
#   1. Backs up ~/.claude/settings.json to ~/.claude/settings.json.bak
#   2. Installs the context monitor to ~/.claude/scripts/context-monitor.sh
#   3. Merges your choice of "stable" or "locked" update mode into
#      settings.json without touching any of your other settings
#   4. Optionally wires the context monitor in as your status line
#   5. Prints the manual steps for Claude Desktop / Web / Cowork
#
# Usage:
#   ./install.sh                         interactive
#   ./install.sh --mode stable --statusline yes   no prompts
#   ./install.sh --mode locked --statusline no    no prompts
#
# Respects CLAUDE_CONFIG_DIR if you keep Claude Code config somewhere else.
# Needs jq or python3 for the JSON merge. Nothing is written until the merge
# succeeds, and your original file is always backed up first.
# =============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
SETTINGS="$CLAUDE_DIR/settings.json"
SCRIPTS_DIR="$CLAUDE_DIR/scripts"
MONITOR_SRC="$REPO_DIR/scripts/context-monitor.sh"
MONITOR_DST="$SCRIPTS_DIR/context-monitor.sh"

MODE=""
STATUSLINE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="${2:-}"; shift 2 ;;
    --statusline) STATUSLINE="${2:-}"; shift 2 ;;
    -h|--help)
      sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "Unknown option: $1 (try --help)"; exit 1 ;;
  esac
done

bold() { printf '\033[1m%s\033[0m\n' "$1"; }
ok()   { printf '  \033[32m[ok]\033[0m %s\n' "$1"; }
warn() { printf '  \033[33m[!]\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m[x]\033[0m %s\n' "$1"; exit 1; }

have() { command -v "$1" >/dev/null 2>&1; }

# Pick a JSON tool. Windows ships a fake python3 that opens the Store, so make
# sure the one we find actually runs.
PY=""
for candidate in python3 python; do
  if have "$candidate" && "$candidate" -c 'import json' >/dev/null 2>&1; then
    PY="$candidate"; break
  fi
done
if have jq; then
  JSON_TOOL="jq"
elif [ -n "$PY" ]; then
  JSON_TOOL="python"
else
  fail "Need jq or python3 to edit settings.json safely. Install one and re-run (macOS: brew install jq, Ubuntu: sudo apt install jq)."
fi

echo
bold "claude-hygiene installer"
echo "  Claude Code config folder: $CLAUDE_DIR"
echo

# --- 1. Backup -------------------------------------------------------------
mkdir -p "$CLAUDE_DIR" "$SCRIPTS_DIR"

if [ -f "$SETTINGS" ]; then
  if [ -f "$SETTINGS.bak" ]; then
    OLD_BAK="$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
    mv "$SETTINGS.bak" "$OLD_BAK"
    ok "Kept your previous backup as $(basename "$OLD_BAK")"
  fi
  cp "$SETTINGS" "$SETTINGS.bak"
  ok "Backed up settings.json to settings.json.bak"
else
  echo '{}' > "$SETTINGS"
  ok "No settings.json yet, created an empty one"
fi

# Validate the existing file before we touch it.
if [ "$JSON_TOOL" = "jq" ]; then
  jq empty "$SETTINGS" 2>/dev/null || fail "settings.json is not valid JSON. Fix it (or restore settings.json.bak) and re-run. Nothing was changed."
else
  "$PY" -c 'import json,sys; json.load(open(sys.argv[1], encoding="utf-8-sig"))' "$SETTINGS" 2>/dev/null \
    || fail "settings.json is not valid JSON. Fix it (or restore settings.json.bak) and re-run. Nothing was changed."
fi

# --- 2. Install the monitor --------------------------------------------------
cp "$MONITOR_SRC" "$MONITOR_DST"
chmod +x "$MONITOR_DST"
ok "Installed context monitor to $MONITOR_DST"

# --- 3. Choose update mode ---------------------------------------------------
if [ -z "$MODE" ]; then
  echo
  bold "How should Claude Code handle updates?"
  echo "  1) stable  Only take updates that have been out about a week. Good default."
  echo "             (Also removes a previous lock, if you set one.)"
  echo "  2) locked  Freeze your current version. Use this right after rolling back"
  echo "             a bad release. Remember to switch back to stable in 7 to 10 days."
  echo "  3) skip    Leave update settings alone."
  printf "  Choose 1, 2, or 3 [1]: "
  read -r choice || choice=""
  case "${choice:-1}" in
    1|stable) MODE="stable" ;;
    2|locked) MODE="locked" ;;
    *) MODE="skip" ;;
  esac
fi

case "$MODE" in
  stable|locked|skip) ;;
  *) fail "--mode must be stable, locked, or skip" ;;
esac

# --- 4. Status line ----------------------------------------------------------
if [ -z "$STATUSLINE" ]; then
  echo
  printf "  Show the live context meter as your Claude Code status line? [Y/n]: "
  read -r sl || sl=""
  case "${sl:-y}" in
    [Nn]*) STATUSLINE="no" ;;
    *) STATUSLINE="yes" ;;
  esac
fi

STATUS_CMD="$MONITOR_DST"
# Use ~ in the saved path when it lives under HOME, so it reads cleanly.
case "$MONITOR_DST" in
  "$HOME"/*) STATUS_CMD="~${MONITOR_DST#"$HOME"}" ;;
esac

# --- 5. Merge ----------------------------------------------------------------
TMP="$(mktemp "${TMPDIR:-/tmp}/claude-settings.XXXXXX")"
trap 'rm -f "$TMP"' EXIT

if [ "$JSON_TOOL" = "jq" ]; then
  jq --arg mode "$MODE" --arg sl "$STATUSLINE" --arg cmd "$STATUS_CMD" '
    (if $mode == "stable" then
        .autoUpdatesChannel = "stable"
        | if (.env | type) == "object" then .env |= del(.DISABLE_AUTOUPDATER, .DISABLE_UPDATES) else . end
        | if .env == {} then del(.env) else . end
     elif $mode == "locked" then
        .env = ((.env // {}) + {"DISABLE_AUTOUPDATER": "1", "DISABLE_UPDATES": "1"})
     else . end)
    | (if $sl == "yes" then .statusLine = {"type": "command", "command": $cmd, "padding": 0} else . end)
  ' "$SETTINGS" > "$TMP"
else
  "$PY" - "$SETTINGS" "$TMP" "$MODE" "$STATUSLINE" "$STATUS_CMD" <<'PYEOF'
import json, sys
src, dst, mode, sl, cmd = sys.argv[1:6]
with open(src, encoding="utf-8-sig") as fh:
    data = json.load(fh)
if mode == "stable":
    data["autoUpdatesChannel"] = "stable"
    env = data.get("env")
    if isinstance(env, dict):
        env.pop("DISABLE_AUTOUPDATER", None)
        env.pop("DISABLE_UPDATES", None)
        if not env:
            data.pop("env")
elif mode == "locked":
    env = data.get("env") if isinstance(data.get("env"), dict) else {}
    env["DISABLE_AUTOUPDATER"] = "1"
    env["DISABLE_UPDATES"] = "1"
    data["env"] = env
if sl == "yes":
    data["statusLine"] = {"type": "command", "command": cmd, "padding": 0}
with open(dst, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(data, fh, indent=2, ensure_ascii=False)
    fh.write("\n")
PYEOF
fi

cat "$TMP" > "$SETTINGS"

case "$MODE" in
  stable) ok "Update channel set to stable (lock removed if there was one)" ;;
  locked) ok "Updates locked at your current version" ;;
  skip)   ok "Update settings left alone" ;;
esac
if [ "$STATUSLINE" = "yes" ]; then
  ok "Status line now runs the context monitor"
fi

# --- 6. Next steps -----------------------------------------------------------
echo
bold "Done. Next steps:"
cat <<EOF

  1. Restart Claude Code so it picks up the new settings.

  2. Claude Desktop / claude.ai / Cowork (these can't be scripted):
     - Open Settings > Profile, find the personal preferences box, and paste
       the prompt from:  app-and-cowork/profile-preferences.md
     - In each Project, open Project Instructions and paste the prompt from:
       app-and-cowork/project-instructions.md

  3. VS Code users: open the Extensions panel, find the Claude Code extension,
     click its gear icon, and uncheck "Auto Update". Otherwise VS Code can
     reinstall a newer version over your rollback.

  4. Session going sideways? Use the recovery prompts in prompts/ (Step 1 in
     the old chat, Step 2 in a fresh one).

  Rolling back a bad release: docs/ROLLBACK-AND-UPDATES.md
  Undo everything: cp "$SETTINGS.bak" "$SETTINGS"

EOF
