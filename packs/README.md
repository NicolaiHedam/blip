# Sound packs

Each pack is a folder with a `manifest.json` and a `sounds/<category>/` directory
per category. The engine globs each category folder and picks a clip at random.

## Bundled packs

- **dahlgard** — custom voice clips bundled by the repository author.

## Licensing of audio

The audio files in this directory are **not** covered by the project's MIT code
license. They are included by the author under their own terms. If you fork or
redistribute this repo, make sure you have the right to share any audio you add,
and replace these with your own clips if you do not.

Apple macOS system sounds are intentionally **not** committed here. The installer
generates a `default` fallback pack locally from `/System/Library/Sounds` on the
machine where you install — that copy stays on your machine.
