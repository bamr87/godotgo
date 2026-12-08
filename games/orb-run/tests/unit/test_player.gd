extends GodotGoTest
## Character controller: scene wiring, input mapping and real physics on a test
## floor: jumping, the second jump, the dash, momentum, pads, strips and
## platforms.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
## Game time runs this many times faster than real time in these tests. Each
## physics step is still a sixtieth of a second (see GodotGoTest.fast_forward),
## so the controller is the one a player gets; only the waiting is shorter.
const SPEED := 4

var _player: Player
var _extras: Array[Node] = []


func before_each() -> void:
	fast_forward(SPEED)
	_player = add_scene(PLAYER_SCENE) as Player
	_extras = []


func after_each() -> void:
	for action in [
		Player.ACTION_JUMP,
		Player.ACTION_FORWARD,
		Player.ACTION_SPRINT,
		Player.ACTION_DASH,
		Player.ACTION_LOOK_RIGHT,
	]:
		Input.action_release(action)
	for node in _extras:
		await free_node(node)
	await free_node(_player)


func _settle_on_floor() -> void:
	_extras.append(add_floor_3d())
	_player.global_position = Vector3(0, 0.02, 0)
	await physics_frames(20)


func _tap(action: StringName) -> void:
	Input.action_press(action)
	await physics_frames(2)
	Input.action_release(action)


## Highest point reached over the next [param frames] physics frames.
func _peak(frames: int) -> float:
	var peak := _player.global_position.y
	for i in frames:
		await tree.physics_frame
		peak = maxf(peak, _player.global_position.y)
	return peak


func test_resolves_camera_pivot_from_scene() -> void:
	assert_not_null(_player.camera_pivot)
	assert_eq(_player.camera_pivot.name, &"CameraPivot")


func test_physics_layers() -> void:
	assert_eq(_player.collision_layer, 2, "layer 2 = player")
	assert_eq(_player.collision_mask, 1, "collides with world only")


func test_mouse_capture_toggle() -> void:
	if is_headless():
		skip("headless DisplayServer ignores mouse mode")
		return
	_player.set_mouse_captured(true)
	assert_true(_player.is_mouse_captured())
	_player.set_mouse_captured(false)
	assert_false(_player.is_mouse_captured())


func test_a_headless_run_never_captures_the_pointer() -> void:
	if not is_headless():
		skip("only meaningful without a display")
		return
	assert_false(_player.is_mouse_captured())


func test_wish_direction_is_zero_without_input() -> void:
	assert_eq(_player.get_wish_direction(), Vector3.ZERO)


func test_forward_input_moves_along_negative_z() -> void:
	Input.action_press(Player.ACTION_FORWARD)
	var direction := _player.get_wish_direction()
	assert_almost_eq(direction.z, -1.0)
	assert_almost_eq(direction.x, 0.0)


func test_rests_on_floor_under_gravity() -> void:
	await _settle_on_floor()
	assert_true(_player.is_on_floor())
	assert_almost_eq(_player.global_position.y, 0.0, 0.05)


func test_it_falls_faster_than_the_engine_default() -> void:
	assert_almost_eq(_player.gravity(), 9.8 * _player.gravity_scale, 0.001)
	assert_true(_player.gravity() > 9.8)


func test_jump_from_floor_emits_jumped_and_launches_upward() -> void:
	await _settle_on_floor()
	var jumps := record(_player.jumped)
	await _tap(Player.ACTION_JUMP)
	assert_eq(jumps.size(), 1)
	assert_true(_player.velocity.y > 0.0, "upward velocity after jump")
	assert_false(_player.is_on_floor())


func test_a_jump_really_rises_as_high_as_the_envelope_says() -> void:
	# The sector validator trusts MoveEnvelope; this is what ties it to the
	# physics engine instead of to an equation that might not match it.
	await _settle_on_floor()
	var expected := MoveEnvelope.from_player(_player).jump_apex()
	Input.action_press(Player.ACTION_JUMP)
	var peak := await _peak(60)
	assert_almost_eq(peak, expected, expected * 0.08, "peak %f, envelope %f" % [peak, expected])


func test_landing_emits_fall_speed() -> void:
	_extras.append(add_floor_3d())
	_player.global_position = Vector3(0, 3.0, 0)
	var lands := record(_player.landed)
	for i in 200:
		await tree.physics_frame
		if not lands.is_empty():
			break
	assert_eq(lands.size(), 1)
	assert_true(
		lands[0][0] > 3.0, "fall speed from 3 m should exceed 3 m/s, got %s" % str(lands[0][0])
	)


func test_walking_and_sprinting_reach_their_target_speeds() -> void:
	await _settle_on_floor()
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(30)
	assert_almost_eq(_player.horizontal_speed(), _player.speed, 0.2)
	Input.action_press(Player.ACTION_SPRINT)
	await physics_frames(30)
	assert_almost_eq(_player.horizontal_speed(), _player.speed * _player.sprint_multiplier, 0.2)
	Input.action_release(Player.ACTION_SPRINT)
	Input.action_release(Player.ACTION_FORWARD)
	await physics_frames(30)
	assert_almost_eq(_player.horizontal_speed(), 0.0, 0.05, "decelerates to rest")


