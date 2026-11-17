extends GodotGoTest
## Orb Run's rules, with no scene: the two acts, the hazard, checkpoints, the
## one rule for getting hurt, the gate and the medals.


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()
	Game.sector_index = -1


func _start(orbs: int = 2, limit: float = 60.0) -> void:
	Game.hazard_start = -6.0
	Game.hazard_speed = 0.5
	Game.hazard_delay = 2.0
	Game.gold_time = 40.0
	Game.silver_time = 20.0
	Game.start(orbs, limit)


func test_a_round_begins_in_the_heist_with_the_hazard_at_rest() -> void:
	var phases := record(Game.phase_changed)
	var heights := record(Game.hazard_changed)
	_start()
	assert_true(Game.is_playing())
	assert_eq(Game.phase, Game.Phase.HEIST)
	assert_eq(Game.hazard_height, -6.0)
	assert_eq(Game.checkpoint_index, 0)
	assert_eq(Game.hits, 0)
	assert_eq(phases.size(), 1, "a HUD can draw itself from the start signals alone")
	assert_eq(heights[0][0], -6.0)


func test_start_sector_takes_its_numbers_from_the_sector() -> void:
	var def := SectorDef.from_file("res://tests/fixtures/tiny.txt")
	Game.start_sector(def, 1.0)
	assert_eq(Game.goal, 1)
	assert_eq(Game.time_limit, 30.0)
	assert_eq(Game.hazard_height, -4.0)
	assert_eq(Game.hazard_speed, 0.5)
	assert_eq(Game.hazard_delay, 1.0)
	assert_eq(Game.gold_time, 20.0)
	assert_eq(Game.silver_time, 10.0)
	assert_eq(Game.checkpoint_height, 1.0, "the spawn floor is checkpoint 0")


func test_an_orb_is_progress_and_score() -> void:
	_start(3)
	assert_true(Game.collect_orb())
	assert_eq(Game.progress, 1)
	assert_eq(Game.score, Game.POINTS_PER_ORB)
	assert_eq(Game.phase, Game.Phase.HEIST, "one of three is still the heist")


func test_an_orb_does_nothing_without_a_round() -> void:
	assert_false(Game.collect_orb())
	assert_eq(Game.progress, 0)


func test_the_last_orb_starts_the_escape_exactly_once() -> void:
	_start(2)
	var phases := record(Game.phase_changed)
	var reached := record(Game.objective_reached)
	Game.collect_orb()
	assert_eq(phases.size(), 0)
	Game.collect_orb()
	assert_eq(Game.phase, Game.Phase.ESCAPE)
	assert_eq(phases.size(), 1)
	assert_eq(phases[0][0], Game.Phase.ESCAPE)
	assert_eq(reached.size(), 1, "the framework's objective is what the gate listens for")


func test_the_hazard_does_not_move_during_the_heist() -> void:
	_start(2)
	Game.tick(10.0)
	assert_eq(Game.hazard_height, -6.0)


func test_the_hazard_waits_out_its_delay_and_then_climbs() -> void:
	_start(1)
	Game.collect_orb()
	Game.tick(1.5)
	assert_eq(Game.hazard_height, -6.0, "still inside the delay")
	Game.tick(1.5)
	assert_almost_eq(Game.hazard_height, -5.5, 0.0001, "one second of climbing at 0.5 m/s")
	Game.tick(4.0)
	assert_almost_eq(Game.hazard_height, -3.5)
	assert_almost_eq(Game.escape_elapsed, 7.0)
	assert_almost_eq(Game.hazard_gap(0.0), 3.5)


func test_the_hazard_stops_with_the_round() -> void:
	_start(1, 5.0)
	Game.collect_orb()
	Game.tick(3.0)
	var height := Game.hazard_height
	Game.tick(10.0)
	assert_eq(Game.state, Session.State.LOST, "the clock ran out")
	Game.tick(10.0)
	assert_true(Game.hazard_height <= height + 0.5 * 10.0, "bounded by the tick that ended it")
	var frozen := Game.hazard_height
	Game.tick(10.0)
	assert_eq(Game.hazard_height, frozen)


