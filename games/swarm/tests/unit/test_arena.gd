extends GodotGoTest
## The real main scene: the title, seeded waves, three pools under load, kills
## through physics, shards and levels, every special enemy's consequence, the
## bosses, and whole rounds played by a bot to a win and to a loss.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const SLOT := "swarm_test_arena"

var _arena: Arena


func before_each() -> void:
	Game.reset()
	SaveSystem.erase(SLOT)
	Arena.skip_title_once = false
	_arena = MAIN_SCENE.instantiate() as Arena
	_arena.score_slot = SLOT
	add_node(_arena)
	await tree.physics_frame


func after_each() -> void:
	fast_forward(1)
	Input.action_release(&"fire")
	await free_node(_arena)
	if is_instance_valid(tree.current_scene):
		var current := tree.current_scene
		tree.current_scene = null
		await free_node(current)
	tree.paused = false
	Arena.skip_title_once = false
	Game.reset()
	SaveSystem.erase(SLOT)


func test_the_scene_starts_the_session_and_holds_it_behind_the_title() -> void:
	assert_eq(Game.state, Session.State.PAUSED, "started, then paused: smoke sees the start line")
	assert_eq(Game.goal, _arena.waves_to_survive)
	assert_eq(Game.wave, 0)
	assert_true(_arena.title_showing())
	assert_true(_arena.screens.title_visible())
	assert_false(_arena.ship.visible, "the ship waits behind the title")
	assert_true(tree.paused)
	assert_eq(_arena.enemies().size(), 0, "nothing spawns behind the title")


func test_begin_dismisses_the_title_and_opens_wave_one() -> void:
	assert_true(_arena.begin())
	assert_false(_arena.begin(), "there is only one title to dismiss")
	assert_true(Game.is_playing())
	assert_false(tree.paused)
	assert_false(_arena.screens.title_visible())
	assert_true(_arena.ship.visible)
	assert_eq(Game.wave, 1)
	assert_eq(Game.enemies_left, _arena.planner.count_for(1))
	assert_eq(_arena.hud.wave_text(), "WAVE 1 / %d" % _arena.waves_to_survive)
	assert_eq(_arena.hud.announcement_text(), "WAVE 1")


func test_a_fire_press_on_the_title_starts_the_round() -> void:
	var press := InputEventAction.new()
	press.action = &"fire"
	press.pressed = true
	Input.parse_input_event(press)
	await physics_frames(2)
	assert_false(_arena.title_showing())
	assert_true(Game.is_playing())
	var release := InputEventAction.new()
	release.action = &"fire"
	release.pressed = false
	Input.parse_input_event(release)


func test_the_playfield_is_the_arena_inside_its_walls() -> void:
	var inset := _arena.wall_thickness
	assert_eq(_arena.playfield, Rect2(Vector2.ZERO, _arena.arena_size).grow(-inset))
	var walls := _arena.get_node(^"World/Walls")
	assert_eq(walls.get_child_count(), 4)
	for wall in walls.get_children():
		assert_eq((wall as StaticBody2D).collision_layer, 1, "layer 1 = world")
	assert_eq(_arena.ship.position, _arena.playfield.get_center())


func test_the_first_squad_is_exactly_what_the_seed_says() -> void:
	_arena.begin()
	var plan := WavePlanner.new(_arena.wave_seed, _arena.playfield.grow(-40.0)).plan(1)
	var kinds: Array[StringName] = plan["kinds"]
	var positions: PackedVector2Array = plan["positions"]
	var spawned := _arena.enemies()
	assert_eq(spawned.size() + _arena.queued_spawns(), kinds.size())
	assert_true(spawned.size() > 0, "the first squad arrives at once")
	for i in spawned.size():
		var enemy := spawned[i] as Enemy
		assert_eq(enemy.stats.kind, kinds[i], "enemy %d is the wrong kind" % i)
		var expected := Arena.safe_spawn_point(
			positions[i], _arena.playfield.get_center(), _arena.playfield, Arena.SAFE_SPAWN_RADIUS
		)
		assert_eq(enemy.position, expected, "enemy %d spawned off plan" % i)
		assert_true(_arena.playfield.grow(1.0).has_point(enemy.position))


