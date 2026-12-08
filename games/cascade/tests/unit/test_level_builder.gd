extends GodotGoTest
## The symbol table, both ways, and the Journey level table held to a standard:
## every level loads, opens playable, fits the screen and states its terms.


func test_every_symbol_round_trips() -> void:
	var text := "abcde\nABCDE\n12345\nvwxyz\n*#*#*"
	assert_eq(LevelBuilder.to_text(LevelBuilder.from_text(text)), text)


func test_symbols_mean_what_the_table_says() -> void:
	assert_eq(LevelBuilder.value_for("c"), 2)
	assert_eq(LevelBuilder.value_for("C"), Board.make(Board.Kind.ICE, 2))
	assert_eq(LevelBuilder.value_for("3"), Board.make(Board.Kind.BOMB, 2))
	assert_eq(LevelBuilder.value_for("x"), Board.make(Board.Kind.LINE, 2))
	assert_eq(LevelBuilder.value_for("*"), Board.PRISM)
	assert_eq(LevelBuilder.value_for("#"), Board.STONE)
	assert_eq(LevelBuilder.value_for("."), Board.EMPTY)
	assert_eq(LevelBuilder.value_for("?"), Board.EMPTY, "anything else is empty")
	assert_eq(LevelBuilder.symbol_for(Board.EMPTY), ".")
	assert_eq(LevelBuilder.symbol_for(Board.make(Board.Kind.TILE, 9)), ".", "no such colour")


func test_a_level_is_settled_as_it_loads() -> void:
	# Typed with a tile floating and a column missing; loaded packed.
	assert_eq(LevelBuilder.to_text(LevelBuilder.from_text("a.b\n..b")), ".b.\nab.")


func test_a_ragged_file_is_padded_not_rejected() -> void:
	var board := LevelBuilder.from_text("aab\nb")
	assert_eq(board.size, Vector2i(3, 2))
	assert_eq(board.remaining(), 4)


func test_there_are_at_least_fifteen_levels_with_unique_ids() -> void:
	assert_true(LevelBuilder.level_count() >= 15, "%d levels" % LevelBuilder.level_count())
	var seen := {}
	for number in range(1, LevelBuilder.level_count() + 1):
		var id := LevelBuilder.level_id(number)
		assert_false(seen.has(id), "duplicate id %s" % id)
		seen[id] = true
		assert_false(LevelBuilder.level_name(number).is_empty())


func test_every_level_loads_playable_and_fits_the_screen() -> void:
	for number in range(1, LevelBuilder.level_count() + 1):
		var id := LevelBuilder.level_id(number)
		var board := LevelBuilder.load_level(number)
		assert_true(board.size.x > 0 and board.size.y > 0, "%s is empty" % id)
		assert_true(
			board.size.x <= LevelBuilder.MAX_SIZE.x and board.size.y <= LevelBuilder.MAX_SIZE.y,
			"%s is %s, larger than the view lays out" % [id, board.size]
		)
		assert_false(board.is_stuck(), "%s opens with no legal pop" % id)
		assert_eq(board.settle().size(), 0, "%s was not packed" % id)
		assert_eq(Level.cell_size_for(board.size).x >= 44, true, "%s would be drawn small" % id)


func test_every_level_states_an_objective_a_budget_stars_and_a_tip() -> void:
	for number in range(1, LevelBuilder.level_count() + 1):
		var id := LevelBuilder.level_id(number)
		var level := LevelBuilder.level_at(number)
		var data: Dictionary = level["objective"]
		assert_true(
			Objective.TYPES.has(StringName(str(data["type"]))), "%s: unknown objective" % id
		)
		var objective := LevelBuilder.objective_for(number, LevelBuilder.load_level(number))
		assert_true(objective.target > 0)
		assert_true(LevelBuilder.moves_for(number) > 0, "%s has no move budget" % id)
		var stars := LevelBuilder.star_scores(number)
		assert_true(stars[0] > 0 and stars[1] > stars[0], "%s: stars %s" % [id, stars])
		if objective.type == Objective.SCORE:
			assert_true(stars[0] > objective.target, "%s: two stars must ask more than one" % id)
		var tip := LevelBuilder.level_tip(number)
		assert_false(tip.is_empty(), "%s has no tip" % id)
		assert_true(tip.length() <= 86, "%s: the tip is %d characters" % [id, tip.length()])


func test_the_objectives_are_varied() -> void:
	var seen := {}
	for number in range(1, LevelBuilder.level_count() + 1):
		var board := LevelBuilder.load_level(number)
		seen[LevelBuilder.objective_for(number, board).type] = true
	for type: StringName in Objective.TYPES:
		assert_true(seen.has(type), "no level asks for %s" % type)


func test_a_stones_level_has_stones_and_a_collect_level_has_enough_to_collect() -> void:
	for number in range(1, LevelBuilder.level_count() + 1):
		var id := LevelBuilder.level_id(number)
		var board := LevelBuilder.load_level(number)
		var objective := LevelBuilder.objective_for(number, board)
		if objective.type == Objective.STONES:
			assert_true(board.count_kind(Board.Kind.STONE) > 0, "%s has no stone to break" % id)
		if objective.type == Objective.COLLECT:
			assert_true(
				board.count_colour(objective.colour) >= objective.target,
				"%s asks for more %s than it holds" % [id, Objective.colour_name(objective.colour)]
			)


func test_authored_levels_have_a_file_that_survives_the_round_trip() -> void:
	var authored := 0
	for number in range(1, LevelBuilder.level_count() + 1):
		if LevelBuilder.is_generated(number):
			assert_eq(LevelBuilder.level_path(number), "")
			continue
		authored += 1
		var path := LevelBuilder.level_path(number)
		assert_true(FileAccess.file_exists(path), "%s is missing" % path)
		var text := FileAccess.get_file_as_string(path).strip_edges()
		assert_eq(LevelBuilder.to_text(LevelBuilder.from_file(path)), text, path)
	assert_true(authored >= 5, "only %d authored levels" % authored)


func test_generated_levels_rebuild_identically() -> void:
	var generated := 0
	for number in range(1, LevelBuilder.level_count() + 1):
		if not LevelBuilder.is_generated(number):
			continue
		generated += 1
		var first := LevelBuilder.load_level(number)
		var again := LevelBuilder.load_level(number)
		assert_eq(first.cells(), again.cells(), LevelBuilder.level_id(number))
	assert_true(generated >= 3, "only %d generated levels" % generated)


func test_every_mechanic_appears_somewhere_in_the_journey() -> void:
	var kinds := {}
	for number in range(1, LevelBuilder.level_count() + 1):
		var board := LevelBuilder.load_level(number)
		for value: int in board.cells():
			kinds[Board.kind_of(value)] = true
	for kind: int in [
		Board.Kind.BOMB, Board.Kind.LINE, Board.Kind.PRISM, Board.Kind.STONE, Board.Kind.ICE
	]:
		assert_true(kinds.has(kind), "no level opens with kind %d on the board" % kind)


func test_level_numbers_out_of_range_clamp() -> void:
	assert_eq(LevelBuilder.level_id(0), LevelBuilder.level_id(1))
	assert_eq(LevelBuilder.level_id(999), LevelBuilder.level_id(LevelBuilder.level_count()))


func test_the_level_files_are_named_in_the_export_preset() -> void:
	# A .txt is not an imported resource, so a preset that does not name it
	# ships a game whose authored levels are all empty.
	var preset := FileAccess.get_file_as_string("res://export_presets.cfg")
	assert_true(preset.contains('include_filter="levels/*.txt"'))
