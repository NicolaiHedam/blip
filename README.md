# blip

A lean, dependency-light terminal notification tool for **Claude Code**. On every
Claude Code event it plays a random sound clip for the matching **category** and
shows a desktop notification + tab-title badge labelled with the session's name.

Inspired by [peon-ping](https://github.com/), rebuilt as a small, hackable
bash + `afplay` + `terminal-notifier` + `jq` tool (no compiled binaries).

## Install

Requires macOS, [`jq`](https://jqlang.github.io/jq/), and (recommended)
[`terminal-notifier`](https://github.com/julienXX/terminal-notifier):

```bash
brew install jq terminal-notifier
git clone <your-repo-url> blip && cd blip
./install.sh
```

The installer copies blip into `~/.claude/hooks/blip`, **merges** its hooks into
`~/.claude/settings.json` (existing hooks are preserved; a backup is made), seeds
a fallback `default` pack from your own macOS system sounds, and symlinks the
`blip` CLI into `~/.local/bin`. Re-running it is safe.

> On macOS 13+ the first banner triggers an **Allow** prompt — accept it, then
> set **System Settings → Notifications → terminal-notifier** to **Banners**.
> Hooks take effect in **new** Claude Code sessions.

Uninstall: `./uninstall.sh` (add `--purge` to also delete config + sounds).

## Categories

| Category          | Fires on (Claude Code hook)        |
|-------------------|------------------------------------|
| `session.start`   | SessionStart (30s cooldown)        |
| `task.acknowledge`| UserPromptSubmit (off by default)  |
| `task.complete`   | Stop, SubagentStop                 |
| `task.error`      | PostToolUseFailure (Bash)          |
| `input.required`  | Notification, PermissionRequest    |
| `resource.limit`  | PreCompact                         |
| `user.spam`       | ≥3 prompts within 10s              |

## Your own sounds

Drop audio files (`.mp3 .wav .aiff .aif .m4a .caf`) into a category folder — the
engine globs the folder and random-picks, so multiple clips per category just
work, with no back-to-back repeats.

```
~/.claude/hooks/blip/packs/<pack>/sounds/<category>/
```

Make a new pack by copying the folder structure of an existing one, then
`blip pack <name>`.

## CLI

```
blip status                     show config
blip on | off                   master switch
blip volume 0.4                 playback volume (0.0–1.0)
blip pack <name>                set active pack (when rotation is off)
blip packs                      list packs
blip category task.error off    toggle one category
blip test [category]            play a category's sound now
blip name "My Session"          label the current directory (writes ./.blip-name)
blip rotation                   show rotation mode + list
blip rotation mode <m>          off | round-robin | random | session
blip rotation set a b c         replace the rotation list
blip rotation add|remove <pack> edit the rotation list
```

## Session badge / naming

The notification title is the session label, resolved as:
`/blip-name <name>` (typed in chat) → `./.blip-name` file → git repo name → folder name.

Type `/blip-name Frontend` in any Claude Code session to label that terminal —
it's intercepted before reaching the model.

## Pack rotation

- `off` — always use `active_pack`.
- `round-robin` — next pack in the list on every notification.
- `random` — a random pack from the list per notification.
- `session` — each session sticks to one pack (assigned round-robin), so two
  terminals open at once sound different.

## Debug

`BLIP_DEBUG=1` makes `blip.sh` print the chosen pack/category/file to stderr.

## License

Code: MIT (see [LICENSE](LICENSE)). **Bundled sounds** in `packs/` are provided
by the repository author and may carry their own terms — see
[packs/README.md](packs/README.md). Apple system sounds are **not** redistributed;
the `default` fallback pack is generated locally at install time from your own
machine.
