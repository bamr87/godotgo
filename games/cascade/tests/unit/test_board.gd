extends GodotGoTest
## The core rules of a board, asserted against boards written as lines of ASCII:
## groups, the pop, the fall and the slide, scoring, and what ends a round.
## Specials and blockers have their own suite in test_board_specials.gd.

const E := Board.EMPTY


func test_a_plain_tile_is_its_colour_index() -> void:
	assert_eq(Board.make(Board.Kind.TILE, 2), 2)
	assert_eq(Board.kind_of(2), Board.Kind.TILE)
	assert_eq(Board.colour_of(2), 2)
	assert_eq(Board.kind_of(E), -1)
	assert_eq(Board.colour_of(E), E)
	assert_eq(Board.colour_of(Board.STONE), E, "a stone has no colour")
	assert_eq(Board.colour_of(Board.PRISM), E, "nor has a prism")
	assert_eq(Board.make(Board.Kind.STONE), Board.STONE)
	assert_eq(Board.make(Board.Kind.PRISM), Board.PRISM)


func test_a_group_is_everything_touching_in_the_same_colour() -> void:
	var board := LevelBuilder.from_text("aab\nabb")
	assert_eq(board.group_at(Vector2i(0, 0)), _cells([[0, 0], [1, 0], [0, 1]]))
	assert_eq(board.group_at(Vector2i(2, 0)), _cells([[2, 0], [1, 1], [2, 1]]))
	assert_eq(board.group_at(Vector2i(5, 5)), _cells([]), "off the board is no group")


func test_diagonals_never_join_a_group() -> void:
	var board := LevelBuilder.from_text("ab\nba")
	assert_eq(board.group_at(Vector2i(0, 0)).size(), 1)
	assert_false(board.can_pop(Vector2i(0, 0)))
	assert_true(board.is_stuck())


func test_a_lone_tile_cannot_be_popped_and_nothing_changes() -> void:
	var board := LevelBuilder.from_text("ab\nba")
	var heard := record(board.popped)
	assert_null(board.pop(Vector2i(0, 0)))
	assert_null(board.preview(Vector2i(0, 0)))
	assert_eq(LevelBuilder.to_text(board), "ab\nba")
	assert_eq(heard.size(), 0)


func test_a_pop_clears_the_group_drops_the_rest_and_closes_the_gap() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var heard := record(board.popped)
	var result := board.pop(Vector2i(0, 0))
	assert_not_null(result)
	assert_eq(result.cell, Vector2i(0, 0))
	assert_eq(result.group_size, 4)
	assert_eq(result.tiles, 4)
	assert_eq(result.score, 12)
	assert_eq(result.chain(), 1)
	assert_eq(result.by_colour[0], 4)
	assert_eq(result.by_colour[1], 0)
	assert_false(result.made_special())
	assert_eq(LevelBuilder.to_text(board), "b..\nb..")
	assert_eq(result.moves[Vector2i(2, 0)], Vector2i(0, 0))
	assert_eq(result.moves[Vector2i(2, 1)], Vector2i(0, 1))
	assert_eq(heard.size(), 1, "one signal for the whole pop")
	assert_eq(heard[0][0], result)


func test_the_first_link_records_the_group_where_it_was() -> void:
	var board := LevelBuilder.from_text("ba\nba")
	var result := board.pop(Vector2i(1, 0))
	var link := result.links[0]
	assert_eq(link.kind, PopResult.LINK_GROUP)
	assert_eq(link.origin, Vector2i(1, 0))
	assert_eq(link.colour, 0)
	assert_eq(link.cells, _cells([[1, 0], [1, 1]]))
	assert_eq(link.values, PackedInt32Array([0, 0]))
	assert_eq(link.multiplier, 1)
	assert_eq(link.points, 2)


func test_what_was_above_a_pop_falls() -> void:
	var board := LevelBuilder.from_text("ab\nca\nca")
	var result := board.pop(Vector2i(0, 1))
	assert_eq(LevelBuilder.to_text(board), ".b\n.a\naa")
	assert_eq(result.moves, {Vector2i(0, 0): Vector2i(0, 2)} as Dictionary[Vector2i, Vector2i])


func test_settle_does_the_fall_and_the_slide_in_one_pass() -> void:
	# A tile that has to both drop and move across is told its final cell once.
	var board := Board.create(Vector2i(3, 2), PackedInt32Array([E, E, 1, 0, E, E]))
	var moves := board.settle()
	assert_eq(LevelBuilder.to_text(board), "...\nab.")
	assert_eq(moves, {Vector2i(2, 0): Vector2i(1, 1)} as Dictionary[Vector2i, Vector2i])


func test_settling_a_packed_board_moves_nothing() -> void:
	var board := LevelBuilder.from_text("a.\nab")
	assert_eq(board.settle().size(), 0)
	assert_eq(LevelBuilder.to_text(board), "a.\nab")


func test_a_group_pays_n_times_n_minus_one() -> void:
	assert_eq(Board.score_for(0), 0)
	assert_eq(Board.score_for(1), 0, "a lone tile cannot be popped, so it pays nothing")
	assert_eq(Board.score_for(2), 2)
	assert_eq(Board.score_for(6), 30)
	assert_true(Board.score_for(6) > Board.score_for(2) * 3, "one six beats three pairs")


