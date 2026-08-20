#!/bin/bash
# snitchr — a lean terminal notification tool for Claude Code.
# Called by every Claude Code hook. Reads the event JSON on stdin, maps it to a
# category, picks a random sound clip for that category from the active pack,
# plays it, and shows a desktop notification + tab-title badge with the session label.
#
# Design goals: zero compiled deps (afplay + osascript + jq), always exit 0 fast.

SOURCE="${BASH_SOURCE[0]}"
while [ -L "$SOURCE" ]; do
  DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
  SOURCE="$(readlink "$SOURCE")"
  [[ "$SOURCE" != /* ]] && SOURCE="$DIR/$SOURCE"
done
SNITCHR_DIR="$(cd -P "$(dirname "$SOURCE")" && pwd)"
CONFIG="$SNITCHR_DIR/config.json"
STATE="$SNITCHR_DIR/state.json"

# Never let a hook failure surface to Claude Code.
exit_ok() { exit 0; }
trap exit_ok EXIT

[ -f "$CONFIG" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0

cfg() { local v; v=$(jq -r "$1" "$CONFIG" 2>/dev/null); [ "$v" = "null" ] && v=""; printf '%s' "$v"; }

[ "$(cfg '.enabled')" = "true" ] || exit 0

NOW=$(date +%s)

# ---- Mute gates (checked before anything expensive) ----
# 1. A timed mute set by `snitchr mute 45m`, which expires on its own.
MUTED_UNTIL=$(cfg '.muted_until'); [ -n "$MUTED_UNTIL" ] || MUTED_UNTIL=0
case "$MUTED_UNTIL" in ''|*[!0-9]*) MUTED_UNTIL=0 ;; esac
[ "$MUTED_UNTIL" -gt "$NOW" ] && exit 0

# 2. Opt-in call detection, read from pmset in ~20ms with no permissions and no
# extra dependency. Two independent signals, because neither covers everything:
#   audio-in                     coreaudiod publishes this while any app captures
#                                the mic — catches Meet in a browser tab and
#                                Slack huddles, which hold no sleep assertion.
#   NoDisplaySleepAssertion      what Teams and Zoom actually hold during a call
#                                ("Microsoft Teams Call in progress"). Verified
#                                live on a Teams call, macOS 15.
#   PreventUserIdleDisplaySleep  the modern spelling of the same thing; only the
#                                system-wide summary uses it today, but match it
#                                so a future macOS rename doesn't silently break.
# Video playback holds a display assertion too, so this also mutes during YouTube.
# caffeinate is excluded: keeping the machine awake on purpose is not a call.
if [ "$(cfg '.mute_during_calls')" = "true" ]; then
  if pmset -g assertions 2>/dev/null \
    | grep -E 'audio-in |NoDisplaySleepAssertion named:|PreventUserIdleDisplaySleep named:' \
    | grep -qv '(caffeinate)'; then
    exit 0
  fi
fi

# ---- Read the hook event ----
INPUT=$(cat 2>/dev/null)
get() { printf '%s' "$INPUT" | jq -r "$1 // empty" 2>/dev/null; }

EVENT=$(get '.hook_event_name')
SESSION_ID=$(get '.session_id'); [ -n "$SESSION_ID" ] || SESSION_ID="default"
CWD=$(get '.cwd'); [ -n "$CWD" ] || CWD=$(get '.workspace_roots[0]'); [ -n "$CWD" ] || CWD="$PWD"

# ---- Map hook event -> category ----
CATEGORY=""
case "$EVENT" in
  SessionStart)        CATEGORY="session.start" ;;
  UserPromptSubmit)    CATEGORY="task.acknowledge" ;;   # may become user.spam below
  Stop|SubagentStop)   CATEGORY="task.complete" ;;
  Notification|PermissionRequest) CATEGORY="input.required" ;;
  PostToolUseFailure)  CATEGORY="task.error" ;;
  PreCompact)          CATEGORY="resource.limit" ;;
  *)                   exit 0 ;;
esac

# ---- State helpers (atomic-ish read/modify/write) ----
[ -f "$STATE" ] || echo '{"sessions":{}}' > "$STATE"
write_state() { # $1 = jq filter; remaining args are passed to jq (e.g. --arg s X)
  local filter="$1"; shift
  local tmp; tmp=$(mktemp "$STATE.XXXXXX") || return 0
  if jq "$@" "$filter" "$STATE" > "$tmp" 2>/dev/null; then mv -f "$tmp" "$STATE"; else rm -f "$tmp"; fi
}

# Choose which pack plays this event, honouring pack_rotation_mode:
#   off|""  -> active_pack
#   round-robin -> next pack in the list each event (global counter)
#   random  -> a random pack from the list
#   session -> one sticky pack per session, rotating as new sessions appear
resolve_pack() {
  local mode default_pack idx pack len=0
  local list=()
  default_pack=$(cfg '.active_pack'); [ -n "$default_pack" ] || default_pack="default"
  mode=$(cfg '.pack_rotation_mode')
  while IFS= read -r line; do [ -n "$line" ] && { list[len]="$line"; len=$((len + 1)); }; done \
    < <(jq -r '(.pack_rotation // [])[]' "$CONFIG" 2>/dev/null)

  if [ -z "$mode" ] || [ "$mode" = "off" ] || [ "$len" -eq 0 ]; then
    printf '%s' "$default_pack"; return
  fi
  case "$mode" in
    round-robin)
      idx=$(jq -r '.rotation_index // 0' "$STATE" 2>/dev/null); [ -n "$idx" ] || idx=0
      pack="${list[idx % len]}"
      write_state '.rotation_index = (((.rotation_index // 0) + 1) % $len)' --argjson len "$len" ;;
    random)
      pack="${list[RANDOM % len]}" ;;
    session)
      pack=$(jq -r --arg s "$SESSION_ID" '.sessions[$s].pack // empty' "$STATE" 2>/dev/null)
      if [ -z "$pack" ]; then
        idx=$(jq -r '.session_rotation_index // 0' "$STATE" 2>/dev/null); [ -n "$idx" ] || idx=0
        pack="${list[idx % len]}"
        write_state '.session_rotation_index = (((.session_rotation_index // 0) + 1) % $len) | .sessions[$s] = ((.sessions[$s] // {}) | .pack = $p)' \
          --argjson len "$len" --arg s "$SESSION_ID" --arg p "$pack"
      fi ;;
    *) pack="$default_pack" ;;
  esac
  [ -n "$pack" ] && [ -d "$SNITCHR_DIR/packs/$pack" ] || pack="$default_pack"
  printf '%s' "$pack"
}

# ---- Spam detection: too many prompts in a short window -> user.spam ----
if [ "$EVENT" = "UserPromptSubmit" ]; then
  THRESH=$(cfg '.spam_threshold'); [ -n "$THRESH" ] || THRESH=3
  WIN=$(cfg '.spam_window_seconds'); [ -n "$WIN" ] || WIN=10
  CUTOFF=$((NOW - WIN))
  COUNT=$(jq -r --arg s "$SESSION_ID" --argjson cut "$CUTOFF" \
    '[(.sessions[$s].prompts // [])[] | select(. >= $cut)] | length' "$STATE" 2>/dev/null)
  [ -n "$COUNT" ] || COUNT=0
  write_state '.sessions[$s] = ((.sessions[$s] // {}) | .prompts = (((.prompts // []) + [$now]) | map(select(. >= $cut))))' \
    --arg s "$SESSION_ID" --argjson now "$NOW" --argjson cut "$CUTOFF"
  if [ "$((COUNT + 1))" -ge "$THRESH" ]; then CATEGORY="user.spam"; fi
fi

# ---- session.start cooldown (avoid double-fire on /clear, resume, etc.) ----
if [ "$CATEGORY" = "session.start" ]; then
  CD=$(cfg '.session_start_cooldown_seconds'); [ -n "$CD" ] || CD=30
  LAST=$(jq -r --arg s "$SESSION_ID" '.sessions[$s].last_start // 0' "$STATE" 2>/dev/null)
  [ -n "$LAST" ] || LAST=0
  if [ "$((NOW - LAST))" -lt "$CD" ]; then exit 0; fi
  write_state '.sessions[$s] = ((.sessions[$s] // {}) | .last_start = $now)' \
    --arg s "$SESSION_ID" --argjson now "$NOW"
fi

# ---- Is this category enabled? ----
[ "$(cfg ".categories.\"$CATEGORY\"")" = "true" ] || exit 0

# ---- Resolve the session label (the badge) ----
# Priority: explicit per-session name > .snitchr-name file in cwd > git repo > folder name.
LABEL=$(jq -r --arg s "$SESSION_ID" '.sessions[$s].name // empty' "$STATE" 2>/dev/null)
if [ -z "$LABEL" ] && [ -f "$CWD/.snitchr-name" ]; then
  LABEL=$(head -n1 "$CWD/.snitchr-name" 2>/dev/null | tr -d '\r\n')
fi
if [ -z "$LABEL" ]; then
  LABEL=$(git -C "$CWD" rev-parse --show-toplevel 2>/dev/null | xargs -I{} basename {} 2>/dev/null)
fi
[ -n "$LABEL" ] || LABEL=$(basename "$CWD")
[ -n "$LABEL" ] || LABEL="claude"

# ---- Friendly category text for the notification ----
PACK=$(resolve_pack)
PACK_DIR="$SNITCHR_DIR/packs/$PACK"
MANIFEST="$PACK_DIR/manifest.json"
CATLABEL=""
[ -f "$MANIFEST" ] && CATLABEL=$(jq -r --arg c "$CATEGORY" '.categories[$c].label // empty' "$MANIFEST" 2>/dev/null)
[ -n "$CATLABEL" ] || CATLABEL="$CATEGORY"

# ---- Pick a random sound for the category and play it ----
SOUND_DIR="$PACK_DIR/sounds/${CATEGORY//./_}"
VOL=$(cfg '.volume'); [ -n "$VOL" ] || VOL=0.5
if [ -d "$SOUND_DIR" ]; then
  shopt -s nullglob nocaseglob
  files=("$SOUND_DIR"/*.aiff "$SOUND_DIR"/*.aif "$SOUND_DIR"/*.wav "$SOUND_DIR"/*.mp3 "$SOUND_DIR"/*.m4a "$SOUND_DIR"/*.caf)
  shopt -u nullglob nocaseglob
  if [ "${#files[@]}" -gt 0 ]; then
    pick=""
    if [ "${#files[@]}" -eq 1 ] || [ "$(cfg '.avoid_repeat')" = "false" ]; then
      pick="${files[RANDOM % ${#files[@]}]}"
    else
      # Don't play the same clip this category played last time.
      last=$(jq -r --arg c "$CATEGORY" '.last_clip[$c] // empty' "$STATE" 2>/dev/null)
      cand=()
      for f in "${files[@]}"; do [ "$f" != "$last" ] && cand[${#cand[@]}]="$f"; done
      [ "${#cand[@]}" -eq 0 ] && cand=("${files[@]}")
      pick="${cand[RANDOM % ${#cand[@]}]}"
    fi
    write_state '.last_clip = ((.last_clip // {}) | .[$c] = $f)' --arg c "$CATEGORY" --arg f "$pick"
    [ -n "${SNITCHR_DEBUG:-}" ] && echo "snitchr: event=$EVENT category=$CATEGORY pack=$PACK label=$LABEL file=${pick#$SNITCHR_DIR/}" >&2
    ( afplay -v "$VOL" "$pick" >/dev/null 2>&1 & ) &
  fi
fi

# ---- Desktop notification (the visible badge) ----
# Prefer terminal-notifier (works on modern macOS where CLI osascript banners are
# suppressed); fall back to osascript where it isn't installed.
if [ "$(cfg '.desktop_notifications')" = "true" ]; then
  TN=$(command -v terminal-notifier 2>/dev/null)
  [ -z "$TN" ] && [ -x /opt/homebrew/bin/terminal-notifier ] && TN=/opt/homebrew/bin/terminal-notifier
  [ -z "$TN" ] && [ -x /usr/local/bin/terminal-notifier ] && TN=/usr/local/bin/terminal-notifier
  if [ -n "$TN" ]; then
    ( "$TN" -title "$LABEL" -message "$CATLABEL" -group "snitchr-$SESSION_ID" >/dev/null 2>&1 & ) &
  else
    msg=$(printf '%s' "$CATLABEL" | sed 's/"/\\"/g')
    ttl=$(printf '%s' "$LABEL" | sed 's/"/\\"/g')
    ( osascript -e "display notification \"$msg\" with title \"$ttl\"" >/dev/null 2>&1 & ) &
  fi
fi

# ---- Tab-title badge (best effort: write ANSI title to the session's terminal tty) ----
if [ "$(cfg '.tab_title')" = "true" ]; then
  tty=""; w="${PPID:-}"
  while [ -n "$w" ] && [ "$w" -gt 1 ] 2>/dev/null; do
    t=$(ps -p "$w" -o tty= 2>/dev/null | tr -d ' ')
    [ -n "$t" ] && [ "$t" != "??" ] && tty="/dev/$t"
    w=$(ps -p "$w" -o ppid= 2>/dev/null | tr -d ' ')
  done
  [ -n "$tty" ] && [ -w "$tty" ] && printf '\033]0;%s — %s\007' "$LABEL" "$CATLABEL" > "$tty" 2>/dev/null
fi

exit 0
