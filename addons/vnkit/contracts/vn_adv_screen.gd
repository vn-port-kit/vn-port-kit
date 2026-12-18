class_name VNAdvScreen
extends VNScreenBase
## Contract for the in-game (ADV) screen.
##
## The ADV screen is intentionally free-form: it presents [VNSayLine]s, choices,
## stage events and forwards player intents to [VNRuntime]. The default
## implementation composes the registry components (`component:stage`,
## `component:textbox`, ...) so titles can either swap the whole screen or only
## individual components. A custom ADV screen must at least:
## - render `say_shown` lines (or embed `component:textbox`),
## - render `choices_requested` and send `choice_selected` intents,
## - send the `advance` intent to finish lines,
## - call `flow.to_title()` when the player wants to return to the title screen.