func test_a_second_jump_in_the_air_goes_higher_than_one() -> void:
	await _settle_on_floor()
	var doubles := record(_player.double_jumped)
	Input.action_press(Player.ACTION_JUMP)
	var single := await _peak(18)
	Input.action_release(Player.ACTION_JUMP)
	await tree.physics_frame
	assert_true(_player.has_air_jump())
	Input.action_press(Player.ACTION_JUMP)
	var double := await _peak(40)
	Input.action_release(Player.ACTION_JUMP)
	assert_eq(doubles.size(), 1)
	assert_false(_player.has_air_jump())
	assert_true(double > single + 0.8, "single %f, double %f" % [single, double])
	var expected := MoveEnvelope.from_player(_player).double_jump_apex()
	assert_true(double <= expected + 0.1, "never higher than the envelope allows")


func test_there_is_only_one_air_jump_until_the_floor_gives_it_back() -> void:
	await _settle_on_floor()
	var doubles := record(_player.double_jumped)
	await _tap(Player.ACTION_JUMP)
	await physics_frames(4)
	await _tap(Player.ACTION_JUMP)
	await physics_frames(4)
	await _tap(Player.ACTION_JUMP)
	assert_eq(doubles.size(), 1, "the third press finds nothing left")
	for i in 200:
		await tree.physics_frame
		if _player.is_on_floor():
			break
	await tree.physics_frame
	assert_true(_player.has_air_jump(), "landing hands it back")


func test_a_dash_covers_its_distance_and_then_cools_down() -> void:
	await _settle_on_floor()
	var dashes := record(_player.dashed)
	var start := _player.global_position
	assert_true(_player.try_dash())
	assert_true(_player.is_dashing())
	assert_almost_eq(_player.dash_charge(), 0.0, 0.01)
	assert_false(_player.try_dash(), "not while one is running")
	await physics_frames(roundi(_player.dash_time * 60.0) + 1)
	assert_false(_player.is_dashing())
	var covered := Vector2(_player.global_position.x - start.x, _player.global_position.z - start.z)
	var expected := _player.dash_speed * _player.dash_time
	assert_almost_eq(covered.length(), expected, 0.6)
	assert_true(covered.y < 0.0, "with nothing held it goes straight ahead, which is -Z")
	assert_false(_player.try_dash(), "the cooldown is still running")
	assert_eq(dashes.size(), 1)
	await physics_frames(roundi(_player.dash_cooldown * 60.0) + 2)
	assert_almost_eq(_player.dash_charge(), 1.0)
	assert_true(_player.try_dash())


func test_the_dash_action_dashes() -> void:
	await _settle_on_floor()
	var dashes := record(_player.dashed)
	await _tap(Player.ACTION_DASH)
	assert_eq(dashes.size(), 1)


func test_a_dash_in_the_air_holds_its_height() -> void:
	_extras.append(add_floor_3d())
	_player.global_position = Vector3(0, 6.0, 0)
	await physics_frames(6)
	assert_true(_player.velocity.y < -1.0, "falling")
	_player.try_dash()
	await tree.physics_frame
	var height := _player.global_position.y
	await physics_frames(5)
	assert_almost_eq(_player.global_position.y, height, 0.02, "gravity waits for the dash")
	assert_almost_eq(_player.horizontal_speed(), _player.dash_speed, 0.5)


func test_a_dash_never_leaves_the_player_slower_than_it_found_them() -> void:
	await _settle_on_floor()
	_player.try_dash()
	await physics_frames(roundi(_player.dash_time * 60.0) + 2)
	assert_true(
		_player.horizontal_speed() >= _player.speed, "came out at %f" % _player.horizontal_speed()
	)


func test_the_air_does_not_take_momentum_away() -> void:
	await _settle_on_floor()
	Input.action_press(Player.ACTION_FORWARD)
	Input.action_press(Player.ACTION_SPRINT)
	await physics_frames(30)
	var running := _player.horizontal_speed()
	Input.action_press(Player.ACTION_JUMP)
	await physics_frames(2)
	Input.action_release(Player.ACTION_JUMP)
	Input.action_release(Player.ACTION_FORWARD)
	Input.action_release(Player.ACTION_SPRINT)
	await physics_frames(15)
	assert_false(_player.is_on_floor())
	assert_almost_eq(_player.horizontal_speed(), running, 0.1, "hands off, speed kept")


func test_a_pad_throws_the_player_to_its_height_and_returns_the_air_jump() -> void:
	await _settle_on_floor()
	var pad := JumpPad.new()
	pad.launch_height = 5.0
	pad.position = Vector3(0, 0, 4)
	_extras.append(add_node(pad))
	var launches := record(_player.launched)
	await _tap(Player.ACTION_JUMP)
	await physics_frames(3)
	await _tap(Player.ACTION_JUMP)
	assert_false(_player.has_air_jump())
	_player.global_position = Vector3(0, 0.02, 4)
	_player.velocity = Vector3.ZERO
	# One second: past the top of a five metre throw, short of landing on the
	# pad again.
	var peak := await _peak(60)
	assert_eq(launches.size(), 1)
	assert_almost_eq(peak, 5.0, 0.4, "peak %f" % peak)
	assert_true(_player.has_air_jump(), "a pad is the start of a route, not just a lift")


