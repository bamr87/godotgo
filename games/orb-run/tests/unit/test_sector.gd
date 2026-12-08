extends GodotGoTest
## Whole rounds in the real main scene: a sector built from its text, the gated
## exit, the two acts, the hazard, checkpoints, losing, pausing, turrets with
## pooled shots, saved results and moving between sectors.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const TURRET_ROOM := "res://tests/fixtures/turret_room.txt"
const TEST_SLOT := "orb_run_test_sector"
## Game time runs this many times faster than real time in these tests. Each
## physics step is still a sixtieth of a second (see GodotGoTest.fast_forward),
## so the controller is the one a player gets; only the waiting is shorter.
const SPEED := 4

var _sector: Sector


func before_each() -> void:
	fast_forward(SPEED)
	ProgressStore.slot_name = TEST_SLOT
	SaveSystem.erase(TEST_SLOT)
	Game.reset()
	Game.sector_index = 0
	_sector = add_scene(MAIN_SCENE) as Sector
	await tree.physics_frame


func after_each() -> void:
	tree.paused = false
	Game.set_process(true)
	_stop_running()
	await free_node(_sector)
	if is_instance_valid(tree.current_scene):
		var current := tree.current_scene
		tree.current_scene = null
		await free_node(current)
	Game.reset()
	Game.sector_index = -1
	SaveSystem.erase(TEST_SLOT)
	ProgressStore.slot_name = ProgressStore.DEFAULT_SLOT


## Replaces the catalog sector with a fixture file.
func _load_fixture(path: String) -> void:
	await free_node(_sector)
	Game.reset()
	_sector = MAIN_SCENE.instantiate() as Sector
	_sector.sector_path = path
	add_node(_sector)
	await tree.physics_frame


func _collect_all() -> void:
	for orb in _sector.get_orbs():
		orb.collect()


func _stand_on_gate() -> void:
	_sector.player.teleport(_sector.built.gate.global_position + Vector3(0, 0.1, 0), 0.0)
	await physics_frames(3)


func test_the_round_starts_from_the_sector_text() -> void:
	var def := SectorCatalog.load_def(0)
	assert_true(Game.is_playing())
	assert_eq(Game.goal, def.orbs.size())
	assert_eq(_sector.get_orbs().size(), def.orbs.size())
	assert_almost_eq(Game.time_limit, def.time_limit)
	assert_eq(Game.hazard_height, def.hazard_start)
	assert_eq(_sector.hud.title_text(), "Sector 1 - %s" % def.name)
	assert_eq(_sector.hud.orbs_text(), "Orbs 0 / %d" % def.orbs.size())
	assert_eq(_sector.hud.banner_text(), def.name.to_upper())
	assert_eq(_sector.hud.intro_text(), def.intro, "the sector's briefing is shown under its name")
	assert_true(_sector.hud.hint_text().contains("Dash"), "and the controls, for a few seconds")
	assert_false(_sector.built.gate.active)
	assert_eq(_sector.hazard_plane_height(), def.hazard_start)


func test_the_player_starts_on_the_spawn_facing_the_way_the_sector_says() -> void:
	var def := _sector.def
	assert_true(_sector.player.global_position.distance_to(_sector.built.spawn_position) < 0.3)
	assert_almost_eq(_sector.player.rotation.y, SectorBuilder.yaw_for(def.facing))
	assert_eq(Game.checkpoint_height, def.top_y(def.spawn))


func test_the_scene_is_drawn_with_both_material_maker_exports() -> void:
	var stone := _sector.look.stone
	var metal := _sector.look.metal
	assert_true(stone.albedo_texture.resource_path.ends_with("starter_pbr_albedo.png"))
	assert_true(metal.albedo_texture.resource_path.ends_with("metal_albedo.png"))
	var sides := _sector.built.slabs[0].get_child(1) as MeshInstance3D
	assert_eq(sides.material_override, stone)


