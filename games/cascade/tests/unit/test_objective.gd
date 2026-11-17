extends GodotGoTest
## What a level asks for, sized for its board, and how far one pop moves it.


func test_a_score_objective_counts_the_points_a_pop_paid() -> void:
	var board := LevelBuilder.from_text("aab\naab")
	var objective := Objective.from_dict({"type": "score", "target": 300}, board)
	assert_eq(objective.type, Objective.SCORE)
	assert_eq(objective.target, 300)
	assert_eq(objective.gain(board.pop(Vector2i(0, 0))), 12)
	assert_eq(objective.describe(), "Score 300")


func test_a_stones_objective_is_sized_by_the_board_and_counts_stones() -> void:
	var board := LevelBuilder.from_text("#aa#\nbcb#")
	var objective := Objective.from_dict({"type": "stones"}, board)
	assert_eq(objective.target, 3)
	assert_eq(objective.gain(board.pop(Vector2i(1, 0))), 2, "the two beside the pop")
	assert_eq(objective.describe(), "Break every stone")


func test_a_clear_objective_takes_a_ratio_of_the_tiles_or_a_number() -> void:
	var board := LevelBuilder.from_text("aab#\naabc")
	var by_ratio := Objective.from_dict({"type": "clear", "ratio": 0.5}, board)
	assert_eq(by_ratio.target, 4, "half of the seven tiles, rounded up; the stone is not one")
	var by_number := Objective.from_dict({"type": "clear", "target": 6}, board)
	assert_eq(by_number.target, 6)
	assert_eq(by_number.gain(board.pop(Vector2i(0, 0))), 4)
	assert_eq(by_number.describe(), "Clear 6 tiles")


func test_a_collect_objective_counts_one_colour_only() -> void:
	var board := LevelBuilder.from_text("aabb\naabb")
	var objective := Objective.from_dict({"type": "collect", "colour": 1, "target": 4}, board)
	assert_eq(objective.gain(board.preview(Vector2i(0, 0))), 0, "red does not count")
	assert_eq(objective.gain(board.preview(Vector2i(2, 0))), 4)
	assert_eq(objective.describe(), "Collect 4 blue")


func test_a_clear_all_objective_runs_out_exactly_when_the_board_is_empty() -> void:
	# The group of five leaves a bomb, so the count must not reach its target
	# until that bomb has gone too.
	var board := LevelBuilder.from_text("aaaaa")
	var objective := Objective.from_dict({"type": "clear_all"}, board)
	assert_eq(objective.target, 5)
	var progress := objective.gain(board.pop(Vector2i(0, 0)))
	assert_eq(progress, 4)
	assert_false(board.is_empty())
	progress += objective.gain(board.pop(Vector2i(0, 0)))
	assert_eq(progress, objective.target)
	assert_true(board.is_empty())
	assert_eq(objective.describe(), "Clear the whole board")


func test_an_unknown_type_falls_back_to_a_score_target() -> void:
	var board := LevelBuilder.from_text("aa")
	var objective := Objective.from_dict({"type": "juggle", "target": 50}, board)
	assert_eq(objective.type, Objective.SCORE)
	assert_eq(objective.target, 50)


func test_a_target_is_never_zero() -> void:
	var board := LevelBuilder.from_text("aa")
	assert_eq(Objective.from_dict({"type": "stones"}, board).target, 1)
	assert_eq(Objective.from_dict({}, board).target, 1)


func test_no_pop_gains_nothing() -> void:
	var board := LevelBuilder.from_text("aa")
	for type: StringName in Objective.TYPES:
		var objective := Objective.from_dict({"type": String(type), "colour": 0}, board)
		assert_eq(objective.gain(null), 0, String(type))


func test_progress_text_never_overshoots() -> void:
	var objective := Objective.new()
	objective.target = 40
	assert_eq(objective.progress_text(12), "12 / 40")
	assert_eq(objective.progress_text(55), "40 / 40")


func test_colour_names() -> void:
	assert_eq(Objective.colour_name(0), "red")
	assert_eq(Objective.colour_name(3), "gold")
	assert_eq(Objective.colour_name(9), "tiles")
	assert_eq(Objective.COLOUR_NAMES.size(), Board.MAX_COLOURS)


func test_stars_are_one_for_winning_and_one_for_each_threshold() -> void:
	assert_eq(Objective.stars_for(5000, false, 100, 200), 0, "a loss earns nothing")
	assert_eq(Objective.stars_for(50, true, 100, 200), 1)
	assert_eq(Objective.stars_for(100, true, 100, 200), 2)
	assert_eq(Objective.stars_for(199, true, 100, 200), 2)
	assert_eq(Objective.stars_for(200, true, 100, 200), 3)