func test_a_boost_strip_sets_the_speed_and_the_speed_carries() -> void:
	await _settle_on_floor()
	var strip := BoostStrip.new()
	strip.direction = Vector3(1, 0, 0)
	strip.position = Vector3(0, 0, 0)
	_extras.append(add_node(strip))
	var boosts := record(strip.boosted)
	await physics_frames(3)
	assert_eq(boosts.size(), 1)
	assert_true(_player.velocity.x >= strip.boost_speed - 0.5, "x speed %f" % _player.velocity.x)
	# Off the strip with nothing held, the ground brakes only gently for a while.
	await physics_frames(20)
	assert_true(_player.global_position.x > 1.5, "it carried the player off the strip")
	assert_true(
		_player.horizontal_speed() > _player.speed * _player.sprint_multiplier,
		"still faster than a sprint: %f" % _player.horizontal_speed()
	)
	await physics_frames(120)
	assert_almost_eq(_player.horizontal_speed(), 0.0, 0.1, "and it does wear off")


func test_a_moving_platform_carries_the_player() -> void:
	var mover := Mover.create(Vector3(0, 1, 0), Vector3(6, 1, 0), 0.0, null)
	_extras.append(add_node(mover))
	_player.global_position = Vector3(0, 1.05, 0)
	await physics_frames(20)
	assert_true(_player.is_on_floor())
	var offset := _player.global_position.x - mover.global_position.x
	await physics_frames(70)
	assert_true(mover.global_position.x > 1.5, "the platform has travelled")
	assert_true(_player.is_on_floor(), "and the player is still standing on it")
	assert_almost_eq(_player.global_position.x - mover.global_position.x, offset, 0.3)


func test_looking_turns_the_body_and_tilts_the_camera_within_limits() -> void:
	_player.look(Vector2(0.5, 0.2))
	assert_almost_eq(_player.rotation.y, -0.5)
	assert_almost_eq(_player.camera_pivot.rotation.x, -0.2)
	_player.look(Vector2(0.0, 9.0))
	assert_almost_eq(_player.camera_pivot.rotation.x, -_player.pitch_limit)
	_player.look(Vector2(0.0, -20.0))
	assert_almost_eq(_player.camera_pivot.rotation.x, _player.pitch_limit)


func test_the_look_actions_turn_the_view_for_sticks_and_keys() -> void:
	var before := _player.rotation.y
	Input.action_press(Player.ACTION_LOOK_RIGHT)
	await physics_frames(10)
	Input.action_release(Player.ACTION_LOOK_RIGHT)
	assert_true(
		_player.rotation.y < before - 0.1, "turned right by %f" % (before - _player.rotation.y)
	)


func test_with_control_disabled_nothing_gets_through() -> void:
	await _settle_on_floor()
	_player.control_enabled = false
	var jumps := record(_player.jumped)
	var dashes := record(_player.dashed)
	Input.action_press(Player.ACTION_FORWARD)
	await _tap(Player.ACTION_JUMP)
	await _tap(Player.ACTION_DASH)
	await physics_frames(10)
	assert_eq(jumps.size(), 0)
	assert_eq(dashes.size(), 0)
	assert_almost_eq(_player.horizontal_speed(), 0.0, 0.01)
	assert_eq(_player.get_wish_direction(), Vector3.ZERO)


func test_teleport_puts_the_player_at_rest_facing_the_given_way() -> void:
	await _settle_on_floor()
	_player.velocity = Vector3(5, 3, 1)
	_player.look(Vector2(1.0, 0.4))
	_player.try_dash()
	_player.teleport(Vector3(3, 0.1, -2), PI * 0.5)
	assert_eq(_player.global_position, Vector3(3, 0.1, -2))
	assert_eq(_player.velocity, Vector3.ZERO)
	assert_almost_eq(_player.rotation.y, PI * 0.5)
	assert_almost_eq(_player.camera_pivot.rotation.x, 0.0)
	assert_false(_player.is_dashing())
	assert_almost_eq(_player.dash_charge(), 1.0)


func test_the_camera_shakes_within_metres_not_pixels() -> void:
	_player.shake.add(1.0)
	await physics_frames(3)
	var camera := _player.get_node(^"CameraPivot/Camera3D") as Camera3D
	assert_true(absf(camera.h_offset) <= Player.SHAKE_OFFSET.x + 0.001)
	assert_true(absf(camera.v_offset) <= Player.SHAKE_OFFSET.y + 0.001)
	assert_true(_player.shake.is_active())
	for i in 90:
		await tree.physics_frame
	assert_false(_player.shake.is_active())
	assert_eq(camera.h_offset, 0.0, "a finished shake leaves the camera exactly at rest")