func test_later_squads_arrive_on_their_delay() -> void:
	await _begin_empty()
	Game.wave = 8
	assert_true(_arena.start_next_wave())
	var total := Game.enemies_left
	var first := _arena.enemies().size()
	assert_true(_arena.queued_spawns() > 0, "wave 9 is more than one squad")
	assert_eq(first + _arena.queued_spawns(), total)
	fast_forward(8)
	for i in 600:
		await tree.physics_frame
		if _arena.queued_spawns() == 0:
			break
	assert_eq(_arena.queued_spawns(), 0)


func test_a_planned_spawn_far_from_the_ship_is_left_alone() -> void:
	var area := Rect2(0, 0, 1000, 600)
	var planned := Vector2(900, 100)
	assert_eq(Arena.safe_spawn_point(planned, Vector2(200, 300), area, 170.0), planned)


func test_a_planned_spawn_on_top_of_the_ship_is_moved_away() -> void:
	var area := Rect2(0, 0, 1000, 600)
	var ship_at := Vector2(200, 300)
	var moved := Arena.safe_spawn_point(Vector2(210, 310), ship_at, area, 170.0)
	assert_true(moved.distance_to(ship_at) >= 170.0)
	assert_true(area.has_point(moved))
	var centred := Arena.safe_spawn_point(Vector2(500, 300), Vector2(500, 300), area, 170.0)
	assert_true(centred.distance_to(Vector2(500, 300)) >= 169.9, "even dead centre")


func test_firing_takes_a_bullet_from_the_pool_and_the_wall_gives_it_back() -> void:
	await _begin_empty()
	var ship := _arena.ship
	ship.aim_override = ship.global_position + Vector2(0, -200)
	assert_eq(_arena.bullets().size(), 0)
	assert_true(ship.try_fire())
	assert_eq(_arena.bullets().size(), 1)
	assert_eq(_arena.bullet_pool.in_use(), 1)
	for i in 180:
		await tree.physics_frame
		if _arena.bullets().is_empty():
			break
	assert_eq(_arena.bullets().size(), 0, "the edge ended the shot")
	assert_eq(_arena.bullet_pool.in_use(), 0, "and the pool has it back")
	assert_eq(_arena.sounds.play_count(&"shoot"), 1)


func test_a_split_shot_and_a_tail_gun_fire_the_whole_fan() -> void:
	await _begin_empty()
	for id: StringName in [Upgrades.SPLIT, Upgrades.SPLIT, Upgrades.REAR]:
		Game.loadout.add(id)
	_arena.ship.try_fire()
	assert_eq(_arena.bullets().size(), 4, "three forwards and one behind")
	var behind := 0
	for node in _arena.bullets():
		if (node as Bullet).direction().dot(_arena.ship.aim_direction()) < 0.0:
			behind += 1
	assert_eq(behind, 1)


func test_a_sustained_burst_never_allocates_and_never_exceeds_the_cap() -> void:
	await _begin_empty()
	var ship := _arena.ship
	for id: StringName in [Upgrades.SPLIT, Upgrades.SPLIT, Upgrades.SPLIT, Upgrades.REAR]:
		Game.loadout.add(id)
	ship.aim_override = ship.global_position + Vector2(-300, -200)
	var before := _arena.bullet_pool.created()
	assert_eq(before, _arena.bullet_pool.initial_size)
	ship.fire_override = true
	var most := 0
	for i in 150:
		await tree.physics_frame
		most = maxi(most, _arena.bullets().size())
	assert_true(most > 10, "a five-bullet build should fill the air")
	assert_eq(_arena.bullet_pool.created(), before, "2.5 seconds of fire, no new instances")
	# Now a build no pool could keep up with: the cap has to hold.
	ship.fire_interval = 0.01
	for i in 180:
		await tree.physics_frame
		most = maxi(most, _arena.bullets().size())
	ship.fire_override = false
	assert_true(most <= _arena.bullet_pool.max_size, "%d bullets in the air" % most)
	assert_true(_arena.bullet_pool.created() <= _arena.bullet_pool.max_size)


