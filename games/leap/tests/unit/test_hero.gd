extends GodotGoTest
## The platformer controller on a real physics floor: the run, the jump, the
## wall slide and wall jump, the dash, and the state each one puts the hero in.

var _hero: Hero
var _bodies: Array[Node] = []


func before_each() -> void:
	_hero = Hero.new()
	_hero.use_input_override = true
	_hero.effects_enabled = false
	add_node(_hero)


func after_each() -> void:
	for body in _bodies:
		await free_node(body)
	_bodies.clear()
	await free_node(_hero)


## Puts the hero on a floor whose top is y = 0 and lets it come to rest.
func _settle() -> void:
	_bodies.append(add_floor_2d())
	_hero.teleport_to(Vector2(0, -20))
	await physics_frames(20)


## A tall wall whose near face is at [param face_x], standing to the right of
## that line when [param to_the_right] is set and to the left of it otherwise.
func _add_wall(face_x: float, to_the_right: bool = true) -> void:
	var wall := StaticBody2D.new()
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(40.0, 4000.0)
	shape.shape = box
	wall.add_child(shape)
	wall.position = Vector2(face_x + (20.0 if to_the_right else -20.0), -1000.0)
	add_node(wall)
	_bodies.append(wall)


## Puts the hero in mid-air, touching a wall on its right, pressing into it.
func _cling() -> void:
	_add_wall(100.0)
	_hero.teleport_to(Vector2(100.0 - Hero.BODY_SIZE.x * 0.5 - 1.0, -600.0))
	_hero.input_override = 1.0
	await physics_frames(12)


## Highest point (smallest y) the hero's centre reaches over [param frames].
func _apex(frames: int) -> float:
	var highest := _hero.global_position.y
	for i in frames:
		await tree.physics_frame
		highest = minf(highest, _hero.global_position.y)
	return highest


func test_a_new_hero_is_complete_and_on_the_right_layers() -> void:
	assert_eq(_hero.collision_layer, 2, "layer 2 = player")
	assert_eq(_hero.collision_mask, 1 | 32, "collides with the world and the level's bounds")
	var shapes := _hero.find_children("*", "CollisionShape2D", true, false)
	assert_eq(shapes.size(), 1)
	var box := (shapes[0] as CollisionShape2D).shape as RectangleShape2D
	assert_eq(box.size, Hero.BODY_SIZE)
	assert_eq(_hero.find_children("*", "Sprite2D", true, false).size(), 1)


func test_direction_follows_the_override() -> void:
	_hero.input_override = -1.0
	assert_almost_eq(_hero.direction(), -1.0)
	_hero.input_override = 1.0
	assert_almost_eq(_hero.direction(), 1.0)


func test_teleport_clears_momentum_and_restores_the_dash() -> void:
	_hero.velocity = Vector2(300, -400)
	_hero.dash_available = false
	_hero.teleport_to(Vector2(64, 64))
	assert_eq(_hero.global_position, Vector2(64, 64))
	assert_eq(_hero.velocity, Vector2.ZERO)
	assert_true(_hero.dash_available)
	assert_eq(_hero.state(), Hero.STATE_AIRBORNE)


func test_falls_and_comes_to_rest_on_the_floor() -> void:
	await _settle()
	assert_true(_hero.is_on_floor())
	assert_almost_eq(_hero.velocity.y, 0.0, 1.0)
	assert_eq(_hero.state(), Hero.STATE_GROUNDED)
	assert_almost_eq(_hero.feet_y(), 0.0, 0.5, "the soles are on the floor")
	assert_eq(_hero.frame_name(), &"idle")


func test_landing_reports_the_fall_speed() -> void:
	_bodies.append(add_floor_2d())
	_hero.teleport_to(Vector2(0, -300))
	var lands := record(_hero.landed)
	for i in 240:
		await tree.physics_frame
		if not lands.is_empty():
			break
	assert_eq(lands.size(), 1, "landed fires once on touchdown")
	assert_true(
		lands[0][0] > 100.0, "falling 300 px should exceed 100 px/s, got %s" % str(lands[0][0])
	)


func test_falling_never_exceeds_the_fall_limit() -> void:
	_hero.teleport_to(Vector2(0, -4000))
	_hero.max_fall_speed = 300.0
	await physics_frames(90)
	assert_almost_eq(_hero.velocity.y, 300.0, 0.5)
	assert_eq(_hero.frame_name(), &"fall")


func test_jump_leaves_the_ground_and_announces_itself() -> void:
	await _settle()
	var jumps := record(_hero.jumped)
	_hero.request_jump()
	await physics_frames(2)
	assert_eq(jumps.size(), 1)
	assert_true(_hero.velocity.y < 0.0, "negative Y is upward")
	assert_false(_hero.is_on_floor())
	assert_eq(_hero.state(), Hero.STATE_AIRBORNE)
	assert_eq(_hero.frame_name(), &"jump")


