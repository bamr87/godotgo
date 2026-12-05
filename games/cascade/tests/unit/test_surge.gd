extends GodotGoTest
## Surge without a scene: rows that are a pure function of the seed, a clock
## that speeds up and can be frozen, and the board operation that feeds them in.

const WIDTH := 9


func test_a_row_is_a_pure_function_of_seed_and_index() -> void:
	for index in [0, 7, 40, 200]:
		assert_eq(Surge.plan_row(1234, index, WIDTH), Surge.plan_row(1234, index, WIDTH))
	assert_ne(Surge.plan_row(1234, 3, WIDTH), Surge.plan_row(1234, 4, WIDTH))
	assert_ne(Surge.plan_row(1234, 3, WIDTH), Surge.plan_row(1235, 3, WIDTH))


func test_asking_for_a_row_out_of_order_changes_no_other_row() -> void:
	var in_order: Array[PackedInt32Array] = []
	for index in 12:
		in_order.append(Surge.plan_row(99, index, WIDTH))
	Surge.plan_row(99, 500, WIDTH)
	for index in range(11, -1, -1):
		assert_eq(Surge.plan_row(99, index, WIDTH), in_order[index], "row %d" % index)


func test_rows_are_always_full_and_the_right_width() -> void:
	for index in 120:
		var row := Surge.plan_row(7, index, WIDTH)
		assert_eq(row.size(), WIDTH)
		for value: int in row:
			assert_true(value != Board.EMPTY, "row %d has a hole" % index)


func test_early_rows_are_four_plain_colours() -> void:
	for index in Surge.STONE_ROW:
		for value: int in Surge.plan_row(31, index, WIDTH):
			assert_eq(Board.kind_of(value), Board.Kind.TILE, "row %d" % index)
			assert_true(Board.colour_of(value) < Surge.START_COLOURS)


func test_later_rows_bring_stones_ice_and_a_fifth_colour_but_never_a_wall() -> void:
	var stones := 0
	var iced := 0
	var fifth := 0
	for index in range(Surge.FIFTH_COLOUR_ROW, Surge.FIFTH_COLOUR_ROW + 200):
		var row := Surge.plan_row(31, index, WIDTH)
		var in_row := 0
		for value: int in row:
			if Board.kind_of(value) == Board.Kind.STONE:
				in_row += 1
			elif Board.kind_of(value) == Board.Kind.ICE:
				iced += 1
			if Board.colour_of(value) == 4:
				fifth += 1
		assert_true(in_row * 3 <= WIDTH + 2, "row %d is %d stones wide" % [index, in_row])
		stones += in_row
	assert_true(stones > 0 and iced > 0 and fifth > 0, "%d %d %d" % [stones, iced, fifth])


func test_a_run_hands_out_its_rows_in_order_and_replays_from_its_seed() -> void:
	var first := Surge.new(555, WIDTH)
	var again := Surge.new(555, WIDTH)
	for i in 20:
		var row := first.next_row()
		assert_eq(row, again.next_row())
		assert_eq(row, Surge.plan_row(555, i, WIDTH))
	assert_eq(first.rows_taken, 20)
	assert_eq(first.rows_survived(), 20 - Surge.START_ROWS)


func test_the_interval_shrinks_with_every_row_down_to_a_floor() -> void:
	var surge := Surge.new(1, WIDTH)
	for i in Surge.START_ROWS:
		surge.next_row()
	assert_almost_eq(surge.interval(), Surge.START_INTERVAL, 0.0001, "opening rows are free")
	var previous := surge.interval()
	for i in 10:
		surge.next_row()
		assert_true(surge.interval() < previous, "row %d did not speed things up" % i)
		previous = surge.interval()
	for i in 400:
		surge.next_row()
	assert_almost_eq(surge.interval(), Surge.MIN_INTERVAL)


func test_the_level_climbs_every_few_rows() -> void:
	var surge := Surge.new(1, WIDTH)
	for i in Surge.START_ROWS:
		surge.next_row()
	assert_eq(surge.level(), 1)
	for i in Surge.ROWS_PER_LEVEL:
		surge.next_row()
	assert_eq(surge.level(), 2)


