class_name VNScreenBase
extends Control
## Base class for the base screens (title, ADV, gallery) shown by the app root.
##
## A screen is a full-rect [Control] that receives the shared [VNContext], the
## [VNFlow] and the [VNRegistry] through [method bind]. Subclasses override
## [method _on_bound] to build their UI. The app root only ever talks to screens
## through this contract.

## Shared context.
var ctx: VNContext = null
## Application flow (new game, load, save, title, gallery, quit).
var flow: VNFlow = null
## UI registry for resolving overridable components.
var registry: VNRegistry = null


## Called by the app root right after instantiation. Do not override without
## calling `super.bind(...)`; override [method _on_bound] instead.
func bind(p_ctx: VNContext, p_flow: VNFlow, p_registry: VNRegistry) -> void:
	ctx = p_ctx
	flow = p_flow
	registry = p_registry
	_on_bound()


## Virtual hook invoked by [method bind]. Build the screen here.
func _on_bound() -> void:
	pass


## Instantiates the component registered under [param id], or returns `null`.
func make_component(id: String) -> Node:
	if registry == null:
		return null
	return registry.instantiate(id)


## Adds [param node] as a full-rect child (anchors and offsets to all sides).
func add_full_rect(node: Control) -> void:
	node.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(node)
