class_name VNTitleScreen
extends VNScreenBase
## Contract for the title screen.
##
## Custom title screens extend this class and call the `do_*` helpers from their
## own buttons, which keeps overrides tiny while still emitting the contract
## signals. A title screen should offer: new game, continue (when a save exists),
## load, gallery, settings and quit. Overlays such as save/load and settings can be
## reused from the registry (`component:save_load`, `component:settings`).

signal new_game_requested
signal continue_requested
signal gallery_requested
signal quit_requested


## Returns `true` when at least one valid save slot exists.
func can_continue() -> bool:
	return ctx != null and ctx.save.has_any()


## Returns the slot id that "Continue" would load, or -1.
func latest_slot() -> int:
	return ctx.save.latest_slot() if ctx != null else -1


## Starts a new game.
func do_new_game() -> void:
	new_game_requested.emit()
	if ctx != null:
		flow.new_game()


## Loads the most recent save.
func do_continue() -> void:
	continue_requested.emit()
	if ctx != null:
		flow.continue_latest()


## Opens the gallery screen.
func do_gallery() -> void:
	gallery_requested.emit()
	if ctx != null:
		flow.open_gallery()


## Quits the application.
func do_quit() -> void:
	quit_requested.emit()
	if ctx != null:
		flow.quit_game()
