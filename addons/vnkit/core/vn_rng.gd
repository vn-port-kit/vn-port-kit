class_name VNRNG
extends RefCounted
## Small deterministic PRNG (xorshift32) whose whole state is a single integer.
##
## Deterministic and serialisable so that save files restore the exact same random
## sequence. Quality is more than sufficient for visual-novel decisions; do not use
## it for cryptography.

const MASK_32: int = 0xFFFFFFFF
const DEFAULT_SEED: int = 0x9E3779B9

## Current generator state (always a positive 32-bit integer).
var state: int = DEFAULT_SEED


## Seeds the generator. Zero is remapped to the default seed to avoid a stuck state.
func seed_rng(value: int) -> void:
	state = value & MASK_32
	if state == 0:
		state = DEFAULT_SEED


## Advances the generator and returns the next unsigned 32-bit integer.
func next_u32() -> int:
	var x: int = state
	x ^= (x << 13) & MASK_32
	x ^= (x >> 17)
	x ^= (x << 5) & MASK_32
	state = x & MASK_32
	if state == 0:
		state = DEFAULT_SEED
	return state


## Returns a float in the range [0.0, 1.0).
func randf() -> float:
	return float(next_u32()) / 4294967296.0


## Returns an integer in the inclusive range [[param min_value], [param max_value]].
func range_int(min_value: int, max_value: int) -> int:
	if max_value <= min_value:
		return min_value
	var span: int = max_value - min_value + 1
	return min_value + (next_u32() % span)


## Returns `true` with the given probability (0.0 – 1.0).
func chance(probability: float) -> bool:
	if probability <= 0.0:
		return false
	if probability >= 1.0:
		return true
	return randf() < probability


## Picks one element from a non-empty array uniformly.
func pick(items: Array) -> Variant:
	if items.is_empty():
		return null
	return items[range_int(0, items.size() - 1)]
