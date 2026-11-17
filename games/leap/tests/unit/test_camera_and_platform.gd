extends GodotGoTest
## The two things whose motion is asserted as maths: the camera that follows
## the hero and the platform that carries them.

var _nodes: Array[Node] = []


func after_each() -> void:
	for node in _nodes:
		await free_node(node)
	_nodes.clear()


func _add(node: Node) -> Node:
	add_node(node)
	_nodes.append(node)
	return node


func _platform(travel: Vector2 = Vector2(128, 0), duration: float = 2.0) -> MovingPlatform:
	var platform := MovingPlatform.new(3)
	platform.travel = travel
	platform.duration = duration
	platform.position = Vector2(100, 200)
	_add(platform)
	return platform


# --- camera -----------------------------------------------------------------


func test_the_camera_aims_ahead_of_and_above_the_hero() -> void:
	assert_eq(LevelCamera.desired_position(Vector2(100, 300), 72.0, 28.0), Vector2(172, 272))
	assert_eq(LevelCamera.desired_position(Vector2(100, 300), -72.0, 28.0), Vector2(28, 272))


func test_the_bounds_become_the_cameras_limits() -> void:
	var camera := _add(LevelCamera.new()) as LevelCamera
	camera.set_bounds(Rect2(0, 0, 3200, 640))
	assert_eq(camera.limit_left, 0)
	assert_eq(camera.limit_top, 0)
	assert_eq(camera.limit_right, 3200)
	assert_eq(camera.limit_bottom, 640)
	assert_eq(camera.bounds(), Rect2(0, 0, 3200, 640))


func test_snapping_puts_the_camera_where_it_wants_to_be_at_once() -> void:
	var hero := _add(Hero.new()) as Hero
	hero.set_physics_process(false)
	hero.global_position = Vector2(900, 400)
	hero.facing = -1.0
	var camera := _add(LevelCamera.new()) as LevelCamera
	camera.target = hero
	camera.snap_to_target()
	assert_eq(camera.global_position, Vector2(900.0 - camera.look_ahead, 400.0 - camera.lift))


func test_the_camera_eases_towards_a_hero_that_has_moved() -> void:
	var hero := _add(Hero.new()) as Hero
	hero.set_physics_process(false)
	hero.global_position = Vector2(0, 0)
	var camera := _add(LevelCamera.new()) as LevelCamera
	camera.target = hero
	camera.snap_to_target()
	hero.global_position = Vector2(600, 0)
	await physics_frames(3)
	var early := camera.global_position.x
	assert_true(early > camera.look_ahead, "it has started to move")
	assert_true(early < 600.0, "but it eases, it does not jump")
	await physics_frames(90)
	assert_almost_eq(camera.global_position.x, 600.0 + camera.look_ahead, 2.0, "and it arrives")


func test_the_look_ahead_swings_round_when_the_hero_turns() -> void:
	var hero := _add(Hero.new()) as Hero
	hero.set_physics_process(false)
	var camera := _add(LevelCamera.new()) as LevelCamera
	camera.target = hero
	camera.snap_to_target()
	assert_true(camera.global_position.x > 0.0)
	hero.facing = -1.0
	await physics_frames(180)
	assert_true(camera.global_position.x < 0.0, "now it looks left")


func test_a_hit_shakes_the_camera_and_the_shake_dies_away() -> void:
	var camera := _add(LevelCamera.new()) as LevelCamera
	assert_false(camera.ignore_rotation, "the shake's roll needs rotation to be honoured")
	camera.shake.add(0.9)
	var moved := false
	for i in 10:
		await tree.physics_frame
		moved = moved or camera.offset.length() > 0.5
	assert_true(moved, "trauma should move the view")
	await physics_frames(90)
	assert_eq(camera.offset, Vector2.ZERO, "and leave it exactly where it was")
	assert_eq(camera.rotation, 0.0)


