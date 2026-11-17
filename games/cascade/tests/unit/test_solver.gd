extends GodotGoTest
## The hint, the greedy bot and the recorded solutions: every Journey level can
## be beaten by following hints, and every one has a line on record that earns
## three stars inside its move budget when played through the real session.

const SOLUTIONS_PATH := "res://tests/solutions.txt"


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()


func test_the_hint_is_the_pop_worth_most() -> void:
	var board := LevelBuilder.from_text("aabbb\naabbb")
	var objective := Objective.from_dict({"type": "score", "target": 1000}, board)
	assert_eq(Solver.best_move(board, objective), Vector2i(2, 0), "six beats four")


func test_the_hint_puts_the_objective_before_points() -> void:
	# The big group pays more, but only the pair breaks the stone.
	var board := LevelBuilder.from_text("aaab#\naaabb")
	var for_score := Objective.from_dict({"type": "score", "target": 1000}, board)
	var for_stones := Objective.from_dict({"type": "stones"}, board)
	assert_eq(Solver.best_move(board, for_score), Vector2i(0, 0))
	assert_eq(Solver.best_move(board, for_stones), Vector2i(3, 0))


func test_the_hint_stops_chasing_an_objective_that_is_already_met() -> void:
	var board := LevelBuilder.from_text("aaab#\naaabb")
	var objective := Objective.from_dict({"type": "stones"}, board)
	assert_eq(Solver.best_move(board, objective, objective.target), Vector2i(0, 0))


func test_there_is_no_hint_on_a_stuck_board() -> void:
	var board := LevelBuilder.from_text("ab\nba")
	var objective := Objective.from_dict({"type": "score", "target": 10}, board)
	assert_eq(Solver.best_move(board, objective), Solver.NO_MOVE)


func test_candidate_moves_offer_both_ends_of_a_group_that_would_leave_a_special() -> void:
	var board := LevelBuilder.from_text("aaaaab\ncdcdcb")
	var moves := Solver.candidate_moves(board)
	assert_true(moves.has(Vector2i(0, 0)))
	assert_true(moves.has(Vector2i(4, 0)), "where it is popped decides where the bomb lands")
	assert_true(moves.has(Vector2i(5, 0)))
	assert_eq(moves.size(), 3)


func test_a_run_counts_the_way_the_session_does() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var objective := Objective.from_dict({"type": "score", "target": 10}, board)
	var run := Solver.Run.new(board.clone(), objective, 5)
	assert_true(run.pop(Vector2i(0, 0)))
	assert_eq(run.score, 12)
	assert_eq(run.moves_left, 4)
	assert_true(run.won())
	assert_false(run.over())
	assert_eq(run.final_score(), 12 + 4 * Objective.MOVE_BONUS)
	assert_true(run.pop(Vector2i(0, 0)))
	assert_true(run.over(), "nothing left to pop")
	assert_eq(run.final_score(), 14 + 3 * Objective.MOVE_BONUS + Objective.PERFECT_BONUS)
	assert_false(run.pop(Vector2i(0, 0)), "an over run takes no more pops")
	Game.start_journey(objective, 5)
	Game.record_pop(board.pop(Vector2i(0, 0)))
	Game.record_pop(board.pop(Vector2i(0, 0)))
	Game.finish_board(board.is_empty())
	assert_eq(Game.score, run.final_score(), "the session banks exactly what the run predicted")


func test_a_run_that_lost_banks_no_bonus() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var objective := Objective.from_dict({"type": "score", "target": 500}, board)
	var run := Solver.Run.new(board.clone(), objective, 5)
	run.pop(Vector2i(0, 0))
	run.pop(Vector2i(0, 0))
	assert_false(run.won())
	assert_eq(run.final_score(), 14)


func test_a_copy_of_a_run_is_independent() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var objective := Objective.from_dict({"type": "score", "target": 10}, board)
	var run := Solver.Run.new(board.clone(), objective, 5)
	var twin := run.copy()
	twin.pop(Vector2i(0, 0))
	assert_eq(run.score, 0)
	assert_eq(run.path.size(), 0)
	assert_eq(run.board.remaining(), 6)


func test_search_finds_the_line_that_greed_misses() -> void:
	# Greed takes the six at once. Popping the pair first drops the lone a onto
	# the six, making a seven that leaves a line clearer.
	var board := LevelBuilder.from_text("a...\nbb..\naaac\naaac")
	var objective := Objective.from_dict({"type": "score", "target": 30}, board)
	var greedy := Solver.play_greedy(board, objective, 3)
	var found := Solver.search(board, objective, 3, 8)
	assert_true(found.won())
	assert_true(
		found.final_score() > greedy.final_score(),
		"search %d, greedy %d" % [found.final_score(), greedy.final_score()]
	)


func test_following_the_hints_beats_every_level() -> void:
	for number in range(1, LevelBuilder.level_count() + 1):
		var board := LevelBuilder.load_level(number)
		var objective := LevelBuilder.objective_for(number, board)
		var run := Solver.play_greedy(board, objective, LevelBuilder.moves_for(number))
		assert_true(
			run.won(),
			(
				"%s: hints alone reached %d of %d"
				% [LevelBuilder.level_id(number), run.progress, objective.target]
			)
		)


func test_every_level_has_a_recorded_solution() -> void:
	var solutions := _solutions()
	for number in range(1, LevelBuilder.level_count() + 1):
		assert_true(solutions.has(LevelBuilder.level_id(number)), LevelBuilder.level_id(number))
	assert_eq(solutions.size(), LevelBuilder.level_count(), "a solution for a level that is gone")


func test_every_recorded_solution_earns_three_stars_in_the_real_session() -> void:
	var solutions := _solutions()
	for number in range(1, LevelBuilder.level_count() + 1):
		var id := LevelBuilder.level_id(number)
		if not solutions.has(id):
			continue
		var solution: Dictionary = solutions[id]
		var moves: Array[Vector2i] = solution["moves"]
		var board := LevelBuilder.load_level(number)
		var stars := LevelBuilder.star_scores(number)
		var budget := LevelBuilder.moves_for(number)
		assert_true(moves.size() <= budget, "%s: %d moves, budget %d" % [id, moves.size(), budget])
		Game.start_journey(LevelBuilder.objective_for(number, board), budget, stars[0], stars[1])
		for cell: Vector2i in moves:
			var result := board.pop(cell)
			assert_not_null(result, "%s: %s is not a legal pop" % [id, cell])
			Game.record_pop(result)
		assert_true(Game.objective_complete(), "%s: the solution misses the objective" % id)
		# The line stops where the search banked it, which may be early.
		if Game.out_of_moves(board.is_stuck()):
			Game.finish_board(board.is_empty(), board.is_stuck())
		else:
			Game.bank(board.is_empty())
		assert_eq(Game.state, Session.State.WON, id)
		assert_eq(Game.score, int(solution["score"]), "%s: the recorded score has drifted" % id)
		assert_eq(Game.stars(), 3, "%s: %d points is short of %d" % [id, Game.score, stars[1]])


## The recorded solutions: id -> {score, moves}. See tools/solve_levels.gd.
func _solutions() -> Dictionary:
	var found := {}
	var text := FileAccess.get_file_as_string(SOLUTIONS_PATH)
	for line: String in text.split("\n", false):
		var parts := line.split(" ", false)
		if parts.size() < 2:
			continue
		var moves: Array[Vector2i] = []
		for i in range(2, parts.size()):
			var pair := parts[i].split(",")
			moves.append(Vector2i(int(pair[0]), int(pair[1])))
		found[parts[0]] = {"score": int(parts[1]), "moves": moves}
	return found
