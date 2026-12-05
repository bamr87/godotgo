extends GodotGoTest
## Cascade's session rules with no scene at all: the Journey objective as a
## threshold, the move budget, banking, bonuses and stars, and Surge's rows.


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()


func test_game_is_the_framework_session() -> void:
	assert_is(Game, Session)
	assert_eq(Game.mode, Game.MODE_JOURNEY)
	assert_null(Game.objective)


func test_a_journey_level_takes_its_goal_from_the_objective() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var objective := Objective.from_dict({"type": "clear", "target": 5}, board)
	var moves := record(Game.moves_changed)
	Game.start_journey(objective, 7, 100, 200)
	assert_true(Game.is_playing())
	assert_eq(Game.mode, Game.MODE_JOURNEY)
	assert_eq(Game.goal, 5)
	assert_eq(Game.moves_left, 7)
	assert_eq(Game.moves_limit, 7)
	assert_eq(Game.star_scores, PackedInt32Array([100, 200]))
	assert_eq(moves.size(), 1, "a HUD can draw itself from the start signal")
	assert_eq(moves[0][0], 7)


func test_a_pop_pays_advances_the_objective_and_costs_a_move() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 5}, board), 7)
	var heard := record(Game.popped)
	var result := board.pop(Vector2i(0, 0))
	assert_eq(Game.record_pop(result), 12)
	assert_eq(Game.score, 12)
	assert_eq(Game.progress, 4)
	assert_eq(Game.moves_left, 6)
	assert_eq(Game.pops, 1)
	assert_eq(Game.best_pop, 4)
	assert_eq(Game.best_chain, 1)
	assert_eq(heard.size(), 1)
	assert_eq(heard[0][0], result)


func test_nothing_is_counted_without_a_round_or_without_a_pop() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	assert_eq(Game.record_pop(board.pop(Vector2i(0, 0))), 0, "no round is running")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 50}, board), 5)
	assert_eq(Game.record_pop(null), 0)
	assert_eq(Game.moves_left, 5)
	assert_eq(Game.pops, 0)


func test_meeting_the_objective_is_announced_once_and_does_not_end_the_round() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 5)
	var reached := record(Game.objective_reached)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_eq(reached.size(), 1)
	assert_true(Game.is_playing(), "the rest of the moves are how the other stars are earned")
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_eq(reached.size(), 1, "still once")
	assert_eq(Game.progress, 8)


func test_the_round_is_out_of_moves_when_the_budget_or_the_board_runs_dry() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 999}, board), 1)
	assert_false(Game.out_of_moves(false))
	assert_true(Game.out_of_moves(true), "a stuck board ends it whatever is left")
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_true(Game.out_of_moves(false), "the one move is spent")


func test_a_level_with_no_move_limit_only_ends_when_the_board_is_stuck() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 999}, board), 0)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_eq(Game.moves_left, 0)
	assert_false(Game.out_of_moves(false))
	assert_true(Game.out_of_moves(true))


func test_running_out_with_the_objective_met_is_a_win_with_a_bonus_for_moves_left() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 5, 100, 200)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	var won := record(Game.won)
	assert_true(Game.finish_board(false))
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.bonus, 4 * Objective.MOVE_BONUS)
	assert_eq(Game.score, 12 + 4 * Objective.MOVE_BONUS)
	assert_eq(won.size(), 1)
	assert_eq(Game.stars(), 2)


func test_an_empty_board_earns_the_perfect_bonus_on_a_win() -> void:
	var board := LevelBuilder.from_text("aa")
	Game.start_journey(Objective.from_dict({"type": "clear_all"}, board), 3)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_true(Game.finish_board(board.is_empty()))
	assert_eq(Game.bonus, 2 * Objective.MOVE_BONUS + Objective.PERFECT_BONUS)
	assert_eq(Game.score, 2 + Game.bonus)


func test_near_clear_bonus_shrinks_with_every_stranded_tile() -> void:
	assert_eq(Objective.near_clear_bonus(1), Objective.PERFECT_BONUS / 2)
	assert_eq(Objective.near_clear_bonus(1), 250)
	assert_eq(Objective.near_clear_bonus(5), 50)
	assert_eq(Objective.near_clear_bonus(0), 0, "a perfect clear has its own bonus")
	assert_eq(Objective.near_clear_bonus(6), 0)


func test_a_won_board_with_few_tiles_left_is_paid_the_near_clear_bonus() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 1)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_eq(board.remaining(), 2)
	assert_true(Game.finish_board(false, true, board.remaining()))
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.bonus, Objective.near_clear_bonus(2))
	assert_eq(Game.score, 12 + Objective.near_clear_bonus(2))


func test_banking_with_few_tiles_left_is_paid_the_near_clear_bonus() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 1)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_true(Game.bank(false, board.remaining()))
	assert_eq(Game.bonus, Objective.near_clear_bonus(2))