func test_the_gate_stays_shut_until_every_orb_is_collected() -> void:
	var orbs := _sector.get_orbs()
	for i in orbs.size() - 1:
		orbs[i].collect()
	assert_false(_sector.built.gate.active)
	assert_eq(Game.phase, Game.Phase.HEIST)
	await _stand_on_gate()
	assert_eq(Game.state, Session.State.PLAYING, "standing in a shut gate wins nothing")


func test_the_last_orb_opens_the_gate_and_starts_the_escape() -> void:
	_collect_all()
	assert_true(Game.objective_complete())
	assert_true(_sector.built.gate.active, "the gate opens on the session's objective")
	assert_eq(Game.phase, Game.Phase.ESCAPE)
	assert_true(_sector.hud.message_text().contains("SECTOR CRITICAL"))
	assert_eq(_sector.hud.banner_text(), "SECTOR CRITICAL")
	assert_eq(_sector.sounds.play_count(&"alarm"), 1)
	assert_eq(_sector.sounds.play_count(&"gate_open"), 1)
	assert_eq(_sector.sounds.play_count(&"pickup"), 1, "four at once sound like one")
	await tree.create_timer(Sector.ALARM_FADE + 0.2).timeout
	assert_almost_eq(_sector.alarm_level(), 1.0, 0.001, "the lighting has gone to alarm")
	assert_almost_eq(_sector.look.panel.get_shader_parameter(&"alarm"), 1.0, 0.001)


func test_the_hazard_rises_during_the_escape_and_the_plane_follows_it() -> void:
	var start := Game.hazard_height
	_collect_all()
	Game.tick(Game.hazard_delay + 4.0)
	assert_almost_eq(Game.hazard_height, start + Game.hazard_speed * 4.0, 0.001)
	assert_almost_eq(_sector.hazard_plane_height(), Game.hazard_height, 0.001)


func test_reaching_the_open_gate_wins_and_saves_the_result() -> void:
	var won := record(Game.won)
	_collect_all()
	await _stand_on_gate()
	assert_eq(Game.state, Session.State.WON)
	assert_eq(won.size(), 1)
	assert_true(_sector.hud.is_panel_open())
	assert_eq(_sector.hud.panel_title(), "SECTOR CLEAR")
	assert_true(_sector.hud.panel_body().contains("Gold medal"))
	assert_true(_sector.hud.panel_body().contains("NEW BEST"))
	assert_eq(_sector.hud.panel_buttons()[0], "Next sector")
	assert_false(_sector.player.control_enabled, "the round is over: the menu has the input")
	assert_eq(_sector.sounds.play_count(&"win"), 1)
	var saved := ProgressStore.new()
	assert_true(saved.is_complete(0))
	assert_eq(saved.medal_for(0), Game.Medal.GOLD)
	assert_almost_eq(saved.best_time_left(0), Game.time_left, 0.001)
	assert_true(saved.is_unlocked(1))


func test_the_clock_running_out_loses_the_round() -> void:
	Game.tick(Game.time_limit + 1.0)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(_sector.hud.panel_title(), "SECTOR LOST")
	assert_eq(_sector.hud.panel_body(), "The clock ran out.")
	assert_eq(_sector.sounds.play_count(&"lose"), 1)
	assert_false(ProgressStore.new().is_complete(0), "a loss saves nothing")


func test_falling_into_the_hazard_costs_time_and_returns_to_the_spawn() -> void:
	var before := Game.time_left
	_sector.player.global_position = Vector3(-30, Game.hazard_height - 1.0, -30)
	await physics_frames(3)
	assert_eq(Game.hits, 1)
	assert_true(Game.time_left <= before - Game.FALL_PENALTY + 0.2)
	assert_true(Game.is_playing())
	assert_true(_sector.player.global_position.distance_to(_sector.built.spawn_position) < 0.5)
	assert_eq(_sector.sounds.play_count(&"hit"), 1)
	assert_eq(_sector.hud.banner_text(), "-%d s" % int(Game.FALL_PENALTY))
	assert_true(_sector.player.shake.is_active())


