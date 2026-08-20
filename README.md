# snitchr

A lean, dependency-light terminal notification tool for **Claude Code**. On every
Claude Code event it plays a random sound clip for the matching **category** and
shows a desktop notification + tab-title badge labelled with the session's name.

Inspired by [peon-ping](https://github.com/), rebuilt as a small, hackable
bash + `afplay` + `terminal-notifier` + `jq` tool (no compiled binaries).

![snitchr demo](demo.gif)

> The GIF shows the CLI. In use, each Claude Code event also plays a random sound
> clip and pops a desktop banner labelled with the session name.

## Install

Requires macOS, [`jq`](https://jqlang.github.io/jq/), and (recommended)
[`terminal-notifier`](https://github.com/julienXX/terminal-notifier):

```bash
brew install jq terminal-notifier
git clone https://github.com/NicolaiHedam/snitchr.git && cd snitchr
./install.sh
```

The installer copies snitchr into `~/.claude/hooks/snitchr`, **merges** its hooks into
`~/.claude/settings.json` (existing hooks are preserved; a backup is made), seeds
a fallback `default` pack from your own macOS system sounds, and symlinks the
`snitchr` CLI into `~/.local/bin`. Re-running it is safe.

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
~/.claude/hooks/snitchr/packs/<pack>/sounds/<category>/
```

Make a new pack by copying the folder structure of an existing one, then
`snitchr pack <name>`.

## CLI

```
snitchr status                     show config
snitchr on | off                   master switch
snitchr mute [45m]                 silence for a while, then un-mute itself (default 30m)
snitchr unmute                     end a timed mute early
snitchr calls on | off             auto-mute while the mic is live or a call holds the display
snitchr calls                      report whether a call is detected right now
snitchr volume 0.4                 playback volume (0.0–1.0)
snitchr pack <name>                set active pack (when rotation is off)
snitchr packs                      list packs
snitchr category task.error off    toggle one category
snitchr test [category]            play a category's sound now
snitchr name "My Session"          label the current directory (writes ./.snitchr-name)
snitchr rotation                   show rotation mode + list
snitchr rotation mode <m>          off | round-robin | random | session
snitchr rotation set a b c         replace the rotation list
snitchr rotation add|remove <pack> edit the rotation list
```

## Going quiet

`snitchr mute 45m` silences everything and un-mutes itself when the time is up, so a
meeting can't leave you muted for the rest of the day. `snitchr on` also clears it.

`snitchr calls on` mutes automatically while the mic is captured by any app, or while
something holds a display-sleep assertion — between them that covers Teams and Zoom calls,
Meet in a browser tab, and Slack huddles. It costs about 20 ms per hook and needs no
permissions. Two things to know: video playback holds a display assertion too, so this
also mutes while you watch something, and `caffeinate` is ignored on purpose.

`snitchr calls` on its own reports whether a call is being detected right now.

## Session badge / naming

The notification title is the session label, resolved as:
`/snitchr-name <name>` (typed in chat) → `./.snitchr-name` file → git repo name → folder name.

Type `/snitchr-name Frontend` in any Claude Code session to label that terminal —
it's intercepted before reaching the model.

## Pack rotation

- `off` — always use `active_pack`.
- `round-robin` — next pack in the list on every notification.
- `random` — a random pack from the list per notification.
- `session` — each session sticks to one pack (assigned round-robin), so two
  terminals open at once sound different.

## Debug

`SNITCHR_DEBUG=1` makes `snitchr.sh` print the chosen pack/category/file to stderr.

## License

Code: MIT (see [LICENSE](LICENSE)). **Bundled sounds** in `packs/` are provided
by the repository author and may carry their own terms — see
[packs/README.md](packs/README.md). Apple system sounds are **not** redistributed;
the `default` fallback pack is generated locally at install time from your own
machine.
