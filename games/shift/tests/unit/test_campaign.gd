extends GodotGoTest
## The shipped levels, held to one standard: each parses, can be finished, and
## says truthfully how short its solution is. Plus the campaign arithmetic:
## wings, stars and what is unlocked.

const SLOT := "shift-test-campaign"
## Positions the par check may hold per level. The largest level needs a little
## under half a million; a level that outgrows this fails here, which is the
## prompt to make it smaller rather than the budget bigger.
const SEARCH_BUDGET := 600000

var _store: ProgressStore


func before_each() -> void:
	SaveSystem.erase(SLOT)
	_store = ProgressStore.new(SLOT)


func after_each() -> void:
	SaveSystem.erase(SLOT)


func test_there_are_six_wings_of_four_levels() -> void:
	assert_eq(Campaign.WINGS.size(), 6)
	assert_eq(Campaign.level_count(), 24)
	for number in range(1, Campaign.level_count() + 1):
		assert_true(
			FileAccess.file_exists(Campaign.level_path(number)), Campaign.level_path(number)
		)
	assert_eq(Campaign.wing_of(1), 0)
	assert_eq(Campaign.wing_of(4), 0)
	assert_eq(Campaign.wing_of(5), 1)
	assert_eq(Campaign.wing_of(24), 5)
	assert_eq(Campaign.wing_name(9), "The Pits")
	assert_false(Campaign.wing_lesson(9).is_empty())


func test_level_numbers_out_of_range_are_clamped() -> void:
	assert_eq(Campaign.level_id(0), "level_01")
	assert_eq(Campaign.level_id(-5), "level_01")
	assert_eq(Campaign.level_id(99), "level_24")
	assert_eq(Campaign.level_path(3), "res://levels/level_03.txt")


func test_every_level_parses_into_a_playable_unsolved_board() -> void:
	for number in range(1, Campaign.level_count() + 1):
		var spec := Campaign.load_level(number)
		var label := Campaign.level_id(number)
		assert_false(spec.title.is_empty(), "%s has no title" % label)
		assert_eq(Campaign.title(number), spec.title)
		assert_true(spec.puzzle.is_valid(), "%s is not a valid board" % label)
		assert_false(spec.puzzle.is_solved(), "%s starts solved" % label)
		assert_false(spec.puzzle.is_dead(), "%s starts dead" % label)
		assert_true(spec.puzzle.target_count() >= 1, label)
		assert_true(
			spec.puzzle.crate_count() >= spec.puzzle.target_count(), "%s: too few crates" % label
		)
		assert_true(spec.puzzle.size.x <= 14 and spec.puzzle.size.y <= 11, "%s is too big" % label)


func test_every_level_titles_itself_differently() -> void:
	var seen := {}
	for number in range(1, Campaign.level_count() + 1):
		var title := Campaign.title(number)
		assert_false(seen.has(title), "two levels are called %s" % title)
		seen[title] = true


func test_every_stored_solution_solves_its_level_in_exactly_par() -> void:
	for number in range(1, Campaign.level_count() + 1):
		var spec := Campaign.load_level(number)
		var label := Campaign.level_id(number)
		assert_true(spec.par > 0, "%s has no par" % label)
		assert_eq(spec.solution.length(), spec.par, "%s: par and solution disagree" % label)
		var board := spec.puzzle.clone()
		assert_eq(
			board.play(spec.solution), spec.par, "%s: a move in the solution is illegal" % label
		)
		assert_true(board.is_solved(), "%s: the stored solution does not solve it" % label)


func test_no_level_is_solved_before_its_solution_ends() -> void:
	# A solution with spare moves on the end would make par a lie.
	for number in range(1, Campaign.level_count() + 1):
		var spec := Campaign.load_level(number)
		var board := spec.puzzle.clone()
		board.play(spec.solution.left(spec.par - 1))
		assert_false(board.is_solved(), "%s is solved a move early" % Campaign.level_id(number))


func test_par_is_the_true_minimum_on_every_level() -> void:
	# The whole campaign searched from scratch: about four seconds, and the
	# only real proof that no stored par can be beaten.
	for number in range(1, Campaign.level_count() + 1):
		var spec := Campaign.load_level(number)
		var solver := Solver.solve(spec.puzzle, SEARCH_BUDGET)
		var label := Campaign.level_id(number)
		assert_eq(solver.status, Solver.Status.SOLVED, "%s: not settled within the budget" % label)
		assert_eq(solver.length(), spec.par, "%s: par is not the shortest solution" % label)


func test_no_level_is_trivial() -> void:
	# Every level asks for at least a few pushes, and the campaign as a whole
	# for real work: an errand of two moves is not a puzzle.
	var total_par := 0
	for number in range(1, Campaign.level_count() + 1):
		var spec := Campaign.load_level(number)
		var board := spec.puzzle.clone()
		board.play(spec.solution)
		assert_true(spec.par >= 7, "%s: par %d" % [Campaign.level_id(number), spec.par])
		assert_true(
			board.push_count() >= 3, "%s: only %d pushes" % [spec.title, board.push_count()]
		)
		total_par += spec.par
	assert_true(total_par >= 600, "the campaign's pars add up to %d" % total_par)