func test_a_touched_checkpoint_is_where_the_next_fall_returns_to() -> void:
	var checkpoint := _sector.built.checkpoints[0]
	assert_eq(_sector.respawn_point(), _sector.built.spawn_position)
	_sector.player.teleport(checkpoint.respawn_position(), 0.0)
	await physics_frames(4)
	assert_eq(Game.checkpoint_index, checkpoint.index)
	assert_true(checkpoint.is_lit())
	assert_eq(_sector.sounds.play_count(&"checkpoint"), 1)
	assert_eq(_sector.respawn_point(), checkpoint.respawn_position())
	_sector.player.global_position = Vector3(-30, Game.hazard_height - 1.0, -30)
	await physics_frames(3)
	assert_true(_sector.player.global_position.distance_to(checkpoint.respawn_position()) < 0.5)


func test_caught_by_the_hazard_above_the_checkpoint_the_round_is_lost() -> void:
	var lost := record(Game.lost)
	_collect_all()
	# Raise the hazard past the spawn floor, which is the checkpoint in force.
	Game.hazard_height = _sector.def.top_y(_sector.def.spawn) + 1.0
	_sector.player.teleport(_sector.built.spawn_position, 0.0)
	await physics_frames(3)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost[0][0], Game.REASON_ENGULFED)
	assert_true(_sector.hud.panel_body().contains("no checkpoint left above it"))


func test_the_landing_sound_needs_a_real_fall() -> void:
	_sector.player.landed.emit(_sector.land_sound_min_fall_speed - 0.5)
	assert_eq(_sector.sounds.play_count(&"land"), 0)
	_sector.player.landed.emit(_sector.land_sound_min_fall_speed + 0.5)
	assert_eq(_sector.sounds.play_count(&"land"), 1)


func test_pausing_stops_the_tree_and_the_clock_and_resuming_restarts_both() -> void:
	_sector.toggle_pause()
	assert_eq(Game.state, Session.State.PAUSED)
	assert_true(tree.paused)
	assert_eq(_sector.hud.panel_title(), "PAUSED")
	assert_false(_sector.player.control_enabled)
	var before := Game.time_left
	Game.tick(5.0)
	assert_eq(Game.time_left, before, "a paused clock does not run")
	assert_true(_sector.hud.press_panel_button("Resume"))
	assert_eq(Game.state, Session.State.PLAYING)
	assert_false(tree.paused)
	assert_false(_sector.hud.is_panel_open())
	assert_true(_sector.player.control_enabled)


func test_the_sector_list_shows_progress_and_refuses_what_is_locked() -> void:
	_sector.show_sector_list()
	var rows := _sector.hud.panel_buttons()
	assert_eq(rows.size(), SectorCatalog.count())
	assert_true(rows[0].begins_with("1  "))
	assert_true(rows[1].ends_with("locked"))
	assert_false(_sector.play_sector(1), "sector 2 is locked until sector 1 is done")
	assert_eq(Game.sector_index, 0)
	assert_false(_sector.play_next())
	assert_false(_sector.play_sector(99))


func test_finishing_a_sector_unlocks_the_next_one() -> void:
	_collect_all()
	await _stand_on_gate()
	assert_true(_sector.play_next())
	assert_eq(Game.sector_index, 1)
	assert_eq(Game.state, Session.State.READY, "outside a running scene only the reset happens")


func test_restart_outside_the_current_scene_only_resets_the_session() -> void:
	Game.collect_orb()
	_sector.restart()
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.progress, 0)
	assert_true(is_instance_valid(_sector))


func test_with_no_sector_chosen_it_boots_the_first_one_not_yet_beaten() -> void:
	var store := ProgressStore.new()
	store.record(0, 30.0, Game.Medal.SILVER)
	await free_node(_sector)
	Game.reset()
	Game.sector_index = -1
	_sector = add_scene(MAIN_SCENE) as Sector
	await tree.physics_frame
	assert_eq(Game.sector_index, 1)
	assert_eq(_sector.def.name, SectorCatalog.load_def(1).name)


