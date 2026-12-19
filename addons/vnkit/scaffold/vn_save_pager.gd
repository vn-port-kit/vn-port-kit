class_name VNSavePager
extends RefCounted
## Opt-in paginated save/load controller wrapping [VNSaveStore].
##
## Handles page navigation, per-page slot metadata listing, overwrite-confirmation
## checks, and quick-save/quick-load helpers while leaving visual rendering to
## the title's own UI artwork.

signal page_changed(page: int)

var _store: VNSaveStore = null
var _total_slots: int = 100
var _slots_per_page: int = 10
var _page: int = 0
var _first_slot_index: int = 1


func setup(store: VNSaveStore, total_slots: int = 100, slots_per_page: int = 10, first_slot_index: int = 1) -> void:
	_store = store
	_total_slots = maxi(1, total_slots)
	_slots_per_page = maxi(1, slots_per_page)
	_first_slot_index = maxi(0, first_slot_index)
	_page = 0


func page_count() -> int:
	return maxi(1, int(ceil(float(_total_slots) / float(_slots_per_page))))


func current_page() -> int:
	return _page


func set_page(page: int) -> int:
	var next: int = clampi(page, 0, page_count() - 1)
	if next != _page:
		_page = next
		page_changed.emit(_page)
	return _page


func next_page() -> int:
	return set_page(_page + 1)


func prev_page() -> int:
	return set_page(_page - 1)


## Returns slot info dictionaries for [param page] (defaults to current page).
func slots_on_page(page: int = -1) -> Array[Dictionary]:
	var p: int = _page if page < 0 else clampi(page, 0, page_count() - 1)
	var start_slot: int = _first_slot_index + p * _slots_per_page
	var end_slot: int = mini(_first_slot_index + _total_slots - 1, start_slot + _slots_per_page - 1)
	var out: Array[Dictionary] = []
	for slot in range(start_slot, end_slot + 1):
		if _store == null:
			out.append({"slot": slot, "exists": false, "valid": false, "status": "empty", "meta": {}})
		else:
			out.append(_store.slot_info(slot).duplicate(true))
	return out


## Returns `true` when [param slot] already contains save data (caller should prompt for overwrite).
func needs_overwrite_confirm(slot: int) -> bool:
	if _store == null:
		return false
	return bool(_store.slot_info(slot).get("exists", false))


func quick_save(state: Dictionary, meta: Dictionary = {}, thumbnail: Image = null) -> bool:
	if _store == null:
		return false
	return _store.save_named("quicksave", state, meta, thumbnail)


func quick_load() -> Dictionary:
	if _store == null:
		return {}
	return _store.load_named("quicksave")


func has_quick_save() -> bool:
	if _store == null:
		return false
	return bool(_store.named_info("quicksave").get("exists", false))