func test_a_bullet_kills_a_drone_through_physics_and_the_session_banks_it() -> void:
	await _begin_empty()
	var ship := _arena.ship
	var enemy := _arena.spawn_enemy(&"drone", ship.position + Vector2(220, 0))
	await _until_solid(enemy)
	ship.fire_override = true
	for i in 240:
		await tree.physics_frame
		if is_instance_valid(enemy):
			ship.aim_override = enemy.global_position
		if not is_instance_valid(enemy) or not enemy.is_alive():
			break
	ship.fire_override = false
	assert_eq(Game.kills, 1, "the bullets found the drone")
	# The drone was the whole wave, so it paid its own value and the wave bonus.
	assert_eq(Game.score, _arena.stats_for(&"drone").score_value + Game.POINTS_PER_WAVE * Game.wave)
	assert_eq(Game.enemies_left, 0, "the wave counter followed the field")
	assert_true(_arena.sounds.play_count(&"kill") >= 1)
	assert_true(_arena.shake.trauma > 0.0, "a kill should be felt")
	await physics_frames(3)
	assert_eq(_arena.bullets().size(), _arena.bullet_pool.in_use())


func test_a_kill_drops_shards_and_flying_over_them_banks_the_experience() -> void:
	await _begin_empty()
	var enemy := _arena.spawn_enemy(&"brute", _arena.ship.position + Vector2(260, 0))
	await _until_solid(enemy)
	var worth := enemy.stats.xp_value
	enemy.kill()
	var on_floor := 0
	for node in _arena.shards():
		on_floor += (node as Shard).value
	assert_eq(on_floor, worth, "the shards add up to what the kind is worth")
	assert_true(_arena.shards().size() <= Arena.MAX_SHARDS_PER_KILL)
	assert_eq(Game.xp, 0, "nothing is banked until it is picked up")
	# The wave is clear, so the sweep pulls every shard in.
	for i in 240:
		await tree.physics_frame
		if _arena.shards().is_empty():
			break
	assert_eq(_arena.shards().size(), 0)
	assert_eq(Game.xp, worth)
	assert_eq(_arena.shard_pool.in_use(), 0)
	assert_true(_arena.sounds.play_count(&"xp") >= 1)


func test_a_full_shard_pool_banks_the_experience_instead_of_losing_it() -> void:
	await _begin_empty()
	while _arena.shard_pool.acquire() != null:
		pass
	_arena.drop_shards(Vector2(300, 300), 3)
	assert_eq(Game.xp, 3)


func test_a_level_pauses_the_tree_and_choosing_a_card_updates_the_ship() -> void:
	await _begin_empty()
	Game.add_xp(Game.xp_needed(1))
	assert_true(Game.is_playing(), "earned mid-step, dealt on the next frame")
	for i in 10:
		await tree.process_frame
		if Game.is_choosing():
			break
	assert_eq(Game.state, Session.State.PAUSED, "the session's own tick dealt the cards")
	assert_true(tree.paused, "the fight stops while the cards are up")
	assert_true(_arena.cards.is_open())
	assert_eq(_arena.cards.card_count(), 3)
	assert_false(_arena.toggle_pause(), "the pause menu cannot steal the choice")
	_arena.cards.arm_now()
	assert_true(_arena.cards.choose(0))
	assert_true(Game.is_playing())
	assert_false(tree.paused)
	assert_eq(Game.loadout.total(), 1)
	var ship := _arena.ship
	assert_almost_eq(ship.fire_interval, Game.loadout.fire_interval())
	assert_almost_eq(ship.speed, Game.loadout.move_speed())
	assert_almost_eq(ship.dash_cooldown, Game.loadout.dash_cooldown())
	assert_eq(ship.blade_count(), Game.loadout.blades())
	assert_eq(_arena.hud.upgrade_icons(), Game.loadout.owned().size())
	assert_eq(_arena.sounds.play_count(&"level"), 1)
	assert_eq(_arena.sounds.play_count(&"pick"), 1)


