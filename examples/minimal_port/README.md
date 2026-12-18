# Minimal Port Reference

Reference patterns for Mode A/B ports. Godot ignores this folder (`.gdignore`)
and `export_presets.cfg` excludes `examples/*` from shipped builds.

| File | Demonstrates |
| --- | --- |
| `build_sample.py` | Deterministic converter: CP932/UTF-8 decoding, stable text IDs, neutral markup (`[ruby]`, `[wc]`), `sf.*` persistent system flags, `manifest.json`, `coverage.json`, and IR validation. |
| `sample_plugin.gd` | Mode B `plugin` handler: `ctx.set_meta(...)` retention, interactive overlay (`z_index = 100`), and deterministic rules-based headless execution for `--smoke`. |
| `custom_textbox.gd` | Minimal `VNTextboxView` subclass overriding `_create_panel_style()` and `_create_nameplate_style()`. |

Run the converter against a scratch directory:

```bash
uv run --project tools python examples/minimal_port/build_sample.py --out /tmp/sample_port
```
