extends GodotGoTest
## Trauma-based screen shake: bounded, decaying, smooth and reproducible.

var _shake: Shake


func before_each() -> void:
	_shake = Shake.new(7)


func test_a_fresh_shake_is_still() -> void:
	assert_false(_shake.is_active())
	assert_eq(_shake.offset(), Vector2.ZERO)
	assert_eq(_shake.roll(), 0.0)
	assert_eq(_shake.strength(), 0.0)


func test_trauma_accumulates_and_is_capped_at_one() -> void:
	_shake.add(0.3)
	_shake.add(0.3)
	assert_almost_eq(_shake.trauma, 0.6)
	_shake.add(5.0)
	assert_eq(_shake.trauma, 1.0)
	assert_true(_shake.is_active())


func test_a_negative_amount_cannot_calm_a_shake() -> void:
	_shake.add(0.5)
	_shake.add(-0.4)
	assert_almost_eq(_shake.trauma, 0.5)


func test_strength_is_trauma_squared_so_small_hits_stay_small() -> void:
	_shake.add(0.5)
	assert_almost_eq(_shake.strength(), 0.25)
	_shake.add(0.5)
	assert_almost_eq(_shake.strength(), 1.0)


func test_trauma_decays_to_exactly_zero() -> void:
	_shake.decay = 2.0
	_shake.add(1.0)
	_shake.update(0.25)
	assert_almost_eq(_shake.trauma, 0.5)
	_shake.update(10.0)
	assert_eq(_shake.trauma, 0.0)
	assert_eq(_shake.offset(), Vector2.ZERO, "a finished shake leaves the camera exactly at rest")
	assert_eq(_shake.roll(), 0.0)


func test_the_offset_and_roll_never_exceed_their_limits() -> void:
	_shake.max_offset = Vector2(10.0, 6.0)
	_shake.max_roll = 0.1
	_shake.decay = 0.0
	_shake.add(1.0)
	var moved := false
	for i in 400:
		_shake.update(1.0 / 60.0)
		var offset := _shake.offset()
		assert_true(absf(offset.x) <= 10.0 and absf(offset.y) <= 6.0, "offset %s" % offset)
		assert_true(absf(_shake.roll()) <= 0.1)
		moved = moved or offset.length() > 1.0
	assert_true(moved, "full trauma should actually move the camera")


func test_the_two_axes_do_not_move_in_lockstep() -> void:
	_shake.decay = 0.0
	_shake.max_offset = Vector2(10.0, 10.0)
	_shake.add(1.0)
	var differing := 0
	for i in 60:
		_shake.update(1.0 / 60.0)
		var offset := _shake.offset()
		if absf(offset.x - offset.y) > 0.5:
			differing += 1
	assert_true(differing > 30, "x and y followed each other on %d of 60 frames" % (60 - differing))


func test_consecutive_frames_are_close_together() -> void:
	# Noise, not a new random number per frame: the camera should travel. The
	# steepest the interpolation gets is 1.5 times the gap between two lattice
	# values, which are at most 2 apart, so one frame can move an axis by no
	# more than 3 * frequency * delta of its range. A fresh random number per
	# frame would routinely cross the whole range instead.
	_shake.decay = 0.0
	_shake.frequency = 6.0
	_shake.max_offset = Vector2(10.0, 10.0)
	_shake.add(1.0)
	var delta := 1.0 / 60.0
	var limit := 3.0 * _shake.frequency * delta * 10.0
	_shake.update(delta)
	var previous := _shake.offset()
	for i in 240:
		_shake.update(delta)
		var offset := _shake.offset()
		var step := (offset - previous).abs()
		assert_true(
			step.x <= limit + 0.001 and step.y <= limit + 0.001,
			"jumped %s -> %s" % [previous, offset]
		)
		previous = offset


func test_the_same_seed_shakes_the_same_way() -> void:
	var twin := Shake.new(7)
	var other := Shake.new(8)
	var differs := false
	for shake: Shake in [_shake, twin, other]:
		shake.decay = 0.0
		shake.add(0.8)
	for i in 30:
		_shake.update(1.0 / 60.0)
		twin.update(1.0 / 60.0)
		other.update(1.0 / 60.0)
		assert_eq(_shake.offset(), twin.offset())
		assert_eq(_shake.roll(), twin.roll())
		differs = differs or _shake.offset() != other.offset()
	assert_true(differs, "a different seed should give a different shake")


func test_stop_ends_it_at_once() -> void:
	_shake.add(0.9)
	_shake.stop()
	assert_false(_shake.is_active())
	assert_eq(_shake.offset(), Vector2.ZERO)


func test_a_zero_or_negative_delta_changes_nothing() -> void:
	_shake.add(0.5)
	_shake.update(0.0)
	_shake.update(-1.0)
	assert_almost_eq(_shake.trauma, 0.5)
