#!/bin/bash
# snitchr installer — installs snitchr into your Claude Code config and wires the hooks.
# Safe to re-run: it strips any previous snitchr hook entries before re-adding them,
# and never touches non-snitchr hooks. A timestamped backup of settings.json is made.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST="$CLAUDE_DIR/hooks/snitchr"
SETTINGS="$CLAUDE_DIR/settings.json"

bold() { printf '\033[1m%s\033[0m\n' "$1"; }
warn() { printf '\033[33m%s\033[0m\n' "$1"; }
ok()   { printf '\033[32m%s\033[0m\n' "$1"; }

bold "Installing snitchr → $DEST"

# ---- Dependency checks ----
command -v jq >/dev/null 2>&1     || { warn "jq is required. Install with: brew install jq"; exit 1; }
command -v afplay >/dev/null 2>&1 || { warn "afplay not found — snitchr currently targets macOS."; exit 1; }
if ! command -v terminal-notifier >/dev/null 2>&1; then
  warn "terminal-notifier not found (recommended for desktop banners on macOS 13+)."
  warn "  Install with: brew install terminal-notifier   (snitchr falls back to osascript without it)"
fi

# ---- Copy files ----
mkdir -p "$DEST/packs"
cp "$REPO_DIR/snitchr.sh" "$REPO_DIR/rename.sh" "$REPO_DIR/snitchr" "$DEST/"
[ -f "$REPO_DIR/README.md" ] && cp "$REPO_DIR/README.md" "$DEST/"
chmod +x "$DEST/snitchr.sh" "$DEST/rename.sh" "$DEST/snitchr"
cp -R "$REPO_DIR/packs/." "$DEST/packs/"

# config.json: don't overwrite an existing user config on re-install
if [ -f "$DEST/config.json" ]; then
  ok "Kept existing config.json"
else
  cp "$REPO_DIR/config.json" "$DEST/config.json"
  ok "Installed default config.json"
fi

# ---- Seed a 'default' fallback pack from this machine's system sounds (legal: local copy) ----
S=/System/Library/Sounds
if [ -d "$S" ] && [ ! -d "$DEST/packs/default" ]; then
  for c in session_start task_acknowledge task_complete task_error input_required resource_limit user_spam; do
    mkdir -p "$DEST/packs/default/sounds/$c"
  done
  cp "$S/Hero.aiff"   "$DEST/packs/default/sounds/session_start/"    2>/dev/null || true
  cp "$S/Blow.aiff"   "$DEST/packs/default/sounds/session_start/"    2>/dev/null || true
  cp "$S/Tink.aiff"   "$DEST/packs/default/sounds/task_acknowledge/" 2>/dev/null || true
  cp "$S/Pop.aiff"    "$DEST/packs/default/sounds/task_acknowledge/" 2>/dev/null || true
  cp "$S/Glass.aiff"  "$DEST/packs/default/sounds/task_complete/"    2>/dev/null || true
  cp "$S/Bottle.aiff" "$DEST/packs/default/sounds/task_complete/"    2>/dev/null || true
  cp "$S/Basso.aiff"  "$DEST/packs/default/sounds/task_error/"       2>/dev/null || true
  cp "$S/Sosumi.aiff" "$DEST/packs/default/sounds/task_error/"       2>/dev/null || true
  cp "$S/Ping.aiff"   "$DEST/packs/default/sounds/input_required/"   2>/dev/null || true
  cp "$S/Funk.aiff"   "$DEST/packs/default/sounds/resource_limit/"   2>/dev/null || true
  cp "$S/Frog.aiff"   "$DEST/packs/default/sounds/user_spam/"        2>/dev/null || true
  ok "Seeded 'default' fallback pack from $S"
fi

# ---- Wire hooks into settings.json (merge, idempotent) ----
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"
cp "$SETTINGS" "$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"

BS="$DEST/snitchr.sh"
RN="$DEST/rename.sh"
SNITCHR_HOOKS=$(cat <<EOF
{
  "SessionStart":      [ { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10 } ] } ],
  "UserPromptSubmit":  [
    { "matcher": "", "hooks": [ { "type": "command", "command": "$RN", "timeout": 5 } ] },
    { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] }
  ],
  "Stop":              [ { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] } ],
  "SubagentStop":      [ { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] } ],
  "Notification":      [ { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] } ],
  "PermissionRequest": [ { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] } ],
  "PostToolUseFailure":[ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] } ],
  "PreCompact":        [ { "matcher": "", "hooks": [ { "type": "command", "command": "$BS", "timeout": 10, "async": true } ] } ]
}
EOF
)

tmp=$(mktemp)
jq --argjson snitchr "$SNITCHR_HOOKS" '
  # strip any prior snitchr hook groups (commands pointing at .../hooks/snitchr/), keep all others
  .hooks = ((.hooks // {}) | with_entries(
    .value |= [ .[] | select( ([.hooks[].command] | any(test("/hooks/snitchr/"))) | not ) ]
  ))
  # append snitchr groups for each event
  | reduce ($snitchr | to_entries[]) as $e (.;
      .hooks[$e.key] = ((.hooks[$e.key] // []) + $e.value))
  # drop any event keys left empty
  | .hooks |= with_entries(select(.value | length > 0))
' "$SETTINGS" > "$tmp" && mv -f "$tmp" "$SETTINGS"
ok "Wired hooks into $SETTINGS (backup saved alongside)"

# ---- Symlink the CLI ----
if [ -d "$HOME/.local/bin" ]; then
  ln -sf "$DEST/snitchr" "$HOME/.local/bin/snitchr"
  ok "Linked CLI: ~/.local/bin/snitchr"
  case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) warn "Add ~/.local/bin to your PATH to use the 'snitchr' command.";; esac
else
  warn "~/.local/bin not found. Use the CLI via: $DEST/snitchr"
fi

echo
bold "Done. Next steps:"
echo "  • Banners on macOS 13+: first notification needs you to click 'Allow',"
echo "    then enable it under System Settings → Notifications → terminal-notifier (style: Banners)."
echo "  • Hooks take effect in NEW Claude Code sessions."
echo "  • Try it now:  snitchr status   and   snitchr test task.complete"