func test_a_camera_with_no_target_stays_put() -> void:
	var camera := _add(LevelCamera.new()) as LevelCamera
	camera.global_position = Vector2(50, 60)
	camera.snap_to_target()
	await physics_frames(5)
	assert_eq(camera.global_position, Vector2(50, 60))


# --- moving platform --------------------------------------------------------


func test_a_platform_builds_its_own_one_way_collision() -> void:
	var platform := _platform()
	assert_eq(platform.collision_layer, 1, "layer 1 = world")
	assert_true(platform.sync_to_physics, "this is what carries the hero")
	var shape := platform.get_child(0) as CollisionShape2D
	assert_true(shape.one_way_collision)
	assert_eq((shape.shape as RectangleShape2D).size.x, 96.0, "three cells wide")


func test_the_path_starts_at_the_origin_and_ends_at_the_travel() -> void:
	var platform := _platform(Vector2(128, 0), 2.0)
	assert_eq(platform.position_at(0.0), Vector2(100, 200))
	assert_eq(platform.position_at(2.0), Vector2(228, 200))
	assert_eq(platform.position_at(1.0), Vector2(164, 200), "half way at half time")


func test_the_path_returns_and_repeats() -> void:
	var platform := _platform(Vector2(128, 0), 2.0)
	assert_eq(platform.position_at(4.0), Vector2(100, 200), "back at the start after a full cycle")
	assert_almost_eq(platform.position_at(3.0).x, platform.position_at(1.0).x, 0.001)
	assert_almost_eq(platform.position_at(5.3).x, platform.position_at(1.3).x, 0.001)


func test_the_path_eases_in_and_out() -> void:
	var platform := _platform(Vector2(100, 0), 2.0)
	var first_tenth := platform.position_at(0.2).x - 100.0
	assert_true(first_tenth < 10.0, "slower than linear at the ends, moved %f" % first_tenth)
	assert_true(first_tenth > 0.0)


func test_a_lift_moves_vertically() -> void:
	var platform := _platform(Vector2(0, -160), 2.0)
	assert_eq(platform.position_at(2.0), Vector2(100, 40))
	assert_eq(platform.position_at(1.0).x, 100.0)


func test_a_phase_offset_starts_the_platform_part_way_round() -> void:
	var platform := MovingPlatform.new(2)
	platform.travel = Vector2(100, 0)
	platform.duration = 2.0
	platform.phase = 0.5
	platform.position = Vector2(0, 0)
	_add(platform)
	await physics_frames(2)
	assert_true(
		platform.position.x > 90.0, "half a cycle in is the far end, at %f" % platform.position.x
	)


func test_reset_origin_restarts_the_cycle_from_a_new_place() -> void:
	var platform := _platform(Vector2(128, 0), 2.0)
	platform.reset_origin(Vector2(500, 50))
	assert_eq(platform.position_at(0.0), Vector2(500, 50))
	assert_eq(platform.position_at(2.0), Vector2(628, 50))


func test_the_platform_follows_its_path_in_the_scene() -> void:
	var platform := _platform(Vector2(128, 0), 1.0)
	await physics_frames(30)
	assert_almost_eq(platform.position.x, platform.position_at(0.5).x, 4.0)


func test_a_platform_carries_a_hero_standing_on_it() -> void:
	var platform := _platform(Vector2(160, 0), 1.5)
	var hero := _add(Hero.new()) as Hero
	hero.use_input_override = true
	hero.effects_enabled = false
	hero.teleport_to(Vector2(148, 150))
	await physics_frames(30)
	assert_true(hero.is_on_floor(), "standing on the platform")
	var offset := hero.global_position.x - platform.global_position.x
	await physics_frames(40)
	assert_true(platform.global_position.x > 150.0, "the platform has moved on")
	assert_almost_eq(
		hero.global_position.x - platform.global_position.x,
		offset,
		6.0,
		"and the hero went with it"
	)
