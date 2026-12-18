class_name VNGalleryScreen
extends VNScreenBase
## Contract for the gallery screen.
##
## The gallery lists CG and BGM keys from the asset manifest and shows whether the
## player unlocked them in [VNProfile]. Call `flow.to_title()` to return.

## Returns the logical CG keys known to the manifest, in sorted order.
func cg_keys() -> PackedStringArray:
	if ctx == null:
		return PackedStringArray()
	return ctx.assets.keys("images", "cg/")


## Returns the logical BGM keys known to the manifest, in sorted order.
func bgm_keys() -> PackedStringArray:
	if ctx == null:
		return PackedStringArray()
	return ctx.assets.keys("audio", "bgm/")


## Returns `true` when the CG with logical key `cg/<id>` is unlocked.
func is_cg_unlocked(id: String) -> bool:
	return ctx != null and ctx.profile.is_unlocked("cg", id)


## Returns `true` when the BGM with logical key `bgm/<id>` is unlocked.
func is_bgm_unlocked(id: String) -> bool:
	return ctx != null and ctx.profile.is_unlocked("bgm", id)


## Returns to the title screen, stopping any preview playback.
func go_back() -> void:
	if ctx != null and ctx.audio != null:
		ctx.audio.stop_preview()
	if ctx != null:
		flow.to_title()
