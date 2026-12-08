extends GodotGoTest
## The search behind par, hints and stuck detection: it finds a shortest way,
## knows when there is none, and always stops.

const CORNER_ROOM := "#####\n#@..#\n#.$.#\n#..*#\n#####"


func board(picture: String) -> Puzzle:
	return LevelBuilder.parse_text(picture)


func test_it_finds_a_solution_and_that_solution_solves_the_board() -> void:
	var puzzle := board(CORNER_ROOM)
	var solver := Solver.solve(puzzle)
	assert_eq(solver.status, Solver.Status.SOLVED)
	var replay := puzzle.clone()
	assert_eq(replay.play(solver.moves_text()), solver.length(), "every move in it is legal")
	assert_true(replay.is_solved())


func test_the_solution_is_a_shortest_one() -> void:
	# Straight shove: one move. Round the corner: the mover has to walk to the
	# other side of the crate first, and nothing shorter exists.
	assert_eq(Solver.solve(board("#####\n#@$*#\n#####")).length(), 1)
	assert_eq(Solver.solve(board("######\n#@$.*#\n######")).length(), 2)
	var corner := Solver.solve(board(CORNER_ROOM))
	assert_eq(corner.length(), 5)
	assert_eq(corner.moves().size(), 5)


func test_no_shorter_answer_exists_than_the_one_it_gives() -> void:
	# Exhaustive check on a small board: play every sequence one move shorter
	# than par and see that none of them solves it.
	var puzzle := board(CORNER_ROOM)
	var par := Solver.solve(puzzle).length()
	var sequences: PackedStringArray = [""]
	for depth in par - 1:
		var longer: PackedStringArray = []
		for sequence in sequences:
			for letter in Puzzle.DIRECTION_LETTERS:
				longer.append(sequence + letter)
		sequences = longer
	for sequence in sequences:
		var attempt := puzzle.clone()
		attempt.play(sequence)
		assert_false(attempt.is_solved(), "%s solves it in fewer than par" % sequence)


func test_a_solved_board_needs_no_moves() -> void:
	var solver := Solver.solve(board("#####\n#@.+#\n#####"))
	assert_eq(solver.status, Solver.Status.SOLVED)
	assert_eq(solver.length(), 0)
	assert_eq(solver.first_move(), Vector2i.ZERO)
	assert_eq(solver.moves_text(), "")


func test_it_proves_a_board_unsolvable() -> void:
	# The crate can only go right, into the wall, never down to the mark.
	var solver := Solver.solve(board("#####\n#@$.#\n###*#\n#####"))
	assert_eq(solver.status, Solver.Status.UNSOLVABLE)
	assert_eq(solver.length(), -1)
	assert_true(solver.moves().is_empty())
	assert_true(solver.is_finished())


func test_it_proves_dead_what_the_cheap_test_cannot_see() -> void:
	# The brake is gone: the mover can no longer stop above the chute. No crate
	# is wedged in a corner, so only a search can know.
	var puzzle := Campaign.load_level(6).puzzle
	puzzle.play("RRR")
	assert_false(puzzle.is_dead(), "nothing is frozen")
	assert_eq(Solver.solve(puzzle).status, Solver.Status.UNSOLVABLE)


func test_the_budget_stops_a_search_and_says_so() -> void:
	var puzzle := Campaign.load_level(4).puzzle
	var solver := Solver.solve(puzzle, 500)
	assert_eq(solver.status, Solver.Status.OUT_OF_BUDGET)
	assert_true(solver.positions() <= 500 + 4, "held %d positions" % solver.positions())
	assert_eq(solver.length(), -1)
	assert_eq(solver.first_move(), Vector2i.ZERO, "an unknown is not a guess")


func test_the_hint_is_the_first_move_of_a_shortest_solution() -> void:
	var puzzle := board(CORNER_ROOM)
	var solver := Solver.solve(puzzle)
	var hint := solver.first_move()
	assert_eq(hint, solver.moves()[0])
	assert_true(puzzle.move(hint))
	assert_eq(Solver.solve(puzzle).length(), solver.length() - 1, "one move nearer")


func test_following_hints_all_the_way_solves_the_board_in_par() -> void:
	var puzzle := Campaign.load_level(7).puzzle
	var par := Solver.solve(puzzle).length()
	var taken := 0
	while not puzzle.is_solved() and taken <= par:
		puzzle.move(Solver.solve(puzzle).first_move())
		taken += 1
	assert_true(puzzle.is_solved())
	assert_eq(taken, par)


func test_a_search_in_slices_gives_the_same_answer_as_one_go() -> void:
	var puzzle := Campaign.load_level(9).puzzle
	var whole := Solver.solve(puzzle)
	var sliced := Solver.new()
	sliced.begin(puzzle)
	var slices := 0
	while not sliced.is_finished():
		assert_eq(sliced.status, Solver.Status.SEARCHING)
		sliced.advance(50)
		slices += 1
	assert_true(slices > 3, "it really was sliced (%d slices)" % slices)
	assert_eq(sliced.status, Solver.Status.SOLVED)
	assert_eq(sliced.moves_text(), whole.moves_text())


func test_a_timed_slice_makes_progress_and_returns() -> void:
	var solver := Solver.new()
	solver.begin(Campaign.load_level(4).puzzle, 2000000)
	var started := Time.get_ticks_usec()
	var status := solver.advance_for(2000)
	var took := Time.get_ticks_usec() - started
	assert_eq(status, Solver.Status.SEARCHING, "level 4 is not settled in two milliseconds")
	assert_true(solver.positions() > 1)
	assert_true(took < 200000, "a 2 ms slice took %d us" % took)


func test_searching_never_touches_the_puzzle_it_was_given() -> void:
	var puzzle := board(CORNER_ROOM)
	puzzle.move(Puzzle.RIGHT)
	var before := puzzle.snapshot()
	Solver.solve(puzzle)
	assert_eq(puzzle.snapshot(), before)
	assert_eq(puzzle.move_count(), 1)


func test_it_solves_from_wherever_the_board_stands() -> void:
	var puzzle := Campaign.load_level(1).puzzle
	var from_start := Solver.solve(puzzle).length()
	puzzle.play("RDL")
	var solver := Solver.solve(puzzle)
	assert_eq(solver.status, Solver.Status.SOLVED)
	assert_true(solver.length() >= from_start - 3, "three moves cannot gain more than three")


func test_an_unstarted_solver_is_idle() -> void:
	var solver := Solver.new()
	assert_eq(solver.status, Solver.Status.IDLE)
	assert_false(solver.is_finished())
	assert_eq(solver.advance(10), Solver.Status.IDLE)
	assert_eq(solver.length(), -1)


func test_it_solves_through_every_mechanic() -> void:
	var boards := {
		"ice": "########\n#@$~~~*#\n########",
		"pit": "########\n#@$.$o*#\n#......#\n########",
		"gate": "#######\n#@$xX*#\n#######",
		"one way": "#######\n#@$>.*#\n#######",
		"teleporter": "#########\n#@$1#.1*#\n#.......#\n#########",
		"colour": "######\n#@a.A#\n#.b.B#\n#....#\n######",
	}
	for label: String in boards:
		var puzzle := board(boards[label])
		assert_true(puzzle.is_valid(), label)
		var solver := Solver.solve(puzzle, 200000)
		assert_eq(solver.status, Solver.Status.SOLVED, label)
		var replay := puzzle.clone()
		replay.play(solver.moves_text())
		assert_true(replay.is_solved(), label)
