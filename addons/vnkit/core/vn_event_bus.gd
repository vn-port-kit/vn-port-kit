class_name VNEventBus
extends RefCounted
## Semantic event hub connecting the UI-agnostic core to any presentation layer.
##
## The core only emits events defined here. UI screens and components subscribe to
## the signals they care about; they never reach into runtime internals. Tests and
## developer tools subscribe to the same signals to record traces.

# --- Script flow -----------------------------------------------------------
signal script_started(script_id: StringName, label: StringName)
signal script_failed(message: String)
signal script_finished(script_id: StringName)
signal script_switched(script_id: StringName)
signal label_reached(label: StringName)
signal chapter_changed(text_id: String, title: String)

# --- Dialogue --------------------------------------------------------------
signal say_shown(line: VNSayLine)
signal text_cleared()
signal choices_requested(prompt: String, items: Array[VNChoiceItem])
signal choice_resolved(index: int, target: String)
signal backlog_changed()

# --- Stage -----------------------------------------------------------------
signal bg_changed(id: String, trans: String, dur: float)
signal char_shown(char_id: String, pose: String, pos: Variant, layer: int, flip: bool, trans: String, dur: float)
signal char_hidden(char_id: String, trans: String, dur: float)
signal chars_hidden_all()
signal cg_shown(id: String, trans: String, dur: float)
signal cg_hidden(trans: String, dur: float)
signal fx_requested(name: String, params: Dictionary)
signal transition_requested(kind: String, dur: float)
signal movie_requested(id: String, loop: bool, skippable: bool)
signal movie_stopped()

# --- Audio -----------------------------------------------------------------
signal bgm_changed(id: String, loop: bool)
signal se_played(id: String)
signal voice_played(id: String)

# --- State synchronisation -------------------------------------------------
signal stage_resynced(stage: Dictionary)
signal state_restored()

# --- Plugins (Mode B gameplay hooks) ---------------------------------------
signal plugin_requested(id: String, args: Dictionary, var_name: String)
signal plugin_completed(id: String, result: Variant)

# --- Application flow / services -------------------------------------------
signal screen_changed(screen: StringName)
signal locale_changed(locale: String)
signal settings_changed()
signal saved(slot: int)
signal loaded(slot: int)
signal notify(message: String)
signal quit_requested()
