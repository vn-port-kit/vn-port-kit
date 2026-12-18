# VN Port Kit — Architecture & Design

[Agent workflow](AGENT_WORKFLOW.md) defines four execution modes for Godot
game ports. VNAppRoot starts the default VN UI for A/B. C mounts an independent
scene and builds only shared services. D mounts a scene with no VNContext.
The following sections describe the VN implementation and the services C reuses.
The framework does not supply engine-specific converters.

**Goals**

- Boot a ported title with the default skeleton alone: dialogue, ruby, choices,
  saves, settings, backlog, gallery, audio, localisation.
- Let every title replace any screen, component, theme or transition without
  touching the core.
- Give AI agents a single contract (`AGENTS.md`), a machine-checked data
  contract (`vnkit audit`) and a config-driven smoke playthrough.
- Stay correct on macOS (Intel + Apple Silicon) and on Windows with any system
  locale / UTF-8 setting.
- Make ports testable headlessly: deterministic runtime, isolated user
  directories.

**Non-goals**

- A universal VM for every original engine, or bundled per-engine adapters
  (each port writes its own converter under `tools/`).
- A full typesetting engine (vertical text is out of scope; ruby, wrapping and
  wait tags are in).
- Asset/font licensing management.

## 1. Layers

```
original data ──(per-title converter)──▶ scripts/*.vns + text/*.json + manifest.json
                                                │
                                                ▼
┌──────────────────────────── VN Core (UI-agnostic) ─────────────────────────────┐
│ VNRuntime (state machine)   VNText        VNLocalization   VNSaveService        │
│ VNGameState                 VNRNG         VNProfile        VNAssetResolver      │
│ VNCondition                 VNScript(Lib) VNSettings       VNAudioDirector     │
│ VNFlow (title ↔ game ↔ gallery)          VNEventBus (events)                   │
└───────────────┬────────────────────────────────────────────────▲───────────────┘
                │ semantic events                                │ intents / flow calls
                ▼                                                │
┌──────────────────────────── UI layer (title-owned) ─────────────────────────────┐
│ VNAppRoot + VNRegistry (overrides) + VNScreenBase contracts                     │
│ default screens (title / adv / gallery) + components (stage, textbox, choices, │
│ backlog, save/load, settings, pause, confirm) + VNTheme + VNTextLabel (ruby)    │
│ game/ui/* overrides, game/gameplay/* Mode B plugins                             │
└─────────────────────────────────────────────────────────────────────────────────┘
```

### Dependency rules

1. `core/` never imports or references `ui_default/`, scene paths or node names.
2. UI → core only through `VNEventBus` events, `VNRuntime.send_intent()` and
   `VNFlow` methods; core → UI only through events.
3. Text is Unicode end-to-end; original encodings (CP932, …) are decoded only at
   the converter boundary. The runtime never touches OS locale APIs.
4. Game state is serialisable and deterministic (RNG state included). Visual and
   audio state are part of saves so loading never replays the script.
5. `VNContext` is a plain `RefCounted` graph, usable without a scene tree; the
   `VN` autoload only adds the audio node, plugin registration and `tick(delta)`.

## 2. Core design

### Normalised IR (`VNScript`, `VNRuntime`)

Per-title converters compile original scripts into IR v1 (`docs/IR_SPEC.md`):
26 opcodes for flow, dialogue, stage, audio, timers, chapters and plugin hooks.
The runtime is a re-entrancy safe step loop:

- waits are explicit states (`WAIT_INPUT`, `WAIT_CHOICE`, `WAIT_TIMER`,
  `WAIT_PLUGIN`); `state.wait` records the waiting instruction for saves;
- intents (`advance`, `choice_selected`) and `complete_plugin()` may be called
  synchronously from inside event handlers without double-stepping;
- `restore()` reloads the script, emits `stage_resynced`, syncs audio and
  re-emits the pending line / choice / timer / plugin (re-invoking the handler);
