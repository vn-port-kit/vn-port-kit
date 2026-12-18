# IR v1 Specification

The A/B runtime executes **one** instruction set: the normalised IR
(`.vns`, JSON). Adapters translate original engine scripts (KAG, System4, BGI,
…) into this IR, so the runtime, save format and UI never depend on an original
engine.

- GDScript definition: `addons/vnkit/core/vn_ir.gd`
- Python mirror & validator: `tools/vnkit/ir.py`
- Producer: each port's per-title converter under `tools/` (see `docs/ADAPTERS.md`)

Keep the GDScript/Python definitions and this document in sync when changing the IR.

## 1. Document format

A script is a single UTF-8 JSON object:

```json
{
  "ir_version": 1,
  "script_id": "main",
  "source": "main.ks",
  "instructions": [
    {"op": "label", "name": "start"},
    {"op": "say", "speaker": "mio", "text": "t_0001", "voice": "v_001"},
    {"op": "end"}
  ]
}
```

| Field | Type | Meaning |
| --- | --- | --- |
| `ir_version` | int | Must be `1`. A different value fails validation. |
| `script_id` | string | Script identifier; equals the file name without `.vns`. |
| `source` | string | Informational origin (file name) written by the adapter. |
| `instructions` | array | Ordered instructions. Execution starts at a label. |

Validation (`VNScript.from_dict`, `vnkit validate-ir`) checks:

- `ir_version == 1`, `instructions` is an array of objects
- every `op` is known and all required fields are present
- `set.operator` is one of `=`, `+=`, `-=`
- `choice.options` is a non-empty array of `{text, target}` objects
- `wait.sec` is a non-negative number
- `label` names are non-empty and unique
- every `jump`, `if`, `call` and choice `target` resolves to a label in the same
  script (a `jump` with a different `script` field is checked when executed)
- conditions in `if` and choice options parse in the condition language

All branch destinations and explicit jump script names must be non-blank strings.
Execution errors emit `script_failed` and enter `FAILED` separately from a
successful `script_finished`. Smoke runs also fail on absent plugins, choices
with no visible options, missing resources and falling off the script.

Runtime rule: `state.pc` points at the **next** instruction to execute. An
instruction that waits (`say`, `choice`, `wait`, `plugin`) records its own index
in `state.wait.pc`; `state.pc` already points past it. When the wait resolves,
execution continues at `state.pc`.

## 2. Instructions

Field types: `id`/`name`/`text`/`target`/`cond`/`var` are strings unless noted.
Durations are seconds (adapters convert from milliseconds).

### Flow

| Op | Required | Optional (default) | Behaviour |
| --- | --- | --- | --- |
| `nop` | – | – | Does nothing. |
| `label` | `name` | – | Emits `label_reached(name)`. |
| `jump` | `target` | `script` | Jumps to `target` in the current script. With `script` ≠ current script id, loads that script first, clears the call stack (return addresses belong to the old script) and emits `script_switched(script)`. |
| `call` | `target` | – | Pushes the return address and jumps to `target`. |
| `ret` | – | – | Pops the return address. With an empty stack the script finishes. |
| `if` | `cond`, `target` | – | Jumps to `target` when `cond` evaluates truthy. |
| `set` | `var`, `operator`, `value` | – | Mutates `state.flags[var]`, or persistent `profile.flags[key]` when `var` starts with `sf.`. `=`: assign; `+=`: numeric add or string concatenation; `-=`: numeric subtract. `value` may be int, float, string or bool. |
| `choice` | `options` | `prompt` | Waits for a choice (see below). |
| `wait` | `sec` | – | Waits `sec` seconds (`WAIT_TIMER`); advanced by `VNRuntime.tick(delta)`. `sec <= 0` continues immediately. |
| `chapter` | `text` | – | Sets `state.chapter` to the text id and emits `chapter_changed(text_id, plain_title)`. The flow autosaves on this event. |
| `plugin` | `id` | `args`, `var` | Waits for a Mode B handler (see below). |
| `end` | – | – | Finishes the script (`script_finished`). |

**Choice options** — each option is an object:

```json
{
  "text": "t_0002",
  "target": "opt_help",
  "cond": "trust >= 2",
  "set": {"var": "trust", "operator": "+=", "value": 1}
}
```

- `text`: text id shown as the option label.
- `target`: label to jump to when picked.
- `cond` (optional): condition evaluated against current flags at the moment the
  choice is shown. Options whose condition is false are hidden. Indices are
  assigned to **visible** options (`0..n-1`).
- `set` (optional): flag mutation applied when the option is selected, before
  jumping.
- `prompt` (optional on the instruction): text id shown above the options.
- If no option is visible, the choice is skipped with a warning.

**Plugin** — `{"op": "plugin", "id": "mini_game", "var": "score", "args": {...}}`

- The runtime emits `plugin_requested(id, args, var)` and calls the handler
  registered for `id` via `VNContext.register_plugin(id, callable)`.