func test_a_lost_board_earns_no_near_clear_bonus() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 999}, board), 5)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_true(Game.finish_board(false, true, board.remaining()))
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(Game.bonus, 0)


func test_a_jammed_board_short_of_the_objective_is_lost_as_stuck() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 999}, board), 5)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	var lost := record(Game.lost)
	assert_true(Game.finish_board(false, true))
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost[0][0], Game.REASON_STUCK)
	assert_eq(Game.bonus, 0, "no bonus for a loss")
	assert_eq(Game.score, 12)
	assert_eq(Game.stars(), 0)


func test_a_spent_budget_short_of_the_objective_is_lost_as_out_of_moves() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 999}, board), 1)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	var lost := record(Game.lost)
	assert_true(Game.finish_board(false, false))
	assert_eq(lost[0][0], Game.REASON_MOVES)


func test_banking_ends_the_level_early_and_keeps_the_unused_moves() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 6, 100, 150)
	assert_false(Game.bank(), "nothing to bank before the objective is met")
	assert_true(Game.is_playing())
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_true(Game.bank())
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.score, 12 + 5 * Objective.MOVE_BONUS)
	assert_eq(Game.stars(), 3)
	assert_false(Game.bank(), "a finished round cannot be banked again")


func test_stars_follow_the_score_thresholds() -> void:
	var board := LevelBuilder.from_text("aa")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 1}, board), 0, 50, 100)
	assert_eq(Game.stars(), 0, "no stars until the round is won")
	assert_eq(Game.stars_at(10), 1)
	assert_eq(Game.stars_at(50), 2)
	assert_eq(Game.stars_at(100), 3)


func test_the_longest_chain_and_the_biggest_group_are_kept() -> void:
	var board := LevelBuilder.from_text("a12cc\nddeee")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 9999}, board), 9)
	Game.record_pop(board.pop(Vector2i(2, 1)))
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_eq(Game.best_pop, 3)
	assert_eq(Game.best_chain, 3)
	assert_eq(Game.pops, 2)


func test_starting_again_clears_the_last_round() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	var objective := Objective.from_dict({"type": "clear", "target": 4}, board)
	Game.start_journey(objective, 5)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	Game.bank()
	Game.start_journey(objective, 5)
	assert_eq(Game.pops, 0)
	assert_eq(Game.best_pop, 0)
	assert_eq(Game.best_chain, 0)
	assert_eq(Game.bonus, 0)
	assert_eq(Game.moves_left, 5)
	assert_eq(Game.score, 0)
	assert_eq(Game.progress, 0)


func test_reset_clears_the_level_settings_as_well_as_the_counters() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 5, 10, 20)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	Game.reset()
	assert_eq(Game.state, Session.State.READY)
	assert_null(Game.objective)
	assert_eq(Game.moves_limit, 0)
	assert_eq(Game.moves_left, 0)
	assert_eq(Game.pops, 0)
	assert_eq(Game.best_pop, 0)
	assert_eq(Game.star_scores, PackedInt32Array([0, 0]))
	assert_eq(Game.mode, Game.MODE_JOURNEY)


func test_surge_has_no_objective_no_budget_and_no_win() -> void:
	Game.start_surge()
	assert_true(Game.is_playing())
	assert_eq(Game.mode, Game.MODE_SURGE)
	assert_eq(Game.goal, 0)
	assert_null(Game.objective)
	var board := LevelBuilder.from_text("aab\naab")
	Game.record_pop(board.pop(Vector2i(0, 0)))
	assert_eq(Game.score, 12)
	assert_eq(Game.moves_left, 0)
	assert_false(Game.out_of_moves(true), "a jammed Surge board is fed, not ended")
	assert_false(Game.finish_board(true), "there is no board to finish")
	assert_false(Game.bank())
	assert_true(Game.is_playing())


func test_surge_counts_rows_and_ends_when_a_column_tops_out() -> void:
	Game.start_surge()
	var heard := record(Game.rows_changed)
	assert_true(Game.record_row())
	assert_true(Game.record_row())
	assert_eq(Game.rows, 2)
	assert_eq(heard.size(), 2)
	var lost := record(Game.lost)
	assert_true(Game.top_out())
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost[0][0], Game.REASON_TOP)
	assert_false(Game.record_row(), "a finished run counts no more rows")


func test_journey_does_not_count_rows_or_top_out() -> void:
	var board := LevelBuilder.from_text("aa")
	Game.start_journey(Objective.from_dict({"type": "score", "target": 5}, board), 3)
	assert_false(Game.record_row())
	assert_false(Game.top_out())
	assert_true(Game.is_playing())


func test_the_driver_can_read_the_games_own_vocabulary() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	Game.start_journey(Objective.from_dict({"type": "clear", "target": 4}, board), 5)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	var state := Game.debug_state()
	assert_eq(state["mode"], "journey")
	assert_eq(state["moves_left"], 4)
	assert_eq(state["pops"], 1)
	assert_eq(state["objective"], "Clear 4 tiles")
