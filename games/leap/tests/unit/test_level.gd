extends GodotGoTest
## A whole level in the tree: built from a map, wired to the session, with the
## feedback each event gives. The map here is a test fixture; the shipped
## levels are covered by test_main.gd and test_level_validator.gd.

const MAP := """
:name Fixture
:theme frost
:gold 10
:silver 20

........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
........................................
..........G.............................
.....................D..................
@.o.o.c...^...w..k...D.h..S..d..C....F..
################################.#######
################################.#######
"""

var _level: Level


func before_each() -> void:
	Game.reset()
	_level = Level.new(LevelData.parse(MAP, "fixture"))
	add_node(_level)
	await tree.physics_frame


func after_each() -> void:
	await free_node(_level)
	Game.reset()


func _first(key: String) -> Node:
	return _level.built[key][0]


func _pickup(kind: Pickup.Kind) -> Pickup:
	return _level.pickups_of(kind)[0]


func test_the_level_builds_from_its_map_and_starts_a_round() -> void:
	assert_true(Game.is_playing())
	assert_eq(Game.level_id, "fixture")
	assert_eq(Game.goal, 2, "every coin counts toward the objective")
	assert_eq(Game.gem_total, 1)
	assert_eq(Game.time_limit, 0.0, "no countdown")
	assert_almost_eq(Game.gold_time, 10.0)
	assert_eq(_level.data.name, "Fixture")


func test_the_hero_starts_at_the_maps_spawn_point() -> void:
	assert_eq(_level.spawn_point, Vector2(16, 15 * 32 + 16))
	assert_eq(_level.respawn_point, _level.spawn_point)
	assert_true(_level.hero.global_position.distance_to(_level.spawn_point) < 4.0)


func test_the_theme_dresses_the_backdrop_and_the_ground() -> void:
	var palette := LevelThemes.palette("frost")
	assert_eq(_level.backdrop.layer_tint("Far"), palette["far"])
	assert_eq((_level.built["tiles"] as TileLayer).ground_color, palette["ground"])


func test_the_camera_follows_the_hero_inside_the_levels_bounds() -> void:
	assert_eq(_level.bounds(), Rect2(0, 0, 40 * 32, 18 * 32))
	assert_eq(_level.camera.bounds(), _level.bounds())
	assert_eq(_level.camera.target, _level.hero)
	assert_true(_level.camera.is_current())


func test_the_ends_of_the_map_are_walls() -> void:
	var walls := _level.find_children("EdgeWall*", "StaticBody2D", true, false)
	assert_eq(walls.size(), 2)
	for wall: StaticBody2D in walls:
		assert_eq(wall.collision_layer, Hero.LAYER_BOUNDS, "layer 6 = bounds")
	_level.hero.use_input_override = true
	_level.hero.input_override = -1.0
	await physics_frames(60)
	assert_true(_level.hero.global_position.x >= 9.0, "the left edge stopped the hero")
	assert_true(_level.hero.is_on_floor(), "and it did not walk off the world")


func test_the_invisible_wall_cannot_be_slid_down_or_kicked_off() -> void:
	var hero := _level.hero
	hero.use_input_override = true
	hero.teleport_to(Vector2(Hero.BODY_SIZE.x * 0.5 + 1.0, 200.0))
	hero.input_override = -1.0
	var kicks := record(hero.wall_jumped)
	await physics_frames(20)
	assert_eq(hero.state(), Hero.STATE_AIRBORNE, "pressed against the edge, still just falling")
	hero.request_jump()
	await physics_frames(3)
	assert_eq(kicks.size(), 0, "there is nothing there to kick")


func test_a_coin_scores_bursts_and_sounds() -> void:
	_pickup(Pickup.Kind.COIN).fire()
	assert_eq(Game.progress, 1)
	assert_eq(Game.score, Game.POINTS_PER_COIN)
	assert_eq(_level.sounds.play_count(&"coin"), 1)
	assert_eq(_level.pickups_of(Pickup.Kind.COIN).size(), 1, "one coin left")


