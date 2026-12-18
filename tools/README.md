# vnkit tools

Zero-dependency Python 3.11+ helper CLI for Godot 4 game ports.

- `vnkit check [--root .] [--default-locale ja] [--check-fonts] [--json]` — validates `project.godot` (`run/main_scene` & ASCII `config/name`), macOS `export_presets.cfg` non-ASCII risks, `res://original/` isolation, duplicate-key-free JSON under `game/data/`, neutral markup, suspicious chars (`U+FFFD`/PUA) & locale completeness under `game/data/text/`, optional `manifest.json`, localized UI PNG overrides under `game/assets/ui/`, and optional bundled font coverage.
- `vnkit text export-csv` / `import-csv [--strict]` — CSV translation workbench for `text/<locale>.json` tables, optional `text_meta.json` context columns, and atomic duplicate/markup/placeholder validation.
- `vnkit ui check` / `sheet` — validates localized UI PNG overrides (`game/assets/ui/<locale>/...`) for dimension & alpha parity and generates checkerboard comparison sheets.
- `vnkit check-fonts` — inspects bundled TTF/OTF/TTC `cmap` coverage against rendered text tables.
- `vnkit inspect-image <png>` — checks PNG dimensions and rejects blank/uniform captures.
- `vnkit compare-images <ref.png> <actual.png>` — computes pixel MAE, RMSE, diff ratio, similarity and optional diff PNG.
- `vnkit extract-xp3` / `pack-xp3` — stream-extract or pack standard (unencrypted) KiriKiri XP3 archives.

Run through `uv` from the repository root:

```bash
uv run --project tools vnkit --help
uv run --project tools pytest
```
