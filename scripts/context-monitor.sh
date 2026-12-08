#!/usr/bin/env bash
# =============================================================================
# context-monitor.sh  (claude-hygiene)
#
# Shows how full your Claude Code context window is, and warns you loudly once
# it crosses 40% so you can /compact or start fresh before context rot sets in.
#
# Works on macOS, Linux, and Git Bash on Windows. Needs jq OR python3 (either
# one is enough; it uses whichever it finds first).
#
# -----------------------------------------------------------------------------
# WIRE IT UP AS A STATUS LINE (recommended, updates live)
# Add this to ~/.claude/settings.json (install.sh can do it for you):
#
#   "statusLine": {
#     "type": "command",
#     "command": "~/.claude/scripts/context-monitor.sh",
#     "padding": 0
#   }
#
# -----------------------------------------------------------------------------
# OR WIRE IT UP AS A STOP HOOK (checks after every Claude reply)
# In hook mode it stays silent under the threshold and only speaks up above it:
#
#   "hooks": {
#     "Stop": [
#       {
#         "hooks": [
#           { "type": "command", "command": "~/.claude/scripts/context-monitor.sh --hook" }
#         ]
#       }
#     ]
#   }
#
# -----------------------------------------------------------------------------
# OPTIONAL SETTINGS (environment variables)
#   CLAUDE_CONTEXT_WINDOW     Window size in tokens. Default: whatever Claude
#                             Code reports, else 200000. Set 1000000 for 1M
#                             context models.
#   CLAUDE_CONTEXT_WARN_PCT   Warning threshold in percent. Default: 40.
#   CONTEXT_MONITOR_PARSER    Force "jq" or "python3". Default: auto-detect.
#
# HOW IT MEASURES
#   1. Uses the context_window numbers Claude Code sends on stdin (newer
#      versions include them).
#   2. If those are missing, reads the last assistant turn's token usage from
#      the session transcript (transcript_path) and divides by the window size.
# =============================================================================

set -u

THRESHOLD="${CLAUDE_CONTEXT_WARN_PCT:-40}"
MODE="statusline"
if [ "${1:-}" = "--hook" ]; then
  MODE="hook"
fi

INPUT="$(cat)"

have() { command -v "$1" >/dev/null 2>&1; }

# Find a working python (Windows ships a fake "python3" that only opens the
# Microsoft Store, so test that it actually runs).
PY=""
for candidate in python3 python; do
  if have "$candidate" && "$candidate" -c 'import json, sys' >/dev/null 2>&1; then
    PY="$candidate"
    break
  fi
done

PARSER="${CONTEXT_MONITOR_PARSER:-}"
if [ -z "$PARSER" ]; then
  if have jq; then
    PARSER="jq"
  elif [ -n "$PY" ]; then
    PARSER="python3"
  else
    PARSER="none"
  fi
fi