func test_a_gem_a_key_and_a_heart_each_reach_the_session() -> void:
	_pickup(Pickup.Kind.GEM).fire()
	assert_eq(Game.gems_found, [0] as Array[int])
	assert_eq(_level.sounds.play_count(&"gem"), 1)
	_pickup(Pickup.Kind.KEY).fire()
	assert_eq(Game.keys, 1)
	assert_eq(_level.sounds.play_count(&"key"), 1)
	_pickup(Pickup.Kind.HEART).fire()
	assert_eq(Game.hearts, Game.START_HEARTS + 1)
	assert_eq(_level.sounds.play_count(&"heart"), 1)


func test_spikes_cost_a_heart_and_send_the_hero_back() -> void:
	_level.hero.global_position = Vector2(300, 400)
	var respawns := record(_level.hero_respawned)
	(_first("hazards") as Hazard).fire()
	assert_eq(Game.hearts, Game.START_HEARTS - 1)
	assert_eq(Game.deaths, 1)
	assert_eq(_level.hero.global_position, _level.spawn_point)
	assert_true(_level.hero.is_invulnerable(), "a moment of grace after the respawn")
	assert_eq(respawns.size(), 1)
	assert_eq(_level.sounds.play_count(&"hurt"), 1)
	assert_true(_level.camera.shake.trauma > 0.3, "the hit shakes the camera")


func test_a_blinking_hero_is_not_hit_twice() -> void:
	var spikes := _first("hazards") as Hazard
	spikes.fire()
	spikes.fire()
	assert_eq(Game.hearts, Game.START_HEARTS - 1, "still inside the grace window")
	assert_false(_level.hurt_hero())
	assert_true(_level.hurt_hero(true), "but a pit is not something to blink through")
	assert_eq(Game.hearts, Game.START_HEARTS - 2)


func test_falling_out_of_the_level_costs_a_heart() -> void:
	_level.hero.global_position = Vector2(200, _level.kill_y + 10.0)
	await physics_frames(2)
	assert_eq(Game.hearts, Game.START_HEARTS - 1)
	assert_true(_level.hero.global_position.distance_to(_level.spawn_point) < 8.0)


func test_a_checkpoint_becomes_the_respawn_point() -> void:
	var checkpoint := _first("checkpoints") as Checkpoint
	checkpoint.fire()
	assert_eq(Game.checkpoint, 0)
	assert_eq(_level.respawn_point, checkpoint.position)
	assert_eq(_level.sounds.play_count(&"checkpoint"), 1)
	_level.hurt_hero()
	assert_eq(_level.hero.global_position, checkpoint.position, "back at the flag, not the start")


func test_the_last_heart_loses_the_level_and_freezes_the_hero() -> void:
	for i in Game.START_HEARTS:
		_level.hurt_hero(true)
	assert_eq(Game.state, Session.State.LOST)
	assert_false(_level.hero.is_physics_processing())
	assert_false(_level.hero.visible)
	assert_eq(_level.sounds.play_count(&"lose"), 1)
	assert_false(_level.hurt_hero(true), "a lost level takes no more hits")


func test_landing_on_an_enemy_squashes_it_and_bounces_the_hero() -> void:
	var grub := _first("enemies") as Enemy
	_level.hero.global_position = grub.global_position + Vector2(0, -24)
	_level.hero.velocity = Vector2(0, 220)
	assert_true(_level.resolve_enemy_contact(grub))
	assert_false(grub.is_alive())
	assert_eq(_level.hero.velocity.y, -Level.STOMP_BOUNCE)
	assert_eq(Game.score, Game.POINTS_PER_STOMP)
	assert_eq(Game.hearts, Game.START_HEARTS, "a stomp costs nothing")
	assert_eq(_level.sounds.play_count(&"stomp"), 1)
	assert_false(_level.resolve_enemy_contact(grub), "a squashed grub does nothing more")