func test_the_clock_counts_down_to_a_row_and_restarts_when_it_is_taken() -> void:
	var surge := Surge.new(1, WIDTH)
	assert_false(surge.is_due())
	assert_almost_eq(surge.pressure(), 0.0)
	assert_false(surge.tick(Surge.START_INTERVAL * 0.5))
	assert_almost_eq(surge.pressure(), 0.5, 0.001)
	assert_true(surge.tick(Surge.START_INTERVAL))
	assert_almost_eq(surge.pressure(), 1.0)
	surge.next_row()
	assert_false(surge.is_due(), "taking the row restarts the countdown")
	assert_almost_eq(surge.time_to_row, surge.interval())


func test_a_freeze_holds_the_countdown_and_leftover_time_still_counts() -> void:
	var surge := Surge.new(1, WIDTH)
	surge.freeze(2.0)
	var before := surge.time_to_row
	assert_false(surge.tick(1.5))
	assert_almost_eq(surge.time_to_row, before, 0.0001, "frozen: the countdown did not move")
	assert_almost_eq(surge.freeze_left, 0.5)
	surge.tick(1.5)
	assert_almost_eq(surge.freeze_left, 0.0)
	assert_almost_eq(surge.time_to_row, before - 1.0, 0.0001, "one second spilled past the freeze")


func test_a_frozen_clock_is_never_due() -> void:
	var surge := Surge.new(1, WIDTH)
	surge.tick(100.0)
	assert_true(surge.is_due())
	surge.freeze(1.0)
	assert_false(surge.is_due())


func test_freeze_is_capped_and_ignores_nonsense() -> void:
	var surge := Surge.new(1, WIDTH)
	surge.freeze(100.0)
	assert_almost_eq(surge.freeze_left, Surge.MAX_FREEZE)
	surge.freeze(-5.0)
	assert_almost_eq(surge.freeze_left, Surge.MAX_FREEZE)
	surge.tick(-1.0)
	assert_almost_eq(surge.freeze_left, Surge.MAX_FREEZE, 0.0001, "time does not run backwards")


func test_chains_and_specials_earn_freeze_and_plain_pops_do_not() -> void:
	assert_almost_eq(Surge.freeze_for(null), 0.0)
	var plain := LevelBuilder.from_text("aab\naab").pop(Vector2i(0, 0))
	assert_almost_eq(Surge.freeze_for(plain), 0.0)
	var special := LevelBuilder.from_text("aaaaa\nbcbcb").pop(Vector2i(0, 0))
	assert_almost_eq(Surge.freeze_for(special), Surge.FREEZE_PER_SPECIAL)
	var chain := LevelBuilder.from_text("a12cc").pop(Vector2i(0, 0))
	assert_almost_eq(Surge.freeze_for(chain), 2.0 * Surge.FREEZE_PER_LINK)


func test_pushing_a_row_moves_everything_up_and_writes_the_bottom() -> void:
	var board := LevelBuilder.from_text("...\n...\nabc")
	var heard := record(board.rose)
	assert_true(board.push_row(PackedInt32Array([2, 1, 0])))
	assert_eq(LevelBuilder.to_text(board), "...\nabc\ncba")
	assert_eq(heard.size(), 1)
	assert_eq(heard[0][0], PackedInt32Array([2, 1, 0]))


func test_a_row_refills_columns_that_had_closed_up() -> void:
	var board := LevelBuilder.from_text("...\n...\na..")
	assert_true(board.push_row(PackedInt32Array([1, 1, 2])))
	assert_eq(LevelBuilder.to_text(board), "...\na..\nbbc")


func test_a_row_with_nowhere_to_go_is_refused_and_changes_nothing() -> void:
	var board := LevelBuilder.from_text("a..\nb..\nabc")
	assert_false(board.has_headroom())
	var heard := record(board.rose)
	assert_false(board.push_row(PackedInt32Array([0, 0, 0])))
	assert_eq(LevelBuilder.to_text(board), "a..\nb..\nabc")
	assert_eq(heard.size(), 0)


func test_a_short_row_is_settled_so_nothing_stands_on_air() -> void:
	var board := LevelBuilder.from_text("...\n...\nabc")
	assert_true(board.push_row(PackedInt32Array([0])))
	assert_eq(board.settle().size(), 0, "already packed")
	assert_eq(board.remaining(), 4)