func test_a_held_jump_rises_as_high_as_the_validator_says() -> void:
	await _settle()
	var start := _hero.global_position.y
	_hero.request_jump()
	var rise := start - (await _apex(60))
	var promised := LevelValidator.jump_rise(_hero.tuning())
	assert_true(rise >= promised, "the hero rose %f px; the proof promises %f" % [rise, promised])
	assert_true(rise - promised < 12.0, "and the proof is not far short: %f px" % (rise - promised))
	assert_true(rise >= 3.0 * LevelBuilder.TILE, "a jump clears three tiles, got %f px" % rise)


func test_letting_go_early_makes_a_short_hop() -> void:
	await _settle()
	var start := _hero.global_position.y
	_hero.request_jump(false)
	var hop := start - (await _apex(60))
	assert_true(hop > 8.0, "a tap still leaves the ground, got %f px" % hop)
	assert_true(hop < LevelBuilder.TILE, "and stays under a tile, got %f px" % hop)


func test_releasing_mid_rise_cuts_the_jump_short() -> void:
	await _settle()
	var start := _hero.global_position.y
	_hero.request_jump()
	await physics_frames(6)
	_hero.release_jump()
	var cut := start - (await _apex(60))
	var full := LevelValidator.jump_rise(_hero.tuning())
	assert_true(cut < full - 20.0, "released at six frames: %f px of a possible %f" % [cut, full])
	assert_true(cut > LevelBuilder.TILE, "but higher than a tap")


func test_a_jump_request_in_mid_air_is_ignored_once_the_coyote_window_closes() -> void:
	_bodies.append(add_floor_2d())
	_hero.teleport_to(Vector2(0, -400))
	await physics_frames(30)
	var jumps := record(_hero.jumped)
	_hero.request_jump()
	await physics_frames(2)
	assert_eq(jumps.size(), 0, "no ground and no coyote time means no jump")


func test_coyote_time_allows_a_jump_just_after_leaving_a_ledge() -> void:
	await _settle()
	assert_true(_hero.is_on_floor())
	# Lift the hero off the floor, as if it had run off a ledge.
	_hero.global_position.y -= 60.0
	await physics_frames(2)
	assert_false(_hero.is_on_floor())
	var jumps := record(_hero.jumped)
	_hero.request_jump()
	await physics_frames(2)
	assert_eq(jumps.size(), 1, "still inside the coyote window")


func test_a_jump_pressed_just_before_landing_is_remembered() -> void:
	_bodies.append(add_floor_2d())
	_hero.teleport_to(Vector2(0, -34))
	var jumps := record(_hero.jumped)
	_hero.jump_buffer = 0.3
	_hero.coyote_time = 0.0
	_hero.request_jump()
	await physics_frames(20)
	assert_eq(jumps.size(), 1, "the press was buffered until touchdown")


func test_running_accelerates_to_top_speed_and_no_further() -> void:
	await _settle()
	_hero.input_override = 1.0
	await physics_frames(2)
	assert_true(_hero.velocity.x > 0.0)
	assert_true(_hero.velocity.x < _hero.speed, "speed builds, it is not instant")
	await physics_frames(40)
	assert_almost_eq(_hero.velocity.x, _hero.speed, 0.5)
	assert_eq(_hero.facing, 1.0)
	assert_true(_hero.frame_name() in [&"run_a", &"run_b"])


func test_friction_stops_the_hero_when_nothing_is_held() -> void:
	await _settle()
	_hero.input_override = -1.0
	await physics_frames(30)
	assert_eq(_hero.facing, -1.0)
	_hero.input_override = 0.0
	await physics_frames(30)
	assert_almost_eq(_hero.velocity.x, 0.0, 0.5)
	assert_eq(_hero.facing, -1.0, "stopping does not turn the hero round")


func test_steering_is_weaker_in_the_air() -> void:
	await _settle()
	_hero.input_override = 1.0
	await physics_frames(3)
	var ground_gain := _hero.velocity.x
	_hero.input_override = 0.0
	_hero.teleport_to(Vector2(0, -2000))
	_hero.input_override = 1.0
	await physics_frames(3)
	assert_true(_hero.velocity.x > 0.0)
	assert_true(_hero.velocity.x < ground_gain, "the same three frames gain less in the air")


func test_pressing_into_a_wall_while_falling_is_a_slow_slide() -> void:
	await _cling()
	await physics_frames(40)
	assert_eq(_hero.state(), Hero.STATE_WALL_SLIDE)
	assert_almost_eq(_hero.velocity.y, _hero.wall_slide_speed, 0.5)
	assert_eq(_hero.frame_name(), &"wall")


