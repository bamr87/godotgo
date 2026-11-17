extends GodotGoTest
## The ship on its own: flying, aiming from every device, the trigger, the
## dash and the blades.

const SHIP_SCENE := preload("res://scenes/ship.tscn")

var _ship: Ship


func before_each() -> void:
	_ship = SHIP_SCENE.instantiate() as Ship
	_ship.use_input_override = true
	add_node(_ship)
	await tree.physics_frame


func after_each() -> void:
	for action: StringName in [&"aim_right", &"aim_left", &"aim_up", &"aim_down", &"fire", &"dash"]:
		Input.action_release(action)
	await free_node(_ship)


func test_the_ship_is_on_the_player_layer_and_sees_the_world() -> void:
	assert_eq(_ship.collision_layer, 2)
	assert_eq(_ship.collision_mask, 1)
	assert_eq(_ship.motion_mode, CharacterBody2D.MOTION_MODE_FLOATING)


func test_it_accelerates_to_its_top_speed_and_no_further() -> void:
	_ship.input_override = Vector2.RIGHT
	await physics_frames(3)
	assert_true(_ship.velocity.x > 0.0 and _ship.velocity.x < _ship.speed, "still accelerating")
	await physics_frames(30)
	assert_almost_eq(_ship.velocity.x, _ship.speed, 0.5)
	assert_true(_ship.position.x > 50.0)


func test_it_stops_crisply_when_nothing_is_held() -> void:
	_ship.input_override = Vector2.RIGHT
	await physics_frames(30)
	_ship.input_override = Vector2.ZERO
	await physics_frames(10)
	assert_eq(_ship.velocity, Vector2.ZERO)


func test_a_wish_longer_than_one_unit_is_clamped() -> void:
	_ship.input_override = Vector2(5, 5)
	assert_almost_eq(_ship.move_direction().length(), 1.0, 0.0001)
	await physics_frames(40)
	assert_almost_eq(_ship.velocity.length(), _ship.speed, 0.5, "diagonals are no faster")


func test_it_aims_at_the_override_point() -> void:
	_ship.aim_override = _ship.global_position + Vector2(0, 50)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.DOWN), 0.0, 0.0001)


func test_aiming_at_itself_keeps_the_last_good_direction() -> void:
	_ship.aim_override = _ship.global_position + Vector2(-80, 0)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.LEFT), 0.0, 0.0001)
	_ship.aim_override = _ship.global_position
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.LEFT), 0.0, 0.0001)


func test_the_pointer_aims_from_a_mouse_motion_event() -> void:
	_ship.use_input_override = false
	_point_at(_ship.global_position + Vector2(120, 0))
	await physics_frames(2)
	assert_almost_eq(
		_ship.aim_point().distance_to(_ship.global_position + Vector2(120, 0)), 0.0, 1.5
	)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.RIGHT), 0.0, 0.02)
	_point_at(_ship.global_position + Vector2(0, -90))
	await physics_frames(2)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.UP), 0.0, 0.02)


func test_the_stick_takes_over_from_the_pointer_and_the_pointer_takes_it_back() -> void:
	_ship.use_input_override = false
	_point_at(_ship.global_position + Vector2(120, 0))
	await physics_frames(2)
	Input.action_press(&"aim_up", 1.0)
	await physics_frames(2)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.UP), 0.0, 0.02)
	Input.action_release(&"aim_up")
	await physics_frames(2)
	assert_almost_eq(
		_ship.aim_direction().distance_to(Vector2.UP), 0.0, 0.02, "the idle pointer stays ignored"
	)
	_point_at(_ship.global_position + Vector2(0, 150))
	await physics_frames(2)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.DOWN), 0.0, 0.02)


func test_the_right_stick_aims_and_fires_by_being_pushed() -> void:
	_ship.use_input_override = false
	var shots := record(_ship.fired)
	assert_false(_ship.wants_fire())
	Input.action_press(&"aim_down", 1.0)
	await physics_frames(3)
	assert_almost_eq(_ship.stick_aim().distance_to(Vector2.DOWN), 0.0, 0.01)
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.DOWN), 0.0, 0.01)
	assert_true(_ship.wants_fire(), "a deflected stick is a held trigger")
	assert_true(shots.size() >= 1)
	Input.action_release(&"aim_down")
	await physics_frames(2)
	assert_false(_ship.wants_fire())
	assert_almost_eq(_ship.aim_direction().distance_to(Vector2.DOWN), 0.0, 0.01, "it keeps the aim")


func test_a_stick_barely_touched_does_nothing() -> void:
	_ship.use_input_override = false
	Input.action_press(&"aim_right", 0.25)
	await physics_frames(2)
	assert_eq(_ship.stick_aim(), Vector2.ZERO)
	assert_false(_ship.wants_fire())


func test_the_fire_action_is_a_held_trigger() -> void:
	_ship.use_input_override = false
	Input.action_press(&"fire")
	assert_true(_ship.wants_fire())
	Input.action_release(&"fire")
	assert_false(_ship.wants_fire())