- dialogue text is always a **text id** resolved through `VNLocalization`, so
  language switches and read tracking work without touching scripts.

### Text pipeline (`VNText`, `VNTextLabel`, `VNRubyEffect`)

Original markup is normalised by converters into a small neutral markup
(`[ruby=reading]base[/ruby]`, `[br]`, `[w=N]`, `[wc]`, formatting, `[name]`).
`VNText` resolves variables (escaping brackets), produces plain text, Godot
BBCode and a **typing plan** (visible character count + pause positions).

Godot 4.7's `RichTextLabel` has **no built-in ruby tag** (verified on 4.7.2:
`[ruby=…]` is rendered literally). The kit therefore ships:

- `VNRubyEffect`: a `RichTextEffect` that records each glyph's origin and parsed
  index during the label's draw pass;
- `VNTextLabel`: a `RichTextLabel` subclass whose `_draw()` paints readings
  centred above each ruby group, clamped to the label width, revealed when the
  first base glyph appears, with `line_separation` reserving space for readings
  on wrapped lines.

### Localisation, saves, profile

Locale variable defaults are indexed once per reload. The asset resolver
uses Godot's live resource cache without retaining every visited resource.
New read marks flush after two seconds of ticks, on a flow save, on other
profile writes and during disposal. A crash may lose the latest read marks.
Slot metadata includes the game version. An explicit version mismatch and
future save schema are rejected before Continue. Old unversioned metadata
remains readable. Tests and gameplay use separate storage roots.


- **Text tables** per locale (`text/<locale>.json`) with fallback
  active → default → `ja` → `[id]`; `__var.*` defaults and `__ui.*` UI strings
  are ordinary keys; speaker names/colours come from `VNConfig.characters`.
- **Save slots** (`slot_0.json` = autosave, `1..N` manual) store `state` +
  metadata (`chapter_title`, `preview`, `speaker_name`, `playtime`, locale,
  version) + optional PNG thumbnail; atomic temp-file writes; corrupt slots are
  isolated; `schema` field + `_migrate()` hook. Note: state stores raw
  instruction indices (`pc`, `call_stack`, `wait.pc`), so editing released
  scripts can invalidate old saves.
- **Profile** (`profile.json`, separate from slots): settings, read-text DB,
  gallery unlocks and persistent `sf.*` system flags shared across playthroughs.
  `cg_show` and `bgm` unlock entries automatically; skip-read mode uses the read
  DB (keyed by text id, so keep ids stable).
- **Flow** (`VNFlow`): base screens `title`, `adv`, `gallery`; `new_game()` and
  `load_slot()` create the ADV screen **before** starting/restoring so the fresh
  components receive every event; autosave on chapter changes and choice
  prompts; thumbnail provider hook; script end returns to title.

### Audio (`VNAudioDirector`)

A `Node` with two BGM players (crossfade, Ogg/MP3/WAV loop handling), a six-voice
SE pool, a voice player and a gallery preview player. Buses `BGM`, `SE`,
`Voice` are created on demand and fed from settings (`*_volume`). Missing audio
logs a warning and never crashes. Headless tests run without an audio node.

### Contract tooling (`tools/vnkit`)

Python 3.11+, standard library at runtime:

- `audit.py`: parses `VNConfig` `.tres`, then cross-checks config paths, IR
  structure and cross-script jumps, text ids per locale, manifest entries and
  files on disk, IR asset references, speaker ids, UI override ids/files and
  plugin registration.
- `ir.py`: IR validator mirroring `VNScript`/`VNCondition` in GDScript.
- `texttable.py`: JSON tables + CSV translation workbench (non-empty-cell import).
- `xp3.py`: standard XP3 reader/writer (raw + zlib segments and indexes, v1/v2
  indirect index, Adler-32 verification, deterministic writer, encrypted-archive
  detection) — reusable by per-title converters.
- `cli.py`: `vnkit port|audit|validate-ir|text export-csv|import-csv|pack-xp3|extract-xp3`.

