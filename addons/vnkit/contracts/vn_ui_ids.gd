class_name VNUiIds
extends RefCounted
## Logical UI ids used with [VNRegistry] and [member VNConfig.ui_overrides].
##
## Screens and components are addressed by these names so the core never knows
## concrete scene paths. Per-title overrides map an id to a `.tscn` scene or a
## `.gd` script (instantiated with `.new()`).

# --- Base screens (shown exclusively by the app root) -----------------------
const SCREEN_TITLE: String = "screen:title"
const SCREEN_ADV: String = "screen:adv"
const SCREEN_GALLERY: String = "screen:gallery"

# --- Components (composed by screens; each can be overridden separately) -----
const COMP_STAGE: String = "component:stage"
const COMP_TEXTBOX: String = "component:textbox"
const COMP_CHOICE_LIST: String = "component:choice_list"
const COMP_BACKLOG: String = "component:backlog"
const COMP_SAVE_LOAD: String = "component:save_load"
const COMP_SETTINGS: String = "component:settings"
const COMP_PAUSE_MENU: String = "component:pause_menu"
const COMP_CONFIRM: String = "component:confirm"

const UI_ROOT: String = "res://addons/vnkit/ui_default/"


## Returns the bundled default scene/script path for every logical UI id.
static func default_scenes() -> Dictionary:
	return {
		SCREEN_TITLE: UI_ROOT + "screens/title_screen.tscn",
		SCREEN_ADV: UI_ROOT + "screens/adv_screen.tscn",
		SCREEN_GALLERY: UI_ROOT + "screens/gallery_screen.tscn",
		COMP_STAGE: UI_ROOT + "components/stage_view.tscn",
		COMP_TEXTBOX: UI_ROOT + "components/textbox_view.tscn",
		COMP_CHOICE_LIST: UI_ROOT + "components/choice_list_view.tscn",
		COMP_BACKLOG: UI_ROOT + "components/backlog_view.tscn",
		COMP_SAVE_LOAD: UI_ROOT + "components/save_load_view.tscn",
		COMP_SETTINGS: UI_ROOT + "components/settings_view.tscn",
		COMP_PAUSE_MENU: UI_ROOT + "components/pause_menu.tscn",
		COMP_CONFIRM: UI_ROOT + "components/confirm_dialog.tscn",
	}