func test_firing_reports_a_muzzle_ahead_of_the_ship_and_a_unit_direction() -> void:
	var shots := record(_ship.fired)
	_ship.aim_override = _ship.global_position + Vector2(300, 0)
	assert_true(_ship.try_fire())
	assert_eq(shots.size(), 1)
	var from: Vector2 = shots[0][0]
	var direction: Vector2 = shots[0][1]
	assert_almost_eq(from.distance_to(_ship.global_position), _ship.muzzle_offset, 0.01)
	assert_almost_eq(direction.distance_to(Vector2.RIGHT), 0.0, 0.0001)


func test_the_trigger_is_held_to_the_fire_interval() -> void:
	_ship.fire_interval = 0.1
	var shots := record(_ship.fired)
	assert_true(_ship.try_fire())
	assert_false(_ship.can_fire())
	assert_false(_ship.try_fire(), "too soon")
	_ship.fire_override = true
	await physics_frames(60)
	_ship.fire_override = false
	assert_true(
		shots.size() >= 9 and shots.size() <= 11, "about ten a second, got %d" % shots.size()
	)


func test_a_dash_throws_the_ship_the_way_it_is_flying() -> void:
	_ship.input_override = Vector2.UP
	var dashes := record(_ship.dashed)
	var start := _ship.position
	assert_true(_ship.can_dash())
	assert_true(_ship.try_dash())
	assert_true(_ship.is_dashing())
	assert_eq(dashes.size(), 1)
	await physics_frames(int(_ship.dash_time * 60.0) + 2)
	assert_false(_ship.is_dashing())
	var travelled := start.y - _ship.position.y
	assert_true(travelled > _ship.dash_speed * _ship.dash_time * 0.8, "dashed only %f" % travelled)


func test_a_standing_dash_goes_where_the_ship_is_aiming() -> void:
	_ship.aim_override = _ship.global_position + Vector2(-50, 0)
	_ship.try_dash()
	await physics_frames(4)
	assert_true(_ship.velocity.x < -_ship.dash_speed * 0.9)


func test_a_dash_makes_the_ship_untouchable_and_then_wears_off() -> void:
	assert_false(_ship.is_invulnerable())
	_ship.try_dash()
	assert_true(_ship.is_invulnerable())
	await physics_frames(int(_ship.dash_invulnerability * 60.0) + 3)
	assert_false(_ship.is_invulnerable())


func test_the_dash_has_a_cooldown_and_reports_its_charge() -> void:
	_ship.dash_cooldown = 0.5
	assert_almost_eq(_ship.dash_charge(), 1.0)
	_ship.try_dash()
	assert_false(_ship.try_dash(), "not until it has recharged")
	assert_almost_eq(_ship.dash_charge(), 0.0, 0.01)
	await physics_frames(15)
	assert_true(_ship.dash_charge() > 0.3 and _ship.dash_charge() < 0.7)
	await physics_frames(18)
	assert_almost_eq(_ship.dash_charge(), 1.0)
	assert_true(_ship.try_dash())


func test_granting_invulnerability_never_shortens_a_longer_window() -> void:
	_ship.grant_invulnerability(1.0)
	_ship.grant_invulnerability(0.1)
	await physics_frames(20)
	assert_true(_ship.is_invulnerable(), "the longer window still stands")


func test_blades_are_created_spaced_evenly_and_removed_again() -> void:
	assert_eq(_ship.blade_count(), 0)
	_ship.set_blades(3)
	assert_eq(_ship.blade_count(), 3)
	var blades := _ship.blade_positions()
	assert_eq(blades.size(), 3)
	for blade in blades:
		assert_almost_eq(blade.distance_to(_ship.global_position), _ship.blade_orbit, 0.01)
	assert_almost_eq(blades[0].distance_to(blades[1]), blades[1].distance_to(blades[2]), 0.01)
	_ship.set_blades(1)
	assert_eq(_ship.blade_count(), 1)
	_ship.set_blades(0)
	assert_eq(_ship.blade_positions().size(), 0)


func test_blades_circle_the_ship() -> void:
	_ship.set_blades(1)
	var before := _ship.blade_positions()[0]
	await physics_frames(10)
	var after := _ship.blade_positions()[0]
	assert_true(before.distance_to(after) > 5.0)
	assert_almost_eq(after.distance_to(_ship.global_position), _ship.blade_orbit, 0.01)


func test_teleport_cancels_momentum_a_dash_and_a_pending_shot() -> void:
	_ship.input_override = Vector2.RIGHT
	_ship.try_fire()
	_ship.try_dash()
	await physics_frames(3)
	_ship.teleport_to(Vector2(40, 50))
	assert_eq(_ship.global_position, Vector2(40, 50))
	assert_eq(_ship.velocity, Vector2.ZERO)
	assert_false(_ship.is_dashing())
	assert_true(_ship.can_fire())


# Moves the pointer to a world point the way a mouse does: with an event. An
# event's position is in window pixels, and a headless window is not the size
# of the viewport, so the point goes through the viewport's own transform.
func _point_at(world: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = _ship.get_viewport().get_final_transform() * world
	motion.global_position = motion.position
	Input.parse_input_event(motion)
