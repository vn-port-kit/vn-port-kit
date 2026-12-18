# Verification Log

Evidence for the slimmed toolkit architecture (opt-in `addons/vnkit/` primitives +
`PortKit` smoke/GPU capture harness + lightweight `vnkit` helper CLI).

**Environment**

| Tool | Version |
| --- | --- |
| OS | macOS (arm64, Apple M5 Pro) |
| Godot | 4.7.2.stable.official.ed1daf0bf |
| Python | 3.14 via `uv` (requires 3.11+) |

## 1. Full verification (`./scripts/verify.sh`)

```bash
./scripts/verify.sh             # full toolkit + starter check
./scripts/verify.sh --port-only # fast title-only check (import, smoke, vnkit check)
```

- **Godot import**: passed (0 errors)
- **Headless smoke (`godot --headless --path . -- --smoke`)**: `PortKit smoke: OK (1 cases)`
- **GDScript toolkit tests (`tests/run_tests.gd`)**: **18 tests, 18 passed, 0 failed**
  - `tests/test_storage_save_profile.gd`: atomic `VNStorage` (including hidden-file directory cleanup), numbered + named `VNSaveStore` slot isolation (`named_<key>.json`), pagination, atomic PNG thumbnails, corrupt field-type isolation, strict/non-strict version checks (including unversioned save rejection), `VNProfile` freeform settings, corrupt field recovery, batched read DB, generic unlocks, global `sf.*` flags
  - `tests/test_text_loc.gd`: `VNText` variable escaping (brackets & backslashes via `[bs]`), nested brackets, whole-number float formatting, `[size=N]`, `[ruby]` attribute sanitization, `[w=N]`, `[wc]`, typing plans; `PortSmokeRunner`/`VNTestCase` mismatched Variant type `assert_eq`, `wait_until`, `capture_when`; `VNLocalization` switching, non-Japanese fallback, `__var.*`, `missing_ids()`, localized UI texture resolution
  - `tests/test_ruby_label.gd`: `VNRubyEffect` multi-instance isolation, adjacent same-reading spans, wrapped span deduplication, `ruby_pad()`/`refresh_spacing()` with `ruby_gap`, `default_color` inheritance vs explicit `ruby_color`
  - `tests/test_audio_rng_fonts.gd`: `VNAudio` buses (`BGM`, `BGS`, `SE`, `Voice`), volume dB/mute, WAV `loop_offset`, BGS, managed SE channels, state snapshot/restore, exit cleanup, multi-channel voices; `VNRNG` determinism; `VNFonts` BCP-47 locale chains (`ja`, `ko`, `zh`, `zh-Hant`, `en`), cache reuse, `missing_chars()`
- **Python helper tests (`uv run --project tools pytest -q`)**: **49 passed**
  - `tools/tests/test_check.py`, `test_cli.py`, `test_fontcheck.py`, `test_imagediff.py`, `test_texttable.py`, `test_uiassets.py`, `test_xp3.py`
- **Project check (`uv run --project tools vnkit check --root .`)**: `check ok: 0 warning(s)`

## 2. Real GPU screenshot capture (`./scripts/capture.sh`)

```bash
./scripts/capture.sh --out build/captures
./scripts/capture.sh --out build/captures --exported
uv run --project tools vnkit inspect-image build/captures/starter.png --json
```

- Captures `starter.png` (`1280×720`, non-blank, ruby annotations and bold styling visually verified) and `captures.json` from both the project and the exported uncompressed macOS `.app` bundle.

## 3. Standalone exports (`PORT_STRICT_EXPORT=1 ./scripts/export.sh`)

- `build/macos/VNPortKit.app` — uncompressed macOS universal `.app` bundle (`x86_64`, `arm64`), verified with strict ASCII bundle/executable/`.pck` checks, `codesign --verify --deep --strict` (`valid on disk`, `satisfies its Designated Requirement`), and isolated smoke + GPU capture (`PortKit smoke: OK (1 cases)`)
- `build/windows/VNPortKit.exe` — Windows x64 executable with embedded PCK (cross-exported on macOS; native Windows smoke runs in CI on `windows-latest`)