func test_the_world_really_stops_while_the_cards_are_up() -> void:
	await _begin_empty()
	var enemy := _arena.spawn_enemy(&"drone", _arena.ship.position + Vector2(300, 0))
	await _until_solid(enemy)
	Game.add_xp(Game.xp_needed(1))
	Game.deal_pending()
	var before := enemy.position
	await physics_frames(20)
	assert_eq(enemy.position, before, "a paused drone does not creep up on the ship")
	_arena.cards.arm_now()
	_arena.cards.choose(0)
	await physics_frames(20)
	assert_ne(enemy.position, before)


func test_the_pause_menu_pauses_and_resumes() -> void:
	await _begin_empty()
	assert_true(_arena.toggle_pause())
	assert_eq(Game.state, Session.State.PAUSED)
	assert_true(tree.paused)
	assert_true(_arena.screens.pause_visible())
	assert_true(_arena.toggle_pause())
	assert_true(Game.is_playing())
	assert_false(tree.paused)
	assert_false(_arena.screens.pause_visible())


func test_a_melee_hit_costs_hull_then_the_ship_is_briefly_untouchable() -> void:
	await _begin_empty()
	assert_true(_arena.hurt_ship(1))
	assert_eq(Game.hull, Game.BASE_HULL - 1)
	assert_true(_arena.ship.is_invulnerable())
	assert_false(_arena.hurt_ship(1), "no second hit inside the window")
	assert_eq(Game.hull, Game.BASE_HULL - 1)
	assert_eq(_arena.sounds.play_count(&"hurt"), 1)
	assert_true(_arena.shake.trauma >= 0.5)


func test_a_dashing_ship_cannot_be_hurt() -> void:
	await _begin_empty()
	_arena.ship.try_dash()
	assert_false(_arena.hurt_ship(1))
	assert_eq(Game.hull, Game.BASE_HULL)
	assert_eq(_arena.sounds.play_count(&"dash"), 1)


func test_a_spitters_bullet_comes_from_the_pool_and_costs_hull_on_arrival() -> void:
	await _begin_empty()
	var ship := _arena.ship
	var bullet := _arena.fire_enemy_bullet(ship.position + Vector2(120, 0), Vector2.LEFT, 400.0)
	assert_not_null(bullet)
	assert_eq(_arena.enemy_bullets().size(), 1)
	assert_eq(_arena.enemy_bullet_pool.in_use(), 1)
	for i in 120:
		await tree.physics_frame
		if _arena.enemy_bullets().is_empty():
			break
	assert_eq(Game.hull, Game.BASE_HULL - 1, "the bullet reached the ship")
	assert_eq(_arena.enemy_bullet_pool.in_use(), 0, "and went back to its pool")


func test_a_spitter_on_the_field_actually_shoots() -> void:
	await _begin_empty()
	Game.hull_locked = true
	var spitter := _arena.spawn_enemy(&"spitter", _arena.ship.position + Vector2(240, 0))
	assert_not_null(spitter)
	var fired := 0
	for i in 300:
		await tree.physics_frame
		fired = maxi(fired, _arena.enemy_bullets().size())
		if fired > 0:
			break
	assert_true(fired > 0, "three seconds and no shot")
	assert_true(_arena.sounds.play_count(&"spit") >= 1)


func test_the_enemy_bullet_pool_has_a_hard_ceiling() -> void:
	await _begin_empty()
	var cap := _arena.enemy_bullet_pool.max_size
	var accepted := 0
	for i in cap + 40:
		var direction := Vector2.RIGHT.rotated(float(i) * 0.37)
		if _arena.fire_enemy_bullet(Vector2(800, 500) + direction * 200.0, direction, 1.0) != null:
			accepted += 1
	assert_eq(accepted, cap, "a pattern can only ever be this dense")
	assert_eq(_arena.enemy_bullets().size(), cap)


func test_a_dead_splitter_leaves_mites_and_the_wave_knows_about_them() -> void:
	await _begin_empty()
	var splitter := _arena.spawn_enemy(&"splitter", _arena.ship.position + Vector2(300, 0))
	await _until_solid(splitter)
	var brood := splitter.stats.split_count
	splitter.kill()
	assert_eq(Game.enemies_left, brood, "counted before they arrive, so the wave cannot clear")
	assert_true(Game.wave_in_progress())
	await physics_frames(3)
	var mites := 0
	for node in _arena.enemies():
		var enemy := node as Enemy
		if enemy.is_alive() and enemy.stats.kind == &"mite":
			mites += 1
	assert_eq(mites, brood)
	assert_eq(Game.progress, 0, "the wave is still being fought")


