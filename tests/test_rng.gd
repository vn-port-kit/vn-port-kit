extends VNTestCase
## Tests for the deterministic, serialisable [VNRNG].


func test_same_seed_same_sequence() -> void:
	var a := VNRNG.new()
	var b := VNRNG.new()
	a.seed_rng(42)
	b.seed_rng(42)
	for i in range(20):
		assert_eq(a.next_u32(), b.next_u32(), "sequence diverged at %d" % i)


func test_different_seeds_differ() -> void:
	var a := VNRNG.new()
	var b := VNRNG.new()
	a.seed_rng(1)
	b.seed_rng(2)
	var same: int = 0
	for i in range(10):
		if a.next_u32() == b.next_u32():
			same += 1
	assert_lt(same, 3)


func test_state_roundtrip_resumes_sequence() -> void:
	var a := VNRNG.new()
	a.seed_rng(98765)
	for i in range(5):
		a.next_u32()
	var saved_state: int = a.state
	var expected: Array = []
	for i in range(10):
		expected.append(a.next_u32())

	var b := VNRNG.new()
	b.state = saved_state
	for i in range(10):
		assert_eq(b.next_u32(), expected[i], "restored sequence mismatch at %d" % i)


func test_zero_seed_is_remapped() -> void:
	var r := VNRNG.new()
	r.seed_rng(0)
	assert_ne(r.state, 0)
	var first: int = r.next_u32()
	assert_ne(first, 0)


func test_range_int_bounds() -> void:
	var r := VNRNG.new()
	r.seed_rng(7)
	for i in range(200):
		var v: int = r.range_int(3, 7)
		assert_true(v >= 3 and v <= 7, "value %d out of range" % v)
	assert_eq(r.range_int(5, 5), 5)
	assert_eq(r.range_int(9, 2), 9)


func test_randf_and_chance() -> void:
	var r := VNRNG.new()
	r.seed_rng(11)
	for i in range(100):
		var f: float = r.randf()
		assert_true(f >= 0.0 and f < 1.0)
	assert_false(r.chance(0.0))
	assert_true(r.chance(1.0))
	assert_true(r.chance(1.5))
	assert_false(r.chance(-0.2))


func test_pick() -> void:
	var r := VNRNG.new()
	r.seed_rng(5)
	var items: Array = ["a", "b", "c"]
	for i in range(30):
		assert_has(items, r.pick(items))
	assert_null(r.pick([]))


func test_state_stays_positive_32bit() -> void:
	var r := VNRNG.new()
	r.seed_rng(0xFFFFFFFF)
	for i in range(1000):
		var v: int = r.next_u32()
		assert_true(v > 0 and v <= 0xFFFFFFFF, "state out of range: %d" % v)