func test_the_gate_is_shut_until_every_orb_is_collected() -> void:
	_start(2)
	Game.collect_orb()
	assert_false(Game.reach_exit(), "one orb short")
	assert_true(Game.is_playing())
	Game.collect_orb()
	Game.tick(10.0)
	assert_true(Game.reach_exit())
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.score, 2 * Game.POINTS_PER_ORB + 50 * Game.POINTS_PER_SECOND_LEFT)


func test_a_course_hazard_costs_time_and_sends_the_player_back() -> void:
	_start()
	var hits := record(Game.player_hit)
	assert_eq(Game.take_hit(Game.HIT_LASER), Game.HitResult.RESPAWN)
	assert_almost_eq(Game.time_left, 60.0 - Game.HIT_PENALTY)
	assert_eq(Game.hits, 1)
	assert_eq(hits.size(), 1)
	assert_eq(hits[0][0], Game.HIT_LASER)
	assert_eq(hits[0][1], Game.HitResult.RESPAWN)


func test_touching_the_hazard_costs_less_time_than_a_laser() -> void:
	_start()
	assert_eq(Game.take_hit(Game.HIT_HAZARD), Game.HitResult.RESPAWN)
	assert_almost_eq(Game.time_left, 60.0 - Game.FALL_PENALTY)
	assert_true(Game.FALL_PENALTY < Game.HIT_PENALTY)


func test_a_second_hit_inside_the_grace_period_is_ignored() -> void:
	_start()
	Game.take_hit(Game.HIT_SHOT)
	assert_true(Game.is_invulnerable())
	assert_eq(Game.take_hit(Game.HIT_SHOT), Game.HitResult.IGNORED)
	assert_eq(Game.hits, 1)
	Game.tick(Game.GRACE_SECONDS + 0.01)
	assert_false(Game.is_invulnerable())
	assert_eq(Game.take_hit(Game.HIT_SHOCK), Game.HitResult.RESPAWN)
	assert_eq(Game.hits, 2)


func test_a_hit_does_nothing_without_a_round() -> void:
	assert_eq(Game.take_hit(Game.HIT_LASER), Game.HitResult.IGNORED)
	assert_eq(Game.hits, 0)


func test_a_penalty_that_empties_the_clock_loses_on_time() -> void:
	_start(2, 3.5)
	var lost := record(Game.lost)
	assert_eq(Game.take_hit(Game.HIT_LASER), Game.HitResult.LOST)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost[0][0], Session.REASON_TIME)


func test_the_last_checkpoint_touched_wins_during_the_heist() -> void:
	_start()
	var changes := record(Game.checkpoint_changed)
	assert_true(Game.set_checkpoint(2, 5.0))
	assert_true(Game.set_checkpoint(1, 1.0), "lower is fine while nothing is rising")
	assert_false(Game.set_checkpoint(1, 1.0), "touching the same one again changes nothing")
	assert_eq(Game.checkpoint_index, 1)
	assert_eq(Game.checkpoint_height, 1.0)
	assert_eq(changes.size(), 2)


func test_a_lower_checkpoint_is_refused_during_the_escape() -> void:
	_start(1)
	Game.set_checkpoint(1, 4.0)
	Game.collect_orb()
	assert_false(Game.set_checkpoint(2, 2.0), "never trade a safe floor for a lower one")
	assert_eq(Game.checkpoint_index, 1)
	assert_true(Game.set_checkpoint(3, 7.0), "higher is always accepted")
	assert_eq(Game.checkpoint_index, 3)


func test_a_checkpoint_does_nothing_without_a_round() -> void:
	assert_false(Game.set_checkpoint(1, 3.0))


func test_a_checkpoint_is_submerged_once_the_hazard_is_near_its_floor() -> void:
	_start(1)
	Game.set_checkpoint(1, -5.0)
	assert_false(Game.checkpoint_submerged())
	Game.collect_orb()
	Game.tick(2.0 + 2.0)
	assert_almost_eq(Game.hazard_height, -5.0)
	assert_true(Game.checkpoint_submerged())