func test_walking_into_an_enemy_costs_a_heart() -> void:
	var grub := _first("enemies") as Enemy
	_level.hero.global_position = grub.global_position + Vector2(-20, 0)
	_level.hero.velocity = Vector2(200, 0)
	assert_false(_level.resolve_enemy_contact(grub))
	assert_true(grub.is_alive())
	assert_eq(Game.hearts, Game.START_HEARTS - 1)


func test_a_door_stays_shut_without_a_key_and_takes_one_to_open() -> void:
	var door := _first("doors") as Door
	door.touch()
	assert_false(door.is_open(), "locked")
	assert_eq(_level.sounds.play_count(&"door"), 0)
	Game.collect_key()
	door.touch()
	assert_true(door.is_open())
	assert_eq(Game.keys, 0, "the key is spent")
	assert_eq(_level.sounds.play_count(&"door"), 1)


func test_springs_crystals_and_crumbling_blocks_are_heard() -> void:
	(_first("springs") as Spring).launch(_level.hero)
	assert_eq(_level.sounds.play_count(&"spring"), 1)
	_level.hero.dash_available = false
	(_first("crystals") as DashCrystal).offer(_level.hero)
	assert_eq(_level.sounds.play_count(&"crystal"), 1)
	var block := _first("crumbles") as CrumbleBlock
	block.set_physics_process(false)
	block.step_on()
	block.advance(block.crumble_delay + 0.01)
	block.advance(0.0)
	assert_eq(_level.sounds.play_count(&"crumble"), 1)


func test_the_heros_own_moves_are_heard() -> void:
	_level.hero.jumped.emit()
	_level.hero.wall_jumped.emit(1.0)
	_level.hero.dashed.emit(1.0)
	assert_eq(_level.sounds.play_count(&"jump"), 1)
	assert_eq(_level.sounds.play_count(&"wall_jump"), 1)
	assert_eq(_level.sounds.play_count(&"dash"), 1)
	_level.hero.landed.emit(50.0)
	assert_eq(_level.sounds.play_count(&"land"), 0, "a gentle landing is silent")
	_level.hero.landed.emit(_level.hero.hard_landing_speed + 1.0)
	assert_eq(_level.sounds.play_count(&"land"), 1)


func test_the_flag_wins_the_level_with_no_coins() -> void:
	var wins := record(Game.won)
	_level.goal().fire()
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.progress, 0, "the flag is never gated on coins")
	assert_eq(wins.size(), 1)
	assert_false(_level.hero.is_physics_processing(), "the hero is held where it is")
	assert_eq(_level.sounds.play_count(&"win"), 1)


func test_a_finished_level_ignores_what_happens_next() -> void:
	_level.goal().fire()
	var score := Game.score
	_pickup(Pickup.Kind.COIN).fire()
	(_first("hazards") as Hazard).fire()
	assert_eq(Game.score, score)
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_eq(Game.state, Session.State.WON)


func test_running_right_collects_the_coins_through_physics() -> void:
	_level.hero.use_input_override = true
	_level.hero.input_override = 1.0
	for i in 90:
		await tree.physics_frame
		if Game.progress >= 2:
			break
	assert_eq(Game.progress, 2, "both coins lie on the path")
	assert_true(_level.sounds.play_count(&"coin") >= 1)


func test_running_on_reaches_the_checkpoint_and_then_the_spikes() -> void:
	_level.hero.use_input_override = true
	_level.hero.input_override = 1.0
	for i in 240:
		await tree.physics_frame
		if Game.hearts < Game.START_HEARTS:
			break
	assert_eq(Game.checkpoint, 0, "the flag was passed on the way")
	assert_eq(Game.hearts, Game.START_HEARTS - 1, "and the spikes beyond it were not jumped")
	var checkpoint := _first("checkpoints") as Checkpoint
	assert_true(
		_level.hero.global_position.distance_to(checkpoint.position) < 40.0,
		"respawned at the checkpoint"
	)