func test_each_wing_plays_with_the_mechanic_it_is_named_for() -> void:
	var needs := {
		1: [Puzzle.Kind.ICE],
		2: [Puzzle.Kind.PIT],
		3: [Puzzle.Kind.GATE, Puzzle.Kind.PLATE],
		4: [Puzzle.Kind.TELEPORTER, Puzzle.Kind.ONE_WAY],
	}
	for number in range(1, Campaign.level_count() + 1):
		var wing := Campaign.wing_of(number)
		var puzzle := Campaign.load_level(number).puzzle
		var kinds := _kinds_in(puzzle)
		if needs.has(wing):
			var found := false
			for kind: Puzzle.Kind in needs[wing]:
				found = found or kinds.has(kind)
			assert_true(found, "%s lacks its wing's mechanic" % Campaign.level_id(number))
		if wing == 0:
			assert_eq(kinds.size(), 3, "%s: the first wing is walls, floor and marks" % number)
		if wing == 5:
			assert_true(_has_coloured_crate(puzzle), "%s has no coloured crate" % number)


func test_the_last_level_mixes_the_mechanics() -> void:
	var kinds := _kinds_in(Campaign.load_level(Campaign.level_count()).puzzle)
	for kind: Puzzle.Kind in [
		Puzzle.Kind.ICE, Puzzle.Kind.PIT, Puzzle.Kind.GATE, Puzzle.Kind.TELEPORTER
	]:
		assert_true(kinds.has(kind), "the finale has no %s" % Puzzle.Kind.keys()[kind])


func test_stars_are_counted_against_par() -> void:
	assert_eq(Campaign.stars_for(0, 20), 0, "not solved")
	assert_eq(Campaign.stars_for(20, 20), 3)
	assert_eq(
		Campaign.stars_for(18, 20), 3, "under par can only be a wrong par, but it is not punished"
	)
	assert_eq(Campaign.stars_for(21, 20), 2)
	assert_eq(Campaign.stars_for(25, 20), 2)
	assert_eq(Campaign.stars_for(26, 20), 1)
	assert_eq(Campaign.stars_for(500, 20), 1, "finishing always earns one")


func test_short_levels_get_at_least_two_moves_of_slack() -> void:
	assert_eq(Campaign.two_star_limit(4), 6)
	assert_eq(Campaign.two_star_limit(8), 10)
	assert_eq(Campaign.two_star_limit(20), 25)
	assert_eq(Campaign.two_star_limit(41), 52, "a quarter, rounded up")


func test_the_first_three_levels_are_open_from_the_start() -> void:
	assert_true(Campaign.is_unlocked(1, _store))
	assert_true(Campaign.is_unlocked(2, _store))
	assert_true(Campaign.is_unlocked(3, _store))
	assert_false(Campaign.is_unlocked(4, _store))
	assert_false(Campaign.is_unlocked(24, _store))
	assert_eq(Campaign.next_unsolved(_store), 1)


func test_solving_a_level_opens_the_next_one_along() -> void:
	_store.record_completion(Campaign.level_id(1), 9, 2)
	assert_true(Campaign.is_unlocked(4, _store))
	assert_false(Campaign.is_unlocked(5, _store))
	assert_eq(Campaign.next_unsolved(_store), 2)


func test_two_levels_may_be_skipped_but_not_three() -> void:
	# 1 and 2 left unsolved, 3 and 4 solved: 5 is open, with both skips spent.
	_store.record_completion(Campaign.level_id(3), 30, 1)
	_store.record_completion(Campaign.level_id(4), 50, 1)
	assert_true(Campaign.is_unlocked(5, _store))
	assert_false(Campaign.is_unlocked(6, _store), "5 unsolved would be a third")
	_store.record_completion(Campaign.level_id(5), 9, 3)
	assert_true(Campaign.is_unlocked(6, _store))
	assert_eq(Campaign.next_unsolved(_store), 1)


func test_a_finished_campaign_points_at_its_last_level() -> void:
	for number in range(1, Campaign.level_count() + 1):
		_store.record_completion(Campaign.level_id(number), 99, 1)
	assert_eq(Campaign.next_unsolved(_store), Campaign.level_count())
	assert_true(Campaign.is_unlocked(Campaign.level_count(), _store))


func test_total_stars_adds_up_the_store() -> void:
	assert_eq(Campaign.total_stars(_store), 0)
	_store.record_completion(Campaign.level_id(1), 7, 3)
	_store.record_completion(Campaign.level_id(2), 40, 1)
	assert_eq(Campaign.total_stars(_store), 4)


func _kinds_in(puzzle: Puzzle) -> Dictionary:
	var kinds := {}
	for y in puzzle.size.y:
		for x in puzzle.size.x:
			kinds[puzzle.kind_at(Vector2i(x, y))] = true
	return kinds


func _has_coloured_crate(puzzle: Puzzle) -> bool:
	for cell in puzzle.crates():
		if puzzle.crate_colour(cell) > 0:
			return true
	return false
