# vnkit tools

Zero-dependency Python 3.11+ helper CLI for Godot 4 game ports.

- `vnkit check [--root .] [--default-locale ja] [--json]` — validates `project.godot` main scene, `res://original/` isolation, duplicate-key-free JSON under `game/data/`, neutral markup & locale completeness under `game/data/text/`, and optional `manifest.json` asset paths.
- `vnkit text export-csv` / `import-csv` — CSV translation workbench for `text/<locale>.json` tables.
- `vnkit inspect-image <png>` — checks PNG dimensions and rejects blank/uniform captures.
- `vnkit compare-images <ref.png> <actual.png>` — computes pixel MAE, RMSE, diff ratio, similarity and optional diff PNG.
- `vnkit extract-xp3` / `pack-xp3` — stream-extract or pack standard (unencrypted) KiriKiri XP3 archives.

Run through `uv` from the repository root:

```bash
uv run --project tools vnkit --help
uv run --project tools pytest
```