func test_caught_by_the_hazard_with_the_checkpoint_under_it_is_the_end() -> void:
	_start(1)
	Game.set_checkpoint(1, -5.5)
	Game.collect_orb()
	Game.tick(6.0)
	var lost := record(Game.lost)
	assert_eq(Game.take_hit(Game.HIT_HAZARD), Game.HitResult.LOST)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost[0][0], Game.REASON_ENGULFED)


func test_a_laser_with_the_checkpoint_under_the_hazard_only_costs_time() -> void:
	_start(1)
	Game.set_checkpoint(1, -5.5)
	Game.collect_orb()
	Game.tick(6.0)
	var before := Game.time_left
	assert_eq(Game.take_hit(Game.HIT_LASER), Game.HitResult.STAGGER)
	assert_true(Game.is_playing(), "nowhere to send them back to, so they keep their footing")
	assert_almost_eq(Game.time_left, before - Game.HIT_PENALTY)


func test_medals_come_from_the_time_left_at_the_gate() -> void:
	_start()
	assert_eq(Game.medal_for(45.0), Game.Medal.GOLD)
	assert_eq(Game.medal_for(40.0), Game.Medal.GOLD, "the threshold itself earns it")
	assert_eq(Game.medal_for(39.9), Game.Medal.SILVER)
	assert_eq(Game.medal_for(20.0), Game.Medal.SILVER)
	assert_eq(Game.medal_for(19.9), Game.Medal.BRONZE)
	assert_eq(Game.medal_for(0.1), Game.Medal.BRONZE, "finishing at all is bronze")
	assert_eq(Game.medal_pace(), Game.Medal.GOLD)
	Game.tick(25.0)
	assert_eq(Game.medal_pace(), Game.Medal.SILVER)


func test_the_summary_carries_the_medal_and_the_hits() -> void:
	_start(1)
	Game.sector_index = 2
	Game.take_hit(Game.HIT_LASER)
	Game.collect_orb()
	var won := record(Game.won)
	Game.reach_exit()
	var result: Dictionary = won[0][0]
	assert_eq(result["medal"], Game.Medal.GOLD)
	assert_eq(result["hits"], 1)
	assert_eq(result["sector"], 2)


func test_reset_clears_the_round_and_keeps_the_sector() -> void:
	_start(1)
	Game.sector_index = 3
	Game.set_checkpoint(2, 4.0)
	Game.take_hit(Game.HIT_LASER)
	Game.collect_orb()
	Game.tick(8.0)
	Game.reset()
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.phase, Game.Phase.HEIST)
	assert_eq(Game.hazard_height, -6.0)
	assert_eq(Game.escape_elapsed, 0.0)
	assert_eq(Game.checkpoint_index, 0)
	assert_eq(Game.checkpoint_height, 0.0)
	assert_eq(Game.hits, 0)
	assert_eq(Game.gold_time, 0.0)
	assert_false(Game.is_invulnerable())
	assert_eq(Game.sector_index, 3, "which sector to load is navigation, not a round counter")


func test_a_new_round_starts_clean_after_an_escape() -> void:
	_start(1)
	Game.set_checkpoint(4, 9.0)
	Game.collect_orb()
	Game.tick(8.0)
	Game.take_hit(Game.HIT_LASER)
	_start(2)
	assert_eq(Game.phase, Game.Phase.HEIST)
	assert_eq(Game.hazard_height, -6.0)
	assert_eq(Game.checkpoint_index, 0)
	assert_eq(Game.hits, 0)
	assert_false(Game.is_invulnerable())


func test_debug_state_speaks_the_games_vocabulary() -> void:
	_start(1)
	Game.collect_orb()
	var state := Game.debug_state()
	assert_eq(state["phase"], "ESCAPE")
	assert_eq(state["hazard"], -6.0)
	assert_eq(state["medal_pace"], "Gold")
	assert_true(state.has("checkpoint") and state.has("hits") and state.has("sector"))