func test_letting_go_of_the_wall_ends_the_slide() -> void:
	await _cling()
	await physics_frames(20)
	assert_eq(_hero.state(), Hero.STATE_WALL_SLIDE)
	_hero.input_override = 0.0
	await physics_frames(30)
	assert_eq(_hero.state(), Hero.STATE_AIRBORNE)
	assert_true(_hero.velocity.y > _hero.wall_slide_speed, "it is falling freely again")


func test_a_wall_jump_kicks_up_and_away() -> void:
	await _cling()
	var kicks := record(_hero.wall_jumped)
	_hero.request_jump()
	await physics_frames(2)
	assert_eq(kicks.size(), 1)
	assert_eq(kicks[0][0], -1.0, "away from a wall on the right is left")
	assert_true(_hero.velocity.y < 0.0)
	assert_true(_hero.velocity.x < 0.0)
	assert_eq(_hero.facing, -1.0)


func test_steering_is_ignored_for_a_moment_after_a_wall_jump() -> void:
	await _cling()
	_hero.request_jump()
	await physics_frames(2)
	# Still holding towards the wall: the kick must carry the hero away anyway.
	await physics_frames(6)
	assert_almost_eq(_hero.velocity.x, -_hero.wall_jump_push, 0.5)


func test_one_wall_alone_cannot_be_climbed() -> void:
	await _cling()
	await physics_frames(10)
	var kicked_from := _hero.global_position.y
	_hero.request_jump()
	# Keep holding towards the wall, which is the only way back to it.
	var back_at := INF
	for i in 180:
		await tree.physics_frame
		if i > 20 and _hero.state() == Hero.STATE_WALL_SLIDE:
			back_at = _hero.global_position.y
			break
	assert_true(back_at != INF, "the hero should drift back to the wall")
	assert_true(
		back_at > kicked_from,
		(
			"came back at %f, kicked off at %f: higher means a wall can be climbed"
			% [back_at, kicked_from]
		)
	)


func test_two_facing_walls_three_tiles_apart_can_be_climbed() -> void:
	# The chimney the climbing levels are built from.
	var climbed := await _climb_chimney(3)
	assert_true(climbed > 6.0 * LevelBuilder.TILE, "climbed %f px in four seconds" % climbed)


func test_a_chimney_four_tiles_wide_can_still_be_climbed() -> void:
	# Hollow Climb's last chimney is this wide.
	var climbed := await _climb_chimney(4)
	assert_true(climbed > 5.0 * LevelBuilder.TILE, "climbed %f px in four seconds" % climbed)


## Stands two walls [param tiles_apart] apart and climbs between them with a
## bot that does what a player does: fly at a wall and kick off it the moment
## it is touched. Returns the height gained in four seconds, in pixels.
func _climb_chimney(tiles_apart: int) -> float:
	var gap := float(tiles_apart * LevelBuilder.TILE)
	_add_wall(gap * 0.5)
	_add_wall(-gap * 0.5, false)
	var reach := gap * 0.5 - Hero.BODY_SIZE.x * 0.5
	_hero.teleport_to(Vector2(reach - 1.0, -600.0))
	_hero.input_override = 1.0
	await physics_frames(4)
	var start := _hero.global_position.y
	var kicks := record(_hero.wall_jumped)
	for i in 240:
		await tree.physics_frame
		var x := _hero.global_position.x
		if absf(x) >= reach - 1.5 and signf(x) == _hero.input_override:
			_hero.request_jump()
			_hero.input_override = -signf(x)
	assert_true(kicks.size() >= 4, "kicked %d times in four seconds" % kicks.size())
	return start - _hero.global_position.y


func test_a_wall_jump_needs_a_wall() -> void:
	_hero.teleport_to(Vector2(0, -3000))
	await physics_frames(20)
	var kicks := record(_hero.wall_jumped)
	_hero.request_jump()
	await physics_frames(3)
	assert_eq(kicks.size(), 0)


func test_a_dash_flies_level_for_its_whole_distance() -> void:
	_hero.teleport_to(Vector2(0, -3000))
	await physics_frames(10)
	_hero.input_override = 1.0
	var dashes := record(_hero.dashed)
	var start := _hero.global_position
	_hero.request_dash()
	await physics_frames(2)
	assert_eq(_hero.state(), Hero.STATE_DASH)
	assert_eq(_hero.frame_name(), &"dash")
	assert_eq(dashes.size(), 1)
	assert_eq(dashes[0][0], 1.0)
	var frames := int(ceil(_hero.dash_time * 60.0))
	await physics_frames(frames)
	assert_ne(_hero.state(), Hero.STATE_DASH, "the dash has ended")
	var travelled := _hero.global_position.x - start.x
	assert_true(
		travelled >= _hero.dash_speed * _hero.dash_time - 6.0,
		"dashed %f px of %f" % [travelled, _hero.dash_speed * _hero.dash_time]
	)
	assert_true(
		_hero.global_position.y - start.y < 6.0, "gravity is off for the length of the dash"
	)
	assert_almost_eq(_hero.velocity.x, _hero.speed, 30.0, "it flows out into a run")