func test_every_shipped_sector_boots_and_wires_up() -> void:
	for index in SectorCatalog.count():
		await free_node(_sector)
		Game.reset()
		Game.sector_index = index
		# Sectors past the first are locked in a fresh save; the scene builds
		# whichever one it is told to, and the lock is the menu's business.
		_sector = add_scene(MAIN_SCENE) as Sector
		await physics_frames(2)
		var def := SectorCatalog.load_def(index)
		assert_true(Game.is_playing(), "sector %d started" % (index + 1))
		assert_eq(Game.goal, def.orbs.size())
		assert_eq(_sector.built.turrets.size(), def.turrets.size())
		assert_eq(_sector.built.movers.size(), def.movers.size())
		for turret in _sector.built.turrets:
			assert_eq(turret.target, _sector.player)


## Boots catalog sector [param index] and stands the player on [param cell]
## facing [param facing], with forward held.
func _run_from(index: int, cell: Vector2i, facing: Vector2i, sprint: bool = false) -> void:
	await free_node(_sector)
	Game.reset()
	Game.sector_index = index
	_sector = add_scene(MAIN_SCENE) as Sector
	await physics_frames(2)
	var at := _sector.def.cell_center(cell) + Vector3(0.0, 0.1, 0.0)
	_sector.player.teleport(at, SectorBuilder.yaw_for(facing))
	Input.action_press(Player.ACTION_FORWARD)
	if sprint:
		Input.action_press(Player.ACTION_SPRINT)


func _stop_running() -> void:
	for action in [Player.ACTION_FORWARD, Player.ACTION_SPRINT, Player.ACTION_JUMP]:
		Input.action_release(action)


## Waits until the player is standing at about [param height], or gives up.
func _lands_at(height: float, frames: int = 420) -> bool:
	for i in frames:
		await tree.physics_frame
		var player := _sector.player
		if player.is_on_floor() and absf(player.global_position.y - height) < 0.2:
			return true
	return false


func test_relay_yards_pad_throws_the_player_onto_the_tower() -> void:
	# The escape route of the first sector: the pad on the centre block, held
	# forward, ends on the tower four levels up.
	await _run_from(0, Vector2i(7, 5), Vector2i(0, -1))
	var landed := await _lands_at(7.0)
	_stop_running()
	assert_true(landed, "ended at %s" % _sector.player.global_position)
	assert_eq(Game.hits, 0)


func test_pump_works_strips_carry_a_jump_to_the_island() -> void:
	await _run_from(1, Vector2i(2, 9), Vector2i(1, 0))
	var player := _sector.player
	var jumped := false
	var landed := false
	for i in 300:
		await tree.physics_frame
		Input.action_release(Player.ACTION_JUMP)
		if not jumped and player.is_on_floor() and player.global_position.x >= 9.4:
			Input.action_press(Player.ACTION_JUMP)
			jumped = true
		elif jumped and player.is_on_floor() and player.global_position.x > 19.5:
			landed = true
			break
	_stop_running()
	assert_true(landed, "ended at %s" % player.global_position)
	assert_almost_eq(player.global_position.y, 2.0, 0.15, "on the island, not in the coolant")
	assert_eq(_sector.def.cell_at(player.global_position).y, 9)
	assert_eq(Game.hits, 0)


func test_reactor_spires_express_pads_reach_the_upper_ring() -> void:
	# Two big pads in a line: the first throws the player onto a pillar, the
	# pillar's own pad throws them on up to the west run, eleven levels above
	# the water. Forward is the only button held.
	await _run_from(4, Vector2i(1, 13), Vector2i(0, -1))
	var landed := await _lands_at(11.0)
	_stop_running()
	assert_true(landed, "ended at %s" % _sector.player.global_position)
	assert_eq(Game.hits, 0)
	assert_true(_sector.sounds.play_count(&"pad") >= 2, "both pads fired")


