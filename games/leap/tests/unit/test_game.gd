extends GodotGoTest
## Leap's rulebook, with no scene in the tree: hearts, coins, gems, keys,
## checkpoints, the flag and the medal the clock is worth.


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()


func _begin(coins: int = 4, gems: int = 3) -> void:
	Game.begin_level("level_test", coins, gems, 20.0, 40.0)


func test_the_autoload_is_a_session() -> void:
	assert_is(Game, Session)
	assert_eq(ProjectSettings.get_setting("autoload/Game"), "*res://scripts/game.gd")


func test_a_level_begins_with_full_hearts_and_no_countdown() -> void:
	_begin(7, 3)
	assert_true(Game.is_playing())
	assert_eq(Game.level_id, "level_test")
	assert_eq(Game.goal, 7, "coins are the objective counter")
	assert_eq(Game.gem_total, 3)
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_eq(Game.time_limit, 0.0, "the clock only counts up")
	assert_eq(Game.checkpoint, -1)


func test_starting_announces_the_hud_state() -> void:
	var hearts := record(Game.hearts_changed)
	var gems := record(Game.gems_changed)
	var keys := record(Game.keys_changed)
	_begin()
	assert_eq(hearts.size(), 1)
	assert_eq(hearts[0][0], Game.START_HEARTS)
	assert_eq(hearts[0][1], Game.HEART_CAP)
	assert_eq(gems.size(), 1)
	assert_eq(keys.size(), 1)


func test_a_coin_scores_and_counts() -> void:
	_begin()
	assert_true(Game.collect_coin())
	assert_eq(Game.progress, 1)
	assert_eq(Game.score, Game.POINTS_PER_COIN)


func test_nothing_can_be_collected_before_a_level_begins() -> void:
	assert_false(Game.collect_coin())
	assert_false(Game.collect_gem(0))
	assert_false(Game.collect_key())
	assert_false(Game.collect_heart())
	assert_false(Game.take_hit())
	assert_false(Game.reach_goal())
	assert_eq(Game.score, 0)


func test_each_gem_counts_once() -> void:
	_begin()
	var changes := record(Game.gems_changed)
	assert_true(Game.collect_gem(2))
	assert_false(Game.collect_gem(2), "the same gem twice")
	assert_true(Game.collect_gem(0))
	assert_eq(Game.gems_found, [2, 0] as Array[int])
	assert_eq(Game.score, Game.POINTS_PER_GEM * 2)
	assert_eq(changes.size(), 2)


func test_a_key_is_held_until_a_door_takes_it() -> void:
	_begin()
	assert_false(Game.use_key(), "no key, no door")
	assert_true(Game.collect_key())
	assert_eq(Game.keys, 1)
	assert_true(Game.use_key())
	assert_eq(Game.keys, 0)
	assert_false(Game.use_key(), "one key opens one door")


func test_a_heart_adds_one_up_to_the_cap_and_pays_score_beyond_it() -> void:
	_begin()
	for i in Game.HEART_CAP - Game.START_HEARTS:
		assert_true(Game.collect_heart())
	assert_eq(Game.hearts, Game.HEART_CAP)
	assert_eq(Game.score, 0)
	assert_true(Game.collect_heart())
	assert_eq(Game.hearts, Game.HEART_CAP, "never more than the cap")
	assert_eq(Game.score, Game.POINTS_PER_SPARE_HEART)


func test_a_hit_costs_a_heart_and_the_last_one_loses_the_level() -> void:
	_begin()
	var hits := record(Game.hero_hit)
	var losses := record(Game.lost)
	assert_true(Game.take_hit(), "two hearts left: respawn")
	assert_true(Game.take_hit(), "one heart left: respawn")
	assert_eq(Game.hearts, 1)
	assert_true(Game.is_playing())
	assert_false(Game.take_hit(), "none left")
	assert_eq(Game.hearts, 0)
	assert_eq(Game.deaths, 3)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(hits.size(), 3)
	assert_eq(losses.size(), 1)
	assert_eq(losses[0][0], Session.REASON_DEATH)
	assert_false(Game.take_hit(), "a lost level takes no more hits")
	assert_eq(Game.deaths, 3)


func test_a_checkpoint_announces_itself_once() -> void:
	_begin()
	var changes := record(Game.checkpoint_changed)
	assert_true(Game.reach_checkpoint(0))
	assert_false(Game.reach_checkpoint(0), "touching the same flag again changes nothing")
	assert_true(Game.reach_checkpoint(1))
	assert_eq(Game.checkpoint, 1)
	assert_eq(changes.size(), 2)