func test_a_bomber_takes_its_neighbours_with_it() -> void:
	await _begin_empty()
	Game.hull_locked = true
	var at := _arena.ship.position + Vector2(400, 0)
	var bomber := _arena.spawn_enemy(&"bomber", at)
	var near := _arena.spawn_enemy(&"drone", at + Vector2(50, 0))
	var far := _arena.spawn_enemy(&"drone", at + Vector2(0, 320))
	await _until_solid(far)
	bomber.kill()
	await physics_frames(3)
	assert_false(near.is_alive(), "inside the blast")
	assert_true(far.is_alive(), "outside it")
	assert_true(_arena.sounds.play_count(&"boom") >= 1)


func test_a_bomb_going_off_beside_the_ship_costs_hull() -> void:
	await _begin_empty()
	_arena.explode(_arena.ship.position + Vector2(40, 0), 96.0, 6, 2)
	assert_eq(Game.hull, Game.BASE_HULL - 2)
	_arena.ship.grant_invulnerability(0.0)
	await physics_frames(60)
	_arena.explode(_arena.ship.position + Vector2(400, 0), 96.0, 6, 2)
	assert_eq(Game.hull, Game.BASE_HULL - 2, "out of reach")


func test_explosive_rounds_hurt_what_stands_next_to_the_target() -> void:
	await _begin_empty()
	Game.loadout.add(Upgrades.BLAST)
	var at := _arena.ship.position + Vector2(300, 0)
	var struck := _arena.spawn_enemy(&"brute", at)
	var beside := _arena.spawn_enemy(&"brute", at + Vector2(0, 46))
	await _until_solid(beside)
	var full := struck.stats.max_health
	_arena.explode(at, Game.loadout.blast_radius(), Game.loadout.blast_damage(), 0, struck)
	assert_eq(struck.health, full, "the target has already had the bullet")
	assert_eq(beside.health, full - Game.loadout.blast_damage())


func test_orbit_blades_cut_what_they_sweep_through_once_per_pass() -> void:
	await _begin_empty()
	Game.hull_locked = true
	Game.loadout.add(Upgrades.BLADES)
	_arena.ship.set_blades(1)
	var ship := _arena.ship
	var brute := _arena.spawn_enemy(&"brute", ship.position + Vector2(ship.blade_orbit, 0))
	await _until_solid(brute)
	var full := brute.stats.max_health
	for i in 200:
		await tree.physics_frame
		if brute.health < full:
			break
	assert_eq(brute.health, full - Game.loadout.blade_damage(), "one sweep, one cut")
	assert_true(brute.blade_immunity > 0.0)


func test_the_nova_pulses_on_its_interval_and_hits_what_is_in_reach() -> void:
	await _begin_empty()
	Game.hull_locked = true
	Game.loadout.add(Upgrades.NOVA)
	var ship := _arena.ship
	var near := _arena.spawn_enemy(&"brute", ship.position + Vector2(0, -90))
	var far := _arena.spawn_enemy(&"brute", ship.position + Vector2(500, 300))
	await _until_solid(far)
	var full := near.stats.max_health
	fast_forward(6)
	for i in 400:
		await tree.physics_frame
		if near.health < full:
			break
	assert_eq(near.health, full - Game.loadout.nova_damage())
	assert_eq(far.health, full)
	assert_true(_arena.sounds.play_count(&"nova") >= 1)


func test_the_fifth_wave_brings_the_brood_mother_and_her_health_bar() -> void:
	await _begin_empty()
	Game.wave = 4
	assert_true(_arena.start_next_wave())
	assert_eq(Game.wave, 5)
	var boss := _arena.boss()
	assert_not_null(boss)
	assert_eq(boss.stats.kind, &"brood")
	assert_true(_arena.hud.boss_visible())
	assert_eq(_arena.hud.announcement_text(), "BROOD MOTHER")
	assert_eq(_arena.enemies().size(), 1, "she arrives alone; the escort is held back")
	assert_true(_arena.queued_spawns() > 0)
	assert_eq(_arena.sounds.play_count(&"warn"), 1)