func test_no_turret_can_see_the_spawn_of_a_shipped_sector() -> void:
	# Being fired on while the briefing is still on screen is not a lesson. The
	# spawn is either out of range or behind something.
	for index in SectorCatalog.count():
		await free_node(_sector)
		Game.reset()
		Game.sector_index = index
		_sector = add_scene(MAIN_SCENE) as Sector
		await physics_frames(3)
		for turret in _sector.built.turrets:
			assert_false(
				turret.can_see_target(),
				"sector %d: the turret at %s sees the spawn" % [index + 1, turret.position]
			)
			assert_eq(turret.state(), Turret.STATE_IDLE)


func test_a_result_from_a_fixture_sector_is_never_saved() -> void:
	await _load_fixture(TURRET_ROOM)
	assert_eq(_sector.hud.title_text(), "Turret Room")
	_collect_all()
	await _stand_on_gate()
	assert_eq(Game.state, Session.State.WON)
	assert_false(SaveSystem.has_slot(TEST_SLOT), "only catalog sectors are recorded")
	assert_false(_sector.hud.panel_buttons().has("Next sector"))


func test_a_turret_fires_pooled_shots_and_a_shot_that_lands_costs_time() -> void:
	await _load_fixture(TURRET_ROOM)
	var turret := _sector.built.turrets[0]
	var pool := _sector.shot_pool
	assert_eq(pool.created(), pool.initial_size)
	var fired := record(turret.fired)
	for i in 240:
		await tree.physics_frame
		if Game.hits > 0:
			break
	assert_true(fired.size() >= 1, "the turret saw the player and fired")
	assert_eq(Game.hits, 1, "the player stood still, so the shot found them")
	assert_true(Game.time_left < Game.time_limit - Game.HIT_PENALTY + 0.1)
	assert_eq(_sector.sounds.play_count(&"turret_fire"), fired.size())
	assert_true(_sector.sounds.play_count(&"turret_lock") >= 1)
	await physics_frames(3)
	assert_eq(_sector.shots().size(), 0, "a return to the checkpoint clears the shots in flight")
	assert_eq(pool.in_use(), 0)


func test_minutes_of_turret_fire_never_allocate_past_the_pool_cap() -> void:
	await _load_fixture(TURRET_ROOM)
	var turret := _sector.built.turrets[0]
	var pool := _sector.shot_pool
	turret.lock_time = 0.02
	turret.cooldown = 0.02
	# Shots too slow to cross the room in their lifetime: nothing lands, so
	# every one of them stays in flight until its time runs out.
	turret.shot_speed = 1.5
	for i in 300:
		await tree.physics_frame
		assert_true(pool.in_use() <= pool.max_size)
	assert_eq(Game.hits, 0)
	assert_true(pool.created() <= pool.max_size, "created %d" % pool.created())
	assert_true(pool.created() > pool.initial_size, "it really was firing fast enough to grow")


func test_a_turret_under_the_hazard_is_switched_off() -> void:
	await _load_fixture(TURRET_ROOM)
	var turret := _sector.built.turrets[0]
	assert_true(turret.is_alive())
	_collect_all()
	Game.hazard_height = turret.global_position.y + 0.5
	Game.hazard_changed.emit(Game.hazard_height)
	assert_false(turret.is_alive())


func test_low_time_ticks_once_a_second() -> void:
	# The session also ticks itself every frame in real time. Stop that, so the
	# only seconds that pass are the ones this test steps by hand.
	Game.set_process(false)
	Game.tick(Game.time_limit - 9.5)
	await tree.process_frame
	await tree.process_frame
	assert_eq(_sector.sounds.play_count(&"tick"), 1)
	Game.tick(0.2)
	await tree.process_frame
	await tree.process_frame
	assert_eq(_sector.sounds.play_count(&"tick"), 1, "same second, no second tick")
	# Past the sound bank's own retrigger limit, which is wall-clock time, so
	# the wait is taken at normal speed.
	fast_forward(1)
	await tree.create_timer(_sector.sounds.min_interval + 0.05).timeout
	Game.tick(1.0)
	await tree.process_frame
	await tree.process_frame
	assert_eq(_sector.sounds.play_count(&"tick"), 2)