func test_the_thresholds_for_leaving_a_special() -> void:
	assert_eq(Board.special_for(4), -1)
	assert_eq(Board.special_for(5), Board.Kind.BOMB)
	assert_eq(Board.special_for(6), Board.Kind.BOMB)
	assert_eq(Board.special_for(7), Board.Kind.LINE)
	assert_eq(Board.special_for(8), Board.Kind.LINE)
	assert_eq(Board.special_for(9), Board.Kind.PRISM)
	assert_eq(Board.special_for(30), Board.Kind.PRISM)


func test_a_board_is_stuck_when_no_two_like_tiles_touch() -> void:
	assert_true(LevelBuilder.from_text("ab\nba").is_stuck())
	assert_false(LevelBuilder.from_text("aa\nbc").is_stuck())
	assert_false(LevelBuilder.from_text("ab\nab").is_stuck(), "a vertical pair counts")
	assert_true(Board.create(Vector2i(3, 3), PackedInt32Array()).is_stuck(), "empty is stuck")


func test_legal_pops_lists_each_group_once_in_reading_order() -> void:
	var board := LevelBuilder.from_text("aab\ncab\ncdd")
	assert_eq(board.legal_pops(), _cells([[0, 0], [2, 0], [0, 1], [1, 2]]))


func test_a_clone_is_independent_and_a_preview_leaves_the_board_alone() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var copy := board.clone()
	var seen := board.preview(Vector2i(0, 0))
	assert_eq(LevelBuilder.to_text(board), "aab\naab", "previewing is not popping")
	copy.pop(Vector2i(2, 0))
	assert_eq(LevelBuilder.to_text(board), "aab\naab", "nor is playing on a clone")
	var done := board.pop(Vector2i(0, 0))
	assert_eq(seen.score, done.score)
	assert_eq(seen.group_size, done.group_size)
	assert_eq(seen.moves, done.moves)


func test_counting_what_is_left() -> void:
	var board := LevelBuilder.from_text("a#A\n1a*")
	assert_eq(board.remaining(), 6)
	assert_eq(board.count_kind(Board.Kind.STONE), 1)
	assert_eq(board.count_kind(Board.Kind.ICE), 1)
	assert_eq(board.count_colour(0), 4, "plain, iced and bomb all count as their colour")
	assert_false(board.is_empty())
	assert_true(Board.create(Vector2i(2, 2), PackedInt32Array()).is_empty())


func test_column_heights() -> void:
	var board := LevelBuilder.from_text("a..\na.b\nacb")
	assert_eq(board.column_height(0), 3)
	assert_eq(board.column_height(1), 1)
	assert_eq(board.column_height(2), 2)
	assert_eq(board.tallest_column(), 3)
	assert_false(board.has_headroom(), "the top row is occupied")
	assert_true(LevelBuilder.from_text("...\na.b").has_headroom())


func test_cells_hands_back_a_copy() -> void:
	var board := LevelBuilder.from_text("ab")
	var cells := board.cells()
	cells[0] = 4
	assert_eq(board.value_at(Vector2i(0, 0)), 0)


func test_reads_off_the_board_are_empty() -> void:
	var board := LevelBuilder.from_text("ab")
	assert_eq(board.value_at(Vector2i(-1, 0)), E)
	assert_eq(board.colour_at(Vector2i(9, 9)), E)
	assert_eq(board.kind_at(Vector2i(9, 9)), -1)
	assert_false(board.is_filled(Vector2i(2, 0)))


func test_the_same_seed_generates_the_same_board() -> void:
	var first := Board.generate(Vector2i(8, 6), 4, Rng.new(77))
	var again := Board.generate(Vector2i(8, 6), 4, Rng.new(77))
	var other := Board.generate(Vector2i(8, 6), 4, Rng.new(78))
	assert_eq(first.cells(), again.cells())
	assert_ne(first.cells(), other.cells())
	assert_eq(first.remaining(), 48, "a generated board is full")
	assert_false(first.is_stuck())
	for value: int in first.cells():
		assert_true(value >= 0 and value < 4, "only the colours asked for")


func test_generated_extras_come_in_exactly_the_numbers_asked_for() -> void:
	var extras := {"stones": 5, "iced": 4, "bombs": 3, "lines": 2, "prisms": 1}
	var board := Board.generate(Vector2i(10, 8), 4, Rng.new(5), extras)
	assert_eq(board.count_kind(Board.Kind.STONE), 5)
	assert_eq(board.count_kind(Board.Kind.ICE), 4)
	assert_eq(board.count_kind(Board.Kind.BOMB), 3)
	assert_eq(board.count_kind(Board.Kind.LINE), 2)
	assert_eq(board.count_kind(Board.Kind.PRISM), 1)
	assert_eq(board.remaining(), 80)
	var again := Board.generate(Vector2i(10, 8), 4, Rng.new(5), extras)
	assert_eq(board.cells(), again.cells(), "extras are part of the seed")


func test_a_generated_board_always_opens_with_a_legal_pop() -> void:
	# Two cells and five colours: chance alone would usually leave no pair.
	for seed_value in 20:
		var board := Board.generate(Vector2i(2, 1), 5, Rng.new(seed_value))
		assert_false(board.is_stuck(), "seed %d opened stuck" % seed_value)


func _cells(pairs: Array) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for pair: Array in pairs:
		cells.append(Vector2i(pair[0], pair[1]))
	return cells
