extends GodotGoTest
## The session's rules with no scene in the tree: moves and pushes, targets as
## an objective that can go backwards, stars against par, hints, being stuck,
## and the one way to lose.


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()


func test_a_level_starts_a_round_with_no_countdown() -> void:
	Game.begin_level(7, 2, 21)
	assert_true(Game.is_playing())
	assert_eq(Game.level_number, 7)
	assert_eq(Game.goal, 2)
	assert_eq(Game.par, 21)
	assert_eq(Game.time_limit, 0.0)
	Game.tick(3600.0)
	assert_true(Game.is_playing(), "an hour of thinking loses nothing")
	assert_almost_eq(Game.elapsed, 3600.0)


func test_counts_follow_the_board_in_both_directions() -> void:
	Game.begin_level(1, 1, 7)
	var changes := record(Game.counts_changed)
	assert_true(Game.set_counts(3, 1))
	assert_eq(Game.moves, 3)
	assert_eq(Game.pushes, 1)
	assert_true(Game.set_counts(2, 1), "an undo")
	assert_eq(Game.moves, 2)
	assert_eq(changes.size(), 2)
	assert_eq(changes[1][0], 2)
	Game.set_counts(-4, -1)
	assert_eq(Game.moves, 0, "never negative")


func test_nothing_counts_when_no_round_is_running() -> void:
	assert_false(Game.set_counts(3, 1))
	assert_false(Game.set_targets_filled(1))
	assert_false(Game.seed_targets_filled(1))
	assert_false(Game.use_hint())
	assert_false(Game.set_stuck(true))
	assert_false(Game.give_up())
	assert_eq(Game.moves, 0)
	assert_eq(Game.hints, 0)


func test_a_target_pays_while_it_is_satisfied_and_takes_it_back_after() -> void:
	Game.begin_level(4, 4, 43)
	Game.set_targets_filled(2)
	assert_eq(Game.progress, 2)
	assert_eq(Game.score, 2 * Game.POINTS_PER_TARGET)
	Game.set_targets_filled(1)
	assert_eq(Game.progress, 1, "a crate was pushed back off")
	assert_eq(Game.score, Game.POINTS_PER_TARGET)
	assert_true(Game.is_playing())


func test_targets_a_level_starts_with_are_seeded_not_paid() -> void:
	Game.begin_level(1, 2, 10)
	Game.seed_targets_filled(1)
	assert_eq(Game.progress, 1)
	assert_eq(Game.score, 0)
	assert_true(Game.is_playing())


func test_a_level_authored_solved_does_not_win_itself_while_loading() -> void:
	Game.begin_level(1, 1, 10)
	Game.seed_targets_filled(1)
	assert_true(Game.is_playing())


func test_the_last_target_wins_the_round_with_its_stars() -> void:
	Game.begin_level(1, 1, 7)
	var wins := record(Game.won)
	Game.set_counts(7, 4)
	Game.set_targets_filled(1)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(wins.size(), 1)
	assert_eq(Game.stars_in_reach(), 3)
	assert_eq(Game.score, Game.POINTS_PER_TARGET + 3 * Game.POINTS_PER_STAR)


func test_stars_in_reach_fall_as_par_is_passed() -> void:
	Game.begin_level(2, 2, 20)
	assert_eq(Game.stars_in_reach(), 3, "before the first move")
	Game.set_counts(20, 8)
	assert_eq(Game.stars_in_reach(), 3)
	Game.set_counts(21, 8)
	assert_eq(Game.stars_in_reach(), 2)
	Game.set_counts(25, 8)
	assert_eq(Game.stars_in_reach(), 2)
	Game.set_counts(26, 8)
	assert_eq(Game.stars_in_reach(), 1)
	Game.set_counts(19, 8)
	assert_eq(Game.stars_in_reach(), 3, "undo buys them back")


func test_a_slow_solve_still_wins_with_one_star() -> void:
	Game.begin_level(1, 1, 7)
	Game.set_counts(70, 30)
	Game.set_targets_filled(1)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.score, Game.POINTS_PER_TARGET + Game.POINTS_PER_STAR)


func test_being_stuck_is_told_not_punished() -> void:
	Game.begin_level(1, 1, 7)
	var changes := record(Game.stuck_changed)
	assert_true(Game.set_stuck(true))
	assert_true(Game.stuck)
	assert_true(Game.is_playing(), "a dead board does not end the round")
	assert_false(Game.set_stuck(true), "saying it twice changes nothing")
	assert_true(Game.set_stuck(false), "an undo can bring the board back")
	assert_eq(changes.size(), 2)
	assert_eq(changes[0][0], true)
	assert_eq(changes[1][0], false)


func test_a_finished_round_cannot_become_stuck() -> void:
	Game.begin_level(1, 1, 7)
	Game.set_targets_filled(1)
	assert_false(Game.set_stuck(true))
	assert_false(Game.stuck)


func test_hints_are_counted() -> void:
	Game.begin_level(1, 1, 7)
	var changes := record(Game.hints_changed)
	assert_true(Game.use_hint())
	assert_true(Game.use_hint())
	assert_eq(Game.hints, 2)
	assert_eq(changes.size(), 2)
	assert_true(Game.is_playing(), "a hint costs nothing but the admission")


func test_giving_up_is_the_only_way_to_lose() -> void:
	Game.begin_level(3, 2, 27)
	var losses := record(Game.lost)
	assert_true(Game.give_up())
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(losses.size(), 1)
	assert_eq(losses[0][0], Session.REASON_QUIT)
	assert_false(Game.give_up(), "once")
	assert_false(Game.set_counts(1, 0), "and the board is closed after it")


func test_a_new_round_starts_from_zero() -> void:
	Game.begin_level(1, 1, 7)
	Game.set_counts(9, 4)
	Game.use_hint()
	Game.set_stuck(true)
	Game.begin_level(2, 2, 23)
	assert_eq(Game.moves, 0)
	assert_eq(Game.pushes, 0)
	assert_eq(Game.hints, 0)
	assert_false(Game.stuck)
	assert_eq(Game.level_number, 2)
	assert_eq(Game.par, 23)
	assert_eq(Game.score, 0)


func test_reset_clears_shifts_counters_with_the_frameworks() -> void:
	Game.begin_level(5, 1, 8)
	Game.set_counts(9, 4)
	Game.use_hint()
	Game.set_stuck(true)
	Game.reset()
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.moves, 0)
	assert_eq(Game.pushes, 0)
	assert_eq(Game.hints, 0)
	assert_eq(Game.level_number, 0)
	assert_eq(Game.par, 0)
	assert_false(Game.stuck)


func test_a_plain_start_also_clears_the_last_round() -> void:
	Game.begin_level(5, 1, 8)
	Game.set_counts(9, 4)
	Game.start(3, 0.0)
	assert_eq(Game.moves, 0)
	assert_eq(Game.level_number, 0)
	assert_eq(Game.goal, 3)


func test_the_driver_can_read_shifts_own_state() -> void:
	Game.begin_level(6, 3, 13)
	Game.set_counts(4, 2)
	var state := Game.debug_state()
	assert_eq(state["level"], 6)
	assert_eq(state["par"], 13)
	assert_eq(state["moves"], 4)
	assert_eq(state["pushes"], 2)
	assert_eq(state["stuck"], false)
	assert_eq(state["stars_in_reach"], 3)