func test_a_boss_fires_from_the_pool_summons_into_the_wave_and_dies_loudly() -> void:
	await _begin_empty()
	Game.hull_locked = true
	var boss := _arena.spawn_enemy(&"brood", _arena.ship.position + Vector2(0, -360)) as Boss
	await _until_solid(boss)
	fast_forward(6)
	for i in 600:
		await tree.physics_frame
		if _arena.enemy_bullets().size() >= 10:
			break
	assert_true(_arena.enemy_bullets().size() >= 10, "a ring should be in the air")
	boss.take_damage(boss.stats.max_health / 2 + 1)
	assert_eq(boss.phase(), 2)
	assert_eq(_arena.hud.announcement_text(), "PHASE 2")
	var before := Game.enemies_left
	for i in 900:
		await tree.physics_frame
		if Game.enemies_left > before:
			break
	assert_true(Game.enemies_left > before, "her mites join the wave")
	assert_almost_eq(_arena.hud.boss_fraction(), boss.health_fraction(), 0.02)
	boss.kill()
	await physics_frames(3)
	assert_false(_arena.hud.boss_visible())
	assert_null(_arena.boss())
	assert_eq(_arena.enemy_bullets().size(), 0, "she takes her bullets with her")
	assert_true(_arena.shake.trauma > 0.3)


func test_clearing_the_field_mid_wave_still_lets_the_ladder_advance() -> void:
	_arena.begin()
	assert_true(Game.wave_in_progress())
	_arena.ship.try_fire()
	_arena.clear_field()
	await physics_frames(2)
	assert_eq(_arena.enemies().size(), 0)
	assert_eq(_arena.bullets().size(), 0)
	assert_eq(_arena.queued_spawns(), 0)
	assert_false(Game.wave_in_progress(), "removed enemies never report a death")
	assert_true(_arena.start_next_wave())
	assert_eq(Game.wave, 2)


func test_a_wave_cannot_be_started_on_top_of_another() -> void:
	_arena.begin()
	assert_false(_arena.start_next_wave())
	assert_eq(Game.wave, 1)


func test_an_unknown_kind_spawns_nothing_and_joins_no_wave() -> void:
	await _begin_empty()
	assert_null(_arena.stats_for(&"nonsense"))
	assert_eq(Game.enemies_left, 0)


func test_a_cleared_wave_is_followed_by_the_next_after_a_breather() -> void:
	await _begin_empty()
	_arena.wave_break = 0.3
	var enemy := _arena.spawn_enemy(&"mite", _arena.ship.position + Vector2(400, 0))
	await _until_solid(enemy)
	enemy.kill()
	assert_eq(Game.progress, 1)
	assert_eq(_arena.hud.announcement_text(), "WAVE CLEAR")
	for i in 90:
		await tree.physics_frame
		if Game.wave_in_progress():
			break
	assert_true(Game.wave_in_progress(), "the next wave opens by itself")
	assert_eq(Game.wave, 2)


func test_an_idle_ship_is_overrun_and_the_run_goes_on_the_board() -> void:
	var real_board := ScoreStore.new().top()
	_arena.begin()
	_arena.ship.use_input_override = true
	fast_forward(8)
	for i in 4000:
		await tree.physics_frame
		if Game.is_over():
			break
	fast_forward(1)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(Game.hull, 0)
	assert_false(_arena.ship.visible)
	assert_true(_arena.screens.end_visible())
	assert_eq(_arena.screens.end_headline(), "HULL BREACHED")
	assert_eq(_arena.screens.end_rows(), 1)
	var board := ScoreStore.new(SLOT).top()
	assert_eq(board.size(), 1, "the run was saved, in the test's own slot")
	assert_eq(board[0]["won"], false)
	assert_eq(ScoreStore.new().top(), real_board, "the player's own board was not touched")
	assert_eq(_arena.sounds.play_count(&"lose"), 1)
	await physics_frames(3)
	assert_eq(_arena.enemy_bullets().size(), 0)