## 3. UI skeleton

- **`VNRegistry`** resolves logical ids (`screen:title`, `component:textbox`, …)
  to `.tscn`/`.gd` overrides or bundled defaults; missing overrides fall back.
- **Screens** extend `VNScreenBase` (`VNTitleScreen`, `VNAdvScreen`,
  `VNGalleryScreen` contracts). `VNAppRoot` swaps the active screen on
  `flow.screen_changed`.
- **Components** are self-subscribing and individually replaceable:
  `VNStageView`, `VNTextboxView` (overridable style hooks), `VNChoiceListView`,
  `VNBacklogView`, `VNSaveLoadView`, `VNSettingsView`, `VNPauseMenu`,
  `VNConfirmDialog`.
- **Default ADV screen** composes components and adds auto mode, skip mode
  (read-only aware), quick bar, overlay stack, chapter card, toasts, save
  thumbnail capture and full keyboard/mouse controls.
- **Theme** `VNTheme`: code-built `Theme` with a night-sky palette and
  locale-aware `SystemFont` chains (no bundled fonts); rebuilt on locale change.
- **Mode B plugins**: `plugin` instructions call title-registered handlers under
  `game/gameplay/`; plugin UI is added under `ctx.ui_host` (`VNAppRoot`).

## 4. OS and encoding

- Runtime uses only Godot Unicode paths (`res://`, `user://`); no registry, no
  ANSI code page, no `fopen`, no OS locale calls.
- Assets are addressed by ASCII logical keys from `manifest.json`; original
  names/Unicode normalisation never reach runtime lookups.
- Project uses the GL Compatibility renderer and `canvas_items` stretch with
  `keep` aspect for broad macOS/Windows hardware coverage.
- Exports: macOS universal (x86_64 + arm64, ad-hoc signed) and Windows x64 with
  embedded PCK; `*.vns`/`*.json` included, tests/docs/tools excluded.
- CI runs the GDScript suite and smoke playthrough on Ubuntu, macOS and Windows,
  Python tests + audit, and exports both targets with a macOS smoke test.

## 5. Testing strategy

- **Unit** (headless GDScript, `tests/`, self-contained synthetic fixtures):
  conditions, RNG, text pipeline, IR validation, localisation, runtime
  execution, save/restore at every wait kind, flow, settings/profile, assets,
  registry/contracts, UI component behaviour (typewriter, waits, choices, stage,
  overlays, auto/skip, gallery, trace recorder).
- **Python** (`tools/tests/`): IR/condition parity, XP3 round-trips and edge
  cases, text table CSV, CLI, project audit (config, IR, text, manifest, assets,
  speakers, UI overrides, plugins).
- **Starter title**: `--smoke` plays the configured `default_script` headlessly
  from `start_label`; `scripts/verify.sh` runs it plus the suites and audit.
- **Release**: exports are built in CI; the exported macOS app is launched
  headlessly in CI as a smoke test.

## 6. Known limits & future work

- Encrypted archives and proprietary image/audio/script formats are handled by
  per-title converters, not by the kit.
- Vertical text and full kinsoku line-breaking are not implemented; horizontal
  wrapping relies on Godot's line breaker with `AUTOWRAP_WORD_SMART`.
- `SystemFont` chains rely on fonts installed by the OS (CJK fonts are present
  on standard macOS/Windows; Linux needs `fonts-noto-cjk`). Bundle licensed
  fonts for pixel-identical typography.
- Saves are instruction-index based; schema migration is a hook, not a library.
- RNG state is saved but IR has no random opcode; randomness belongs in plugins.
- Plugin-internal state is not part of the save schema; plugins must complete
  before saves or persist their own state.
- Save thumbnails are captured on demand by the default ADV screen (before an
  overlay opens or right before autosave, avoiding periodic GPU readbacks);
  custom ADV screens should install `VNFlow.thumbnail_provider` themselves.