- The handler receives `args` and must call `ctx.runtime.complete_plugin(result)`
  (synchronously or later, e.g. after awaiting UI). A missing handler logs a
  warning and completes with `null` so scripts never hang.
- If `var` is set and `result` is not `null`, `apply_set(var, "=", result)` stores it in `state.flags` (or persistent `profile.flags` for `sf.*`).
- `plugin_completed(id, result)` is emitted afterwards.
- Headless runs must drive the same plugin rules with deterministic inputs. A constant fallback cannot establish the outcome.

### Dialogue & text

| Op | Required | Optional (default) | Behaviour |
| --- | --- | --- | --- |
| `say` | `text` | `speaker`, `voice` | Resolves the line and waits for `advance` (`WAIT_INPUT`). Appends `{speaker, text}` to the backlog and plays `voice/<voice>` if present. The line is marked read in the profile when the player advances. |
| `text_clear` | – | – | Emits `text_cleared` (hides the message window). |

`text` is always a **text id**, never literal dialogue. The runtime resolves it
in the active locale (see [§4](#4-text-tables-and-markup)).

### Stage & media

| Op | Required | Optional (default) | State change / event |
| --- | --- | --- | --- |
| `bg` | `id` | `trans="fade"`, `dur=0.35` | `stage.bg = id`; `bg_changed(id, trans, dur)` |
| `char_show` | `char`, `pose`, `pos` | `layer=0`, `flip=false`, `trans="fade"`, `dur=0.2` | `stage.chars[char] = {pose, pos, layer, flip}`; `char_shown(char, pose, pos, layer, flip, trans, dur)`. `pos` is a name (`far_left`, `left`, `center`, `right`, `far_right`) or a float `0.0–1.0`. |
| `char_hide` | `char` | `trans="fade"`, `dur=0.2` | removes the character; `char_hidden(char, trans, dur)` |
| `char_hide_all` | – | – | clears characters; `chars_hidden_all()` |
| `cg_show` | `id` | `trans="fade"`, `dur=0.4` | `stage.cg = id`; unlocks `cg/<id>` in the gallery; `cg_shown(id, trans, dur)` |
| `cg_hide` | – | `trans="fade"`, `dur=0.3` | `stage.cg = ""`; `cg_hidden(trans, dur)` |
| `fx` | `name` | `params={}` | Transient one-shots (`shake`, `flash`, unless `params.persist=true`) emit `fx_requested` without persisting in `stage.fx`; `fade_out` and persistent custom effects are stored in `stage.fx`; `fade_in` clears `fade_out`; `clear` clears `stage.fx` (or `params.target`). |
| `transition` | `kind` | `dur=0.3` | `transition_requested(kind, dur)`. Default UI kinds: `fade_out`, `fade_in`, `flash`, `cut`. `fade_out` records persistent fade state in `stage.fx`; `fade_in`/`cut` clear it. |
| `movie` | `id` | `loop=false`, `skippable=true` | `stage.movie = id` (and `stage.movie_loop = true` when looping); `movie_requested(id, loop, skippable)`. Non-blocking; cleared automatically when presentation emits `movie_stopped`. |

### Audio

| Op | Required | Optional (default) | State change / event |
| --- | --- | --- | --- |
| `bgm` | `id` | `loop=true`, `fade=0.5`, `vol=1.0` | `state.audio = {bgm, bgm_loop, bgm_vol}`; unlocks `bgm/<id>`; `bgm_changed(id, loop)` |
| `bgm_stop` | – | `fade=0.5` | `state.audio.bgm = ""`; `bgm_changed("", false)` |
| `se` | `id` | `vol=1.0` | `se_played(id)` |

Audio is played by `VNAudioDirector` when a context has audio attached (the
`VN` autoload does; headless unit tests usually do not).

## 3. Condition language

Used by `if.cond` and choice option `cond`. Evaluated by `VNCondition`.

```
expr    := or
or      := and ( ("||" | "or") and )*
and     := not ( ("&&" | "and") not )*
not     := ("!" | "not") not | compare
compare := primary ( ("==" | "!=" | ">=" | "<=" | ">" | "<") primary )?
primary := "(" expr ")" | number | string | "true" | "false" | identifier
```

- Identifiers read `state.flags` (and `profile.flags` for `sf.<key>` persistent system flags); missing flags evaluate to `false`.
- Identifiers must start with an ASCII letter or `_` (matching both `VNCondition` and `vnkit validate-ir`).
- Numbers: integers and floats, negative literals allowed.
- Strings: single or double quotes with `\n`, `\t`, `\x` escapes.
- Truthiness: `false`, `0`, `0.0`, `""`, `null` are false; everything else true.
- `==`/`!=`: numeric comparison when both sides are numbers (int/float mix is
  fine), string comparison when both are strings, boolean equality for booleans;
  mixed types are not equal.
- `>`, `>=`, `<`, `<=`: numbers or strings; other combinations are `false`.
- Invalid expressions make validation fail; at runtime they evaluate to `false`.

Per-title converters are responsible for translating original expressions (for
example KAG `f.trust >= 2` → `trust >= 2`), including keeping variable names
consistent between conditions and `set` instructions.

## 4. Text tables and markup

Text lives in `<data_root>/text/<locale>.json` as a flat `{text_id: markup}` map.
Lookup order: active locale → `default_locale` → `ja` → `[text_id]` placeholder.
Missing lookups are recorded (`VNLocalization.missing_ids()`).

Reserved key conventions:

| Key | Purpose |
| --- | --- |
| `t_*`, `ch_*`, … | Scenario text produced by the adapter |
| `__var.<name>` | Localised default for `[name]` / `[var=name]` (e.g. `__var.name`) |
| `__ui.<key>` | Default UI strings (see `docs/UI_CONTRACTS.md`) |

### Neutral markup

| Markup | Meaning |
| --- | --- |
| `[br]` | Line break |
| `[w=300]` | Pause the typewriter for 300 ms (`[w]` = 300 ms) |
| `[wc]` | Pause the typewriter until the player clicks |
| `[ruby=かんじ]漢字[/ruby]` | Ruby (furigana). Rendered by `VNTextLabel`/`VNRubyEffect` as `[vrruby reading=かんじ]…[/vrruby]` in Godot BBCode. Readings must not contain `]` or spaces (sanitised to full-width). |
| `[b]…[/b]`, `[i]…[/i]`, `[color=#ffcc00]…[/color]` | Formatting passed through to Godot BBCode |
| `[name]`, `[var=key]` | Variable interpolation, resolved by `VNText.resolve` from `VNContext.variables()` (session flags > persistent `sf.*` flags > `__var.<key>` > config defaults). Whole-number JSON floats render without `.0`. Inserted values are escaped so brackets cannot inject markup. |
| `\[`, `\]` | Literal brackets |
| `[lb]`, `[rb]` | Literal brackets in already-escaped form (passed through) |
| anything else in brackets | Shown literally |

`VNText.typing_plan(resolved)` returns:

```gdscript
{
  "bbcode": String,                  # Godot BBCode for VNTextLabel
  "total": int,                      # visible characters (newlines and literal brackets included; ruby readings excluded)
  "pauses": Array[{at: int, ms: int}] # ms == -1 means wait for a click; `at` = visible chars revealed before pausing
}
```

## 5. Save state

`VNGameState.to_dict()` is what a save slot stores under `"state"`:

```json
{
  "schema": 1,
  "script_id": "main",
  "pc": 12,
  "call_stack": [],
  "flags": {"trust": 2},
  "rng_state": 123456789,
  "stage": {"bg": "bg_room", "chars": {"mio": {"pose": "smile", "pos": "center", "layer": 1, "flip": false}}, "cg": "", "movie": "", "fx": {}},
  "audio": {"bgm": "bgm_theme", "bgm_loop": true, "bgm_vol": 1.0},
  "chapter": "ch_01",
  "backlog": [{"speaker": "mio", "text": "t_0001", "voice": "v_001", "vars": {"coins": "10"}}],
  "playtime": 42.5,
  "wait": {"kind": "input", "pc": 11, "remaining": 0.0}
}
```

- `wait.kind` is `""`, `"input"`, `"choice"`, `"timer"` or `"plugin"`; `wait.pc`
  is the index of the instruction being waited on.
- On `restore()`: the runtime reloads `script_id`, restores flags/RNG/stage/audio,
  emits `stage_resynced(stage)` and syncs audio, then re-emits the pending line,
  choices, timer or plugin (re-invoking the plugin handler). The line/choice is
  re-resolved in the current locale. If a saved choice has no visible options
  any more (flags changed since saving), it is skipped and execution continues
  from the saved `pc`.
- `pc`, `call_stack` entries and `wait.pc` are raw instruction indices. Editing a
  released script can shift them and silently change what a save resumes on;
  bump `VNConfig.version` and re-test saves when released data changes.
  Explicitly different versions and future save schemas are ignored by the
  slot service. Preserve an older file for migration before overwriting it.
- JSON numbers are stored as floats; condition evaluation treats `2 == 2.0`.
- Read-text history, gallery unlocks, persistent `sf.*` system flags and settings live in the **profile**
  (`<user_dir>/profile.json`), not in save slots.
- Save metadata stores `chapter`, `preview_text_id`, `preview_speaker_id` and
  optional `preview_vars` alongside static `chapter_title`/`preview`/`speaker_name`
  fallbacks so save cards re-localise on language switches. `VNSaveService.slot_info()`
  reports `status` (`"empty"`, `"valid"`, `"incompatible"`, `"corrupt"`) and `saved_version`.

## 6. Versioning

The IR is versioned by `ir_version`. Additive optional fields keep version 1;
renamed/removed fields or changed semantics require bumping `IR_VERSION` in
`vn_ir.gd`, `ir.py`, this document and the adapters together.
