#!/bin/bash
# snitchr rename — UserPromptSubmit hook that intercepts `/snitchr-name <name>`.
# Stores a per-session label (keyed by session_id) used as the notification badge,
# and blocks the command from reaching the model. Any other prompt passes through.
set -uo pipefail

SNITCHR_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STATE="$SNITCHR_DIR/state.json"

INPUT=$(cat 2>/dev/null)
command -v jq >/dev/null 2>&1 || { exit 0; }

PROMPT=$(printf '%s' "$INPUT" | jq -r '.prompt // empty' 2>/dev/null)
SESSION_ID=$(printf '%s' "$INPUT" | jq -r '.session_id // "default"' 2>/dev/null)

# Only act on `/snitchr-name ...`; everything else passes straight through.
case "$PROMPT" in
  /snitchr-name*) ;;
  *) exit 0 ;;
esac

NAME=$(printf '%s' "$PROMPT" | sed -E 's#^[[:space:]]*/snitchr-name[[:space:]]*##; s#^[[:space:]]+##; s#[[:space:]]+$##')

[ -f "$STATE" ] || echo '{"sessions":{}}' > "$STATE"

if [ -z "$NAME" ]; then
  REASON="snitchr: usage — /snitchr-name <name>"
else
  tmp=$(mktemp "$STATE.XXXXXX") || exit 0
  if jq --arg s "$SESSION_ID" --arg n "$NAME" \
      '.sessions[$s] = ((.sessions[$s] // {}) | .name = $n)' "$STATE" > "$tmp" 2>/dev/null; then
    mv -f "$tmp" "$STATE"
  else
    rm -f "$tmp"
  fi
  REASON="snitchr: this session is now labelled \"$NAME\""
fi

# Block the prompt from reaching the model and show the confirmation to the user.
jq -cn --arg r "$REASON" '{decision:"block", reason:$r}'
exit 0
