class_name VNConfig
extends Resource
## Per-title configuration for a VN Port Kit project.
##
## One [VNConfig] resource (`res://game/title.tres`) describes everything the kit
## needs to boot a title: metadata, locales, character display names, UI overrides
## and where data lives. Edit this file when porting a title; the addon itself
## never hardcodes title-specific values.

## A/B run VN scripts. C owns a scene with shared services. D owns its runtime.
@export_enum("A", "B", "C", "D") var port_mode: String = "A"
@export_file("*.tscn") var entry_scene: String = ""
@export_file("*.json") var checks_path: String = ""


func uses_ir() -> bool:
	return port_mode in ["A", "B"]


## Title shown on the title screen and in save metadata.
@export var title: String = "Untitled VN"
## Optional subtitle / tagline shown under the title.
@export var subtitle: String = ""
## Game version string, stored in save metadata.
@export var version: String = "1.0.0"

## Recorded design resolution of the original game. The actual window/stretch
## size is configured in `project.godot` (`window/size/viewport_*`); keep both in sync.
@export var base_resolution: Vector2i = Vector2i(1280, 720)
## Locales this title ships with. Each locale needs `<data_root>/text/<locale>.json`.
@export var locales: PackedStringArray = PackedStringArray(["ja"])
## Locale used when no preference exists and as the first translation fallback.
@export var default_locale: String = "ja"

## Script id started by "New Game" (loaded from `<data_root>/scripts/<id>.vns`).
@export var default_script: String = "main"
## Start label inside [member default_script].
@export var start_label: String = "start"
## Root folder that holds `scripts/`, `text/` and `manifest.json`.
@export var data_root: String = "res://game/data"
## Root folder that holds the actual image/audio files referenced by the manifest.
@export var asset_root: String = "res://game/assets"

## Logical image key under `ui/` used as the title screen background (for example
## `"title_bg"` resolves to manifest key `ui/title_bg`).
@export var title_background: String = ""
## Optional logical image key under `ui/` for a decorative title logo (`"title_logo"`
## resolves to `ui/title_logo`). The default title screen does not draw it; override
## `screen:title` to render it.
@export var title_logo: String = ""

## Character display names, keyed by character id:
## `{"alice": {"ja": "アリス", "ko": "앨리스", "en": "Alice", "color": "#ffb3c7"}}`.
@export var characters: Dictionary = {}
## Default values for `[name]`-style text variables. Flags in game state override these.
@export var default_vars: Dictionary = {}

## Logical UI ids (`screen:title`, `component:textbox`, ...; see [VNUiIds]) mapped
## to scene/script paths. Anything not overridden falls back to the bundled default UI.
@export var ui_overrides: Dictionary = {}

## Optional GDScript file that registers Mode B plugin handlers (see docs/PORTING_GUIDE.md).
@export var plugins_script: String = "res://game/gameplay/game_plugins.gd"

## Default text speed in characters per second (0 = instant). Stored as a setting default.
@export var text_speed_cps: float = 45.0
## Default auto-mode wait in seconds after a line finishes.
@export var auto_delay_sec: float = 1.4
## Number of regular save slots (slot 0 is reserved for autosave).
@export var save_slots: int = 12
## Enable the F1 developer overlay in debug builds.
@export var enable_devtools: bool = true
## Arbitrary per-title metadata that the kit ignores.
@export var extra: Dictionary = {}


## Returns the character entry for [param char_id] or an empty dictionary.
func character(char_id: String) -> Dictionary:
	if characters.has(char_id) and characters[char_id] is Dictionary:
		return characters[char_id]
	return {}


## Returns the configured value for a text variable, or [param fallback] when unset.
func default_var(var_name: String, fallback: String = "") -> String:
	if default_vars.has(var_name):
		return str(default_vars[var_name])
	return fallback