func test_a_bot_climbs_all_ten_waves_and_both_bosses_to_a_win() -> void:
	_arena.begin()
	# The bot proves the ladder can be climbed end to end: waves, level-ups,
	# both bosses and their phases, and the win. It is not being tested on its
	# dodging, so the hull is locked.
	Game.hull_locked = true
	var ship := _arena.ship
	ship.use_input_override = true
	var bosses_met := {}
	var phases_seen := 0
	fast_forward(12)
	var frames := 0
	while not Game.is_over() and frames < 60 * 60 * 10:
		await tree.physics_frame
		frames += 1
		if Game.is_choosing():
			Game.choose_upgrade(0)
			continue
		var boss := _arena.boss()
		if boss != null:
			bosses_met[boss.stats.kind] = true
			phases_seen = maxi(phases_seen, boss.phase())
		var prey := _nearest_solid_enemy()
		ship.fire_override = prey != null
		if prey == null:
			ship.input_override = (_arena.playfield.get_center() - ship.position).limit_length(1.0)
			continue
		ship.aim_override = prey.global_position
		var gap := ship.position.distance_to(prey.position)
		var away := (ship.position - prey.position).normalized()
		var to_centre := (_arena.playfield.get_center() - ship.position).normalized()
		ship.input_override = away + to_centre * 0.6 if gap < 260.0 else to_centre * 0.3
	fast_forward(1)
	ship.fire_override = false
	assert_eq(
		Game.state, Session.State.WON, "stalled on wave %d after %d frames" % [Game.wave, frames]
	)
	assert_eq(Game.progress, _arena.waves_to_survive)
	assert_eq(Game.wave, 10)
	assert_true(bosses_met.has(&"brood") and bosses_met.has(&"core"), "both bosses were fought")
	assert_eq(phases_seen, 3, "the final boss reached its last phase")
	assert_true(Game.level >= 6, "only reached level %d" % Game.level)
	assert_true(Game.loadout.total() >= 5)
	assert_true(_arena.screens.end_visible())
	assert_eq(_arena.screens.end_headline(), "ARENA HELD")
	assert_eq(ScoreStore.new(SLOT).top()[0]["won"], true)
	assert_eq(_arena.sounds.play_count(&"win"), 1)
	assert_true(_arena.bullet_pool.created() <= _arena.bullet_pool.max_size)
	assert_true(_arena.enemy_bullet_pool.created() <= _arena.enemy_bullet_pool.max_size)
	assert_true(_arena.shard_pool.created() <= _arena.shard_pool.max_size)


func test_restart_resets_the_session_and_skips_the_title_next_time() -> void:
	_arena.begin()
	Game.take_damage()
	_arena.restart()
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.hull, Game.BASE_HULL)
	assert_true(Arena.skip_title_once)
	# Outside a running game there is no current scene to reload, so the test
	# stands in for the reload: the old arena goes and a new one comes up.
	await free_node(_arena)
	_arena = MAIN_SCENE.instantiate() as Arena
	_arena.score_slot = SLOT
	add_node(_arena)
	await tree.physics_frame
	assert_false(_arena.title_showing(), "a retry drops straight back in")
	assert_true(Game.is_playing())
	assert_eq(Game.wave, 1)
	assert_false(Arena.skip_title_once, "but only once")


func test_leaving_the_scene_while_paused_unpauses_the_tree() -> void:
	assert_true(tree.paused)
	await free_node(_arena)
	assert_false(tree.paused)


# Dismisses the title and removes wave one, leaving a running round with an
# empty field and the ship under the test's control.
func _begin_empty() -> void:
	_arena.begin()
	_arena.clear_field()
	_arena.ship.use_input_override = true
	# Removed enemies are only queued for deletion; wait until they are gone.
	await physics_frames(2)


func _until_solid(enemy: Enemy) -> void:
	for i in 240:
		if not is_instance_valid(enemy) or enemy.is_solid():
			return
		await tree.physics_frame


func _nearest_solid_enemy() -> Enemy:
	var nearest: Enemy = null
	var best := INF
	for node in _arena.enemies():
		var enemy := node as Enemy
		if not enemy.is_solid():
			continue
		var distance := enemy.position.distance_squared_to(_arena.ship.position)
		if distance < best:
			best = distance
			nearest = enemy
	return nearest
