class_name VNRNG
extends RefCounted
## Deterministic serialisable xorshift32 PRNG for reproducible saves and tests.

const MASK_32: int = 0xFFFFFFFF
const DEFAULT_SEED: int = 0x9E3779B9

var state: int = DEFAULT_SEED


func seed_rng(value: int) -> void:
	state = value & MASK_32
	if state == 0:
		state = DEFAULT_SEED


func next_u32() -> int:
	var x: int = state
	x ^= (x << 13) & MASK_32
	x ^= (x >> 17)
	x ^= (x << 5) & MASK_32
	state = x & MASK_32
	if state == 0:
		state = DEFAULT_SEED
	return state


func randf() -> float:
	return float(next_u32()) / 4294967296.0


func range_int(min_value: int, max_value: int) -> int:
	if max_value <= min_value:
		return min_value
	var span: int = max_value - min_value + 1
	return min_value + (next_u32() % span)


func chance(probability: float) -> bool:
	if probability <= 0.0:
		return false
	if probability >= 1.0:
		return true
	return randf() < probability


func pick(items: Array) -> Variant:
	if items.is_empty():
		return null
	return items[range_int(0, items.size() - 1)]