func test_the_dash_is_spent_until_the_hero_lands() -> void:
	_bodies.append(add_floor_2d())
	_hero.teleport_to(Vector2(0, -260))
	await physics_frames(2)
	_hero.request_dash()
	await physics_frames(2)
	assert_false(_hero.dash_available)
	await physics_frames(14)
	var dashes := record(_hero.dashed)
	_hero.request_dash()
	await physics_frames(2)
	assert_eq(dashes.size(), 0, "one dash per time in the air")
	await physics_frames(60)
	assert_true(_hero.is_on_floor())
	assert_true(_hero.dash_available, "landing hands it back")


func test_a_refill_gives_the_dash_back_in_mid_air() -> void:
	_hero.teleport_to(Vector2(0, -3000))
	await physics_frames(2)
	_hero.request_dash()
	await physics_frames(30)
	assert_false(_hero.dash_available)
	_hero.refill_dash()
	var dashes := record(_hero.dashed)
	_hero.request_dash()
	await physics_frames(2)
	assert_eq(dashes.size(), 1)


func test_the_dash_goes_the_way_the_hero_faces_when_nothing_is_held() -> void:
	await _settle()
	_hero.input_override = -1.0
	await physics_frames(10)
	_hero.input_override = 0.0
	await physics_frames(20)
	var dashes := record(_hero.dashed)
	_hero.request_dash()
	await physics_frames(2)
	assert_eq(dashes.size(), 1, "a dash works from the ground too")
	assert_eq(dashes[0][0], -1.0)


func test_a_wall_ends_a_dash_early() -> void:
	_add_wall(60.0)
	_hero.teleport_to(Vector2(0, -3000))
	await physics_frames(2)
	_hero.input_override = 1.0
	_hero.request_dash()
	await physics_frames(8)
	assert_ne(_hero.state(), Hero.STATE_DASH)
	assert_true(_hero.global_position.x <= 60.0 - Hero.BODY_SIZE.x * 0.5 + 0.5)


func test_a_bounce_throws_the_hero_up_and_refills_the_dash() -> void:
	await _settle()
	_hero.dash_available = false
	var bounces := record(_hero.bounced)
	_hero.bounce(600.0)
	assert_eq(bounces.size(), 1)
	assert_true(_hero.dash_available)
	await physics_frames(2)
	assert_true(_hero.velocity.y < -500.0)
	# Letting go of jump must not cut a bounce short.
	_hero.release_jump()
	await physics_frames(2)
	assert_true(_hero.velocity.y < -480.0, "a spring's height is fixed")


func test_held_input_ignores_the_jump_button_for_a_moment() -> void:
	await _settle()
	_hero.use_input_override = false
	_hero.hold_input(0.2)
	var jumps := record(_hero.jumped)
	Input.action_press(Hero.ACTION_JUMP)
	await physics_frames(3)
	Input.action_release(Hero.ACTION_JUMP)
	assert_eq(jumps.size(), 0, "the press that chose the level is not the level's first jump")
	await physics_frames(14)
	Input.action_press(Hero.ACTION_JUMP)
	await physics_frames(3)
	Input.action_release(Hero.ACTION_JUMP)
	assert_eq(jumps.size(), 1, "once the hold has run out the button works")


func test_invulnerability_runs_out() -> void:
	assert_false(_hero.is_invulnerable())
	_hero.set_invulnerable(0.1)
	assert_true(_hero.is_invulnerable())
	await physics_frames(12)
	assert_false(_hero.is_invulnerable())


func test_the_tuning_names_everything_the_validator_reads() -> void:
	var tuning := _hero.tuning()
	for key: String in [
		"speed",
		"jump_speed",
		"jump_cut",
		"gravity",
		"fall_gravity_scale",
		"max_fall_speed",
		"wall_jump_speed",
		"wall_jump_push",
		"dash_speed",
		"dash_time",
		"width",
		"height"
	]:
		assert_true(tuning.has(key), "tuning is missing %s" % key)
	assert_eq(tuning["speed"], _hero.speed)
	_hero.jump_speed = 123.0
	assert_eq(_hero.tuning()["jump_speed"], 123.0, "read live, not cached")


func test_the_frame_names_match_the_sheet() -> void:
	assert_eq(Hero.FRAMES.size(), 7)
	assert_eq(Hero.TEXTURE.get_width() % Hero.FRAMES.size(), 0, "the sheet divides evenly")
