#!/bin/bash
# blip uninstaller — removes blip hooks from settings.json and the CLI symlink.
# Leaves your config/sounds in place unless you pass --purge.
set -euo pipefail

CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DEST="$CLAUDE_DIR/hooks/blip"
SETTINGS="$CLAUDE_DIR/settings.json"
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

if [ -f "$SETTINGS" ]; then
  cp "$SETTINGS" "$SETTINGS.bak.$(date +%Y%m%d-%H%M%S)"
  tmp=$(mktemp)
  jq '
    .hooks = ((.hooks // {}) | with_entries(
      .value |= [ .[] | select( ([.hooks[].command] | any(test("/hooks/blip/"))) | not ) ]
    ))
    | .hooks |= with_entries(select(.value | length > 0))
  ' "$SETTINGS" > "$tmp" && mv -f "$tmp" "$SETTINGS"
  echo "Removed blip hooks from $SETTINGS (backup saved)."
fi

[ -L "$HOME/.local/bin/blip" ] && rm -f "$HOME/.local/bin/blip" && echo "Removed CLI symlink."

if [ "$PURGE" -eq 1 ]; then
  rm -rf "$DEST"
  echo "Purged $DEST (config + sounds removed)."
else
  echo "Left $DEST in place (config + sounds). Re-run with --purge to delete it."
fi
echo "Done. Restart Claude Code sessions to drop the hooks."