func test_the_flag_wins_with_no_coins_at_all() -> void:
	_begin(5)
	var wins := record(Game.won)
	assert_true(Game.reach_goal())
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.progress, 0, "coins are a bonus, never a gate")
	assert_eq(Game.score, Game.START_HEARTS * Game.POINTS_PER_HEART_LEFT)
	assert_eq(wins.size(), 1)
	assert_false(Game.reach_goal(), "the flag pays out once")


func test_every_coin_and_every_heart_is_a_bonus_at_the_flag() -> void:
	_begin(2)
	Game.collect_coin()
	Game.collect_coin()
	Game.take_hit()
	Game.reach_goal()
	var expected := 2 * Game.POINTS_PER_COIN + Game.ALL_COINS_BONUS
	expected += (Game.START_HEARTS - 1) * Game.POINTS_PER_HEART_LEFT
	assert_eq(Game.score, expected)


func test_a_stomp_scores() -> void:
	_begin()
	assert_true(Game.stomp())
	assert_eq(Game.score, Game.POINTS_PER_STOMP)


func test_the_medal_follows_the_clock() -> void:
	assert_eq(Game.medal_for(19.9, 20.0, 40.0), Game.MEDAL_GOLD)
	assert_eq(Game.medal_for(20.0, 20.0, 40.0), Game.MEDAL_GOLD, "on the line still counts")
	assert_eq(Game.medal_for(20.1, 20.0, 40.0), Game.MEDAL_SILVER)
	assert_eq(Game.medal_for(40.0, 20.0, 40.0), Game.MEDAL_SILVER)
	assert_eq(Game.medal_for(400.0, 20.0, 40.0), Game.MEDAL_BRONZE, "finishing is always bronze")
	_begin()
	assert_eq(Game.medal(), Game.MEDAL_GOLD)
	Game.tick(25.0)
	assert_eq(Game.medal(), Game.MEDAL_SILVER)
	Game.tick(25.0)
	assert_eq(Game.medal(), Game.MEDAL_BRONZE)


func test_medals_rank_in_order() -> void:
	assert_eq(Game.medal_rank(Game.MEDAL_NONE), 0)
	assert_true(Game.medal_rank(Game.MEDAL_BRONZE) < Game.medal_rank(Game.MEDAL_SILVER))
	assert_true(Game.medal_rank(Game.MEDAL_SILVER) < Game.medal_rank(Game.MEDAL_GOLD))
	assert_eq(Game.medal_rank("platinum"), 0, "an unknown medal ranks as none")


func test_the_clock_stops_while_paused() -> void:
	_begin()
	Game.tick(3.0)
	Game.pause()
	Game.tick(10.0)
	assert_almost_eq(Game.elapsed, 3.0)
	Game.resume()
	Game.tick(1.0)
	assert_almost_eq(Game.elapsed, 4.0)


func test_the_summary_carries_what_the_records_need() -> void:
	_begin(3)
	Game.collect_gem(1)
	Game.take_hit()
	Game.tick(12.0)
	var summary := Game.summary()
	assert_eq(summary["level"], "level_test")
	assert_eq(summary["medal"], Game.MEDAL_GOLD)
	assert_eq(summary["gems"], [1])
	assert_eq(summary["deaths"], 1)
	assert_eq(summary["hearts"], Game.START_HEARTS - 1)
	assert_almost_eq(summary["elapsed"], 12.0)


func test_a_restart_that_skips_reset_still_starts_clean() -> void:
	_begin()
	Game.collect_key()
	Game.collect_gem(0)
	Game.take_hit()
	Game.reach_checkpoint(2)
	_begin()
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_eq(Game.deaths, 0)
	assert_eq(Game.keys, 0)
	assert_eq(Game.gems_found, [] as Array[int])
	assert_eq(Game.checkpoint, -1)


func test_reset_forgets_the_level_as_well_as_the_round() -> void:
	_begin()
	Game.collect_key()
	Game.take_hit()
	Game.reset()
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.level_id, "")
	assert_eq(Game.gem_total, 0)
	assert_eq(Game.gold_time, 0.0)
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_eq(Game.keys, 0)
	assert_eq(Game.deaths, 0)


func test_the_driver_state_reports_leaps_own_counters() -> void:
	_begin()
	Game.collect_gem(0)
	Game.take_hit()
	var state := Game.debug_state()
	assert_eq(state["level"], "level_test")
	assert_eq(state["hearts"], Game.START_HEARTS - 1)
	assert_eq(state["gems"], 1)
	assert_eq(state["deaths"], 1)