# Every parser prints one line split by the ASCII unit separator (0x1F), which
# keeps empty fields in place (tabs would collapse them):
#   used_percentage | used_tokens | window_size | model_name
# Empty fields mean "not available".
parse_with_jq() {
  local line pct used win transcript model
  line="$(printf '%s' "$INPUT" | jq -r '
    [
      (.context_window.used_percentage // "" | tostring),
      ((.context_window.current_usage // null)
        | if . == null then ""
          else ((.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)) | tostring
          end),
      (.context_window.context_window_size // "" | tostring),
      (.transcript_path // ""),
      (.model.display_name // .model.id // "Claude")
    ] | join("\u001f")' 2>/dev/null)" || line=""

  IFS=$'\x1f' read -r pct used win transcript model <<EOF
$line
EOF

  if [ -z "${pct:-}" ] && [ -z "${used:-}" ] && [ -n "${transcript:-}" ] && [ -f "$transcript" ]; then
    used="$(tail -n 500 "$transcript" | jq -R -r '
      fromjson?
      | select((.isSidechain // false) | not)
      | select((.message | type) == "object" and (.message.usage | type) == "object")
      | .message.usage
      | ((.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0))
    ' 2>/dev/null | tail -n 1)"
  fi

  printf '%s\037%s\037%s\037%s\n'"${pct:-}" "${used:-}" "${win:-}" "${model:-Claude}"
}

parse_with_python() {
  printf '%s' "$INPUT" | "$PY" -c '
import json, os, sys

def tokens(u):
    if not isinstance(u, dict):
        return None
    return (u.get("input_tokens") or 0) + (u.get("cache_creation_input_tokens") or 0) + (u.get("cache_read_input_tokens") or 0)

try:
    data = json.loads(sys.stdin.read() or "{}")
except Exception:
    data = {}

cw = data.get("context_window") or {}
pct = cw.get("used_percentage")
used = tokens(cw.get("current_usage"))
win = cw.get("context_window_size")
model = (data.get("model") or {}).get("display_name") or (data.get("model") or {}).get("id") or "Claude"

transcript = data.get("transcript_path") or ""
if pct is None and used is None and transcript and os.path.isfile(transcript):
    try:
        with open(transcript, "r", encoding="utf-8", errors="replace") as fh:
            lines = fh.readlines()[-500:]
        for raw in reversed(lines):
            try:
                entry = json.loads(raw)
            except Exception:
                continue
            if entry.get("isSidechain"):
                continue
            msg = entry.get("message")
            if isinstance(msg, dict) and isinstance(msg.get("usage"), dict):
                used = tokens(msg["usage"])
                break
    except Exception:
        pass

def s(v):
    return "" if v is None else str(v)

print("\x1f".join([s(pct), s(used), s(win), str(model)]))
' 2>/dev/null
}

case "$PARSER" in
  jq) RESULT="$(parse_with_jq)" ;;
  python3) RESULT="$(parse_with_python)" ;;
  *) RESULT="" ;;
esac

IFS=$'\x1f' read -r PCT USED WIN MODEL <<EOF
$RESULT
EOF
PCT="${PCT:-}"; USED="${USED:-}"; WIN="${WIN:-}"; MODEL="${MODEL:-Claude}"

# Window size: your override wins, then what Claude Code reports, then 200k.
WINDOW="${CLAUDE_CONTEXT_WINDOW:-${WIN:-200000}}"
WINDOW="${WINDOW%%.*}"
case "$WINDOW" in ''|*[!0-9]*|0) WINDOW=200000 ;; esac

USED="${USED%%.*}"
case "$USED" in *[!0-9]*) USED="" ;; esac

# Recompute from tokens when we have them (respects a custom window size);
# otherwise fall back to the percentage Claude Code reported.
if [ -n "$USED" ]; then
  PCT=$(( USED * 100 / WINDOW ))
else
  PCT="${PCT%%.*}"
  case "$PCT" in *[!0-9]*) PCT="" ;; esac
fi

human_k() {
  # 46213 -> 46k, 1000000 -> 1M
  if [ "$1" -ge 1000000 ] && [ $(( $1 % 1000000 )) -eq 0 ]; then
    echo "$(( $1 / 1000000 ))M"
  else
    echo "$(( $1 / 1000 ))k"
  fi
}

if [ -z "$PCT" ]; then
  if [ "$MODE" = "statusline" ]; then
    if [ "$PARSER" = "none" ]; then
      echo "$MODEL | Context: n/a (install jq or python3)"
    else
      echo "$MODEL | Context: waiting for first reply"
    fi
  fi
  exit 0
fi

WARNING="⚠️ CONTEXT AT ${PCT}%: Consider running /compact or starting a fresh session with REVISION_SPEC.md to prevent context rot."

if [ "$PCT" -ge "$THRESHOLD" ]; then
  if [ "$MODE" = "hook" ]; then
    # JSON output makes Claude Code show the message to you without blocking.
    printf '{"systemMessage": "%s"}\n' "$WARNING"
  else
    echo "$WARNING"
  fi
else
  if [ "$MODE" = "statusline" ]; then
    if [ -n "$USED" ]; then
      echo "🟢 $MODEL | Context ${PCT}% ($(human_k "$USED")/$(human_k "$WINDOW"))"
    else
      echo "🟢 $MODEL | Context ${PCT}%"
    fi
  fi
fi

exit 0
