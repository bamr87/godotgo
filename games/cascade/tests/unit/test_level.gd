extends GodotGoTest
## Whole rounds in the real main scene, in both modes: the menus, the pointer,
## the keyboard cursor, the input lock, winning, losing, banking, hints, and
## Surge from its first row to topping out.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const TEST_SLOT := "cascade-test-level"
const SOLUTIONS_PATH := "res://tests/solutions.txt"

var _level: Level
var _store: ScoreStore


func before_each() -> void:
	Game.reset()
	SaveSystem.erase(TEST_SLOT)
	_store = ScoreStore.new(TEST_SLOT)
	await _open(false)


func after_each() -> void:
	for action: StringName in Level.CURSOR_ACTIONS:
		Input.action_release(action)
	await free_node(_level)
	SaveSystem.erase(TEST_SLOT)
	Game.reset()


func test_the_game_boots_with_a_session_started_and_paused_behind_the_title() -> void:
	await _open(true)
	assert_eq(Game.state, Session.State.PAUSED, "started for the smoke gate, held for the menu")
	assert_true(Game.goal > 0)
	assert_eq(_level.menus.screen, Menus.SCREEN_TITLE)
	assert_eq(_level.level_number, 1, "a new player's board is the first level")
	assert_null(_level.try_pop(_level.board.legal_pops()[0]), "nothing pops behind a menu")


func test_title_to_journey_to_the_map_to_a_level() -> void:
	await _open(true)
	assert_true(_level.menus.press("journey"))
	assert_eq(_level.menus.screen, Menus.SCREEN_MAP)
	assert_false(_level.menus.has_button("level_2"), "nothing beaten yet")
	assert_true(_level.menus.press("level_1"))
	assert_false(_level.menus.is_open())
	assert_true(Game.is_playing())
	assert_eq(Game.mode, Game.MODE_JOURNEY)
	assert_eq(_level.level_number, 1)


func test_title_to_surge() -> void:
	await _open(true)
	assert_true(_level.menus.press("surge"))
	assert_false(_level.menus.is_open())
	assert_true(Game.is_playing())
	assert_eq(Game.mode, Game.MODE_SURGE)
	assert_not_null(_level.surge)


func test_journey_resumes_at_the_first_level_without_a_star() -> void:
	_store.record_level(LevelBuilder.level_id(1), 500, 2, 1)
	_store.record_level(LevelBuilder.level_id(2), 500, 1, 1)
	await _open(false)
	assert_eq(_level.level_number, 3)
	await _open(false, 5)
	assert_eq(_level.level_number, 5, "an explicit starting level wins")


func test_small_boards_are_drawn_large_and_big_ones_still_fit() -> void:
	assert_eq(Level.cell_size_for(Vector2i(8, 6)), Vector2i(62, 2))
	assert_eq(Level.cell_size_for(Vector2i(10, 9)), Vector2i(44, 4))
	assert_eq(Level.cell_size_for(LevelBuilder.MAX_SIZE), Vector2i(44, 4))
	assert_eq(Level.cell_size_for(Level.SURGE_SIZE), Vector2i(44, 4))
	assert_eq(Level.cell_size_for(Vector2i(20, 15)), Vector2i(32, 2), "the fallback")


func test_every_board_and_its_frame_sit_inside_the_play_area() -> void:
	for number in range(1, LevelBuilder.level_count() + 1):
		_level.load_level(number)
		_assert_board_fits(LevelBuilder.level_id(number))
	_level.start_surge(4242)
	_assert_board_fits("surge")


func test_a_click_pops_the_group_under_the_pointer() -> void:
	var cell := _level.board.legal_pops()[0]
	var expected := _level.board.preview(cell)
	_click(_level.screen_point_of(cell))
	assert_eq(Game.pops, 1)
	assert_eq(Game.score, expected.score)
	assert_eq(_level.cursor, cell, "the click put the cursor there too")


func test_a_click_off_the_board_pops_nothing() -> void:
	_click(Vector2(50.0, 300.0))
	_click(Vector2(955.0, 535.0))
	assert_eq(Game.pops, 0)
	assert_eq(_level.sounds.play_count(&"deny"), 0, "missing the board is not a mistake")


func test_the_pointer_moves_the_cursor_and_the_preview_follows() -> void:
	var cell := _level.board.legal_pops()[1]
	_move(_level.screen_point_of(cell))
	assert_eq(_level.cursor, cell)
	var expected := _level.board.preview(cell)
	assert_eq(_level.hud.preview_text(), HUD.format_preview(expected))
	for member: Vector2i in _level.board.group_at(cell):
		assert_eq(_level.board_view.mark_at(member), Tile.Mark.GROUP)
	assert_eq(Game.pops, 0, "looking is free")


func test_the_preview_never_promises_more_than_the_pop_pays() -> void:
	for number: int in [3, 5, 11, 16]:
		_level.load_level(number)
		for step in 3:
			var cells := _level.board.legal_pops()
			if cells.is_empty() or not Game.is_playing():
				break
			var cell := cells[cells.size() - 1]
			_move(_level.screen_point_of(cell))
			var promised := _level.board.preview(cell)
			assert_eq(_level.hud.preview_text(), HUD.format_preview(promised))
			var before := Game.score
			var result := _level.try_pop(cell)
			assert_eq(result.score, promised.score, LevelBuilder.level_id(number))
			assert_eq(result.chain(), promised.chain())
			assert_true(Game.score - before >= promised.score, "bonuses only ever add")
			_level.board_view.finish_animation()


func test_the_arrows_step_the_cursor_and_hold_at_the_edge() -> void:
	_level.move_cursor_to(Vector2i(0, 0))
	_tap(&"move_right")
	_tap(&"move_down")
	assert_eq(_level.cursor, Vector2i(1, 1))
	assert_true(_level.sounds.play_count(&"move") >= 1, "a step ticks")
	_tap(&"move_left")
	_tap(&"move_left")
	_tap(&"move_up")
	_tap(&"move_up")
	assert_eq(_level.cursor, Vector2i(0, 0), "clamped, not wrapped")


func test_a_held_direction_repeats_like_a_key_does() -> void:
	_level.move_cursor_to(Vector2i(0, 0))
	Input.action_press(&"move_right")
	_press(&"move_right")
	assert_eq(_level.cursor, Vector2i(1, 0), "the first step is immediate")
	await tree.create_timer(Level.REPEAT_DELAY + Level.REPEAT_RATE * 3.0).timeout
	assert_true(_level.cursor.x >= 3, "held for a while, moved to %s" % _level.cursor)
	Input.action_release(&"move_right")
	_release(&"move_right")
	var rested := _level.cursor
	await tree.create_timer(Level.REPEAT_RATE * 3.0).timeout
	assert_eq(_level.cursor, rested, "released, it stops")


func test_the_pop_key_takes_the_group_under_the_cursor() -> void:
	var cell := _level.board.legal_pops()[0]
	_level.move_cursor_to(cell)
	_press(&"pop")
	assert_eq(Game.pops, 1)


func test_a_second_pop_is_refused_until_the_board_has_settled() -> void:
	var cells := _level.board.legal_pops()
	assert_not_null(_level.try_pop(cells[0]))
	assert_false(_level.board_view.is_idle())
	assert_null(_level.try_pop(_level.board.legal_pops()[0]), "tiles are still moving")
	assert_eq(Game.pops, 1)
	await _settle()
	assert_not_null(_level.try_pop(_level.board.legal_pops()[0]))
	assert_eq(Game.pops, 2)
	assert_eq(_level.board_view.resyncs, 0)


func test_a_pop_that_cannot_happen_changes_nothing_and_says_so() -> void:
	_show("ab\nba")
	_level.move_cursor_to(Vector2i(0, 0))
	_press(&"pop")
	assert_eq(Game.pops, 0)
	assert_eq(Game.moves_left, Game.moves_limit)
	assert_eq(_level.sounds.play_count(&"deny"), 1)


func test_winning_a_level_records_it_and_opens_the_next() -> void:
	_level.load_level(2)
	for cell: Vector2i in _solution("fat_stacks"):
		assert_not_null(_level.try_pop(cell))
		_level.board_view.finish_animation()
	assert_true(Game.objective_complete())
	if Game.is_playing():
		assert_true(_level.bank())
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.stars(), 3)
	assert_eq(_store.stars("fat_stacks"), 3, "recorded the moment it was won")
	assert_eq(_store.best_score("fat_stacks"), Game.score)
	assert_true(_store.is_unlocked(3))
	assert_eq(_level.sounds.play_count(&"win"), 1)
	_level.show_result()
	assert_eq(_level.menus.screen, Menus.SCREEN_COMPLETE)
	assert_true(_level.menus.lines().has("Score %d" % Game.score))
	assert_true(_level.menus.lines().has("New best!"))
	assert_true(_level.menus.press("next"))
	assert_eq(_level.level_number, 3)
	assert_true(Game.is_playing())
	assert_eq(Game.score, 0)


func test_the_result_panel_opens_by_itself_once_the_last_pop_has_landed() -> void:
	_show("aab\naab")
	Game.advance(Game.goal)
	_level.try_pop(Vector2i(0, 0))
	assert_true(Game.is_playing(), "a pair is still on the board")
	await _settle()
	_level.try_pop(Vector2i(0, 0))
	assert_eq(Game.state, Session.State.WON, "the board ran dry with the objective met")
	assert_false(_level.menus.is_open(), "not before the pop has been seen")
	await tree.create_timer(Level.RESULT_DELAY + 1.0).timeout
	assert_eq(_level.menus.screen, Menus.SCREEN_COMPLETE)


func test_next_is_refused_until_the_level_is_won() -> void:
	assert_false(_level.next_level())
	assert_eq(_level.level_number, 1)
	_press(&"next_level")
	assert_true(Game.is_playing(), "nothing to bank yet either")


func test_the_next_level_key_banks_a_met_objective() -> void:
	var cell := _level.board.legal_pops()[0]
	_level.try_pop(cell)
	Game.advance(Game.goal)
	var moves_left := Game.moves_left
	var before := Game.score
	_press(&"next_level")
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.score, before + moves_left * Objective.MOVE_BONUS)


func test_running_out_of_moves_loses_and_the_level_can_be_retried() -> void:
	_level.load_level(9)
	var opening := LevelBuilder.to_text(_level.board)
	Game.moves_left = 1
	var cells := _level.board.legal_pops()
	_level.try_pop(cells[cells.size() - 1])
	assert_eq(Game.state, Session.State.LOST)
	assert_true(_store.has_record("scatter"))
	assert_eq(_store.stars("scatter"), 0)
	assert_false(_store.is_unlocked(10), "a loss unlocks nothing")
	assert_eq(_level.sounds.play_count(&"lose"), 1)
	_level.show_result()
	assert_eq(_level.menus.screen, Menus.SCREEN_FAILED)
	assert_true(_level.menus.lines().has("OUT OF MOVES"))
	assert_true(_level.menus.press("retry"))
	assert_true(Game.is_playing())
	assert_eq(LevelBuilder.to_text(_level.board), opening, "the same seeded board again")
	assert_eq(Game.moves_left, LevelBuilder.moves_for(9))


func test_a_jammed_board_short_of_the_objective_loses_as_stuck() -> void:
	_show("aab\ncdc")
	_level.try_pop(Vector2i(0, 0))
	assert_true(_level.board.is_stuck())
	assert_eq(Game.state, Session.State.LOST)
	_level.show_result()
	assert_true(_level.menus.lines().has("NO POPS LEFT"))


func test_restart_is_a_genuine_retry_of_the_same_board() -> void:
	for number: int in [1, 9, 16]:
		_level.load_level(number)
		var opening := LevelBuilder.to_text(_level.board)
		_level.try_pop(_level.board.legal_pops()[0])
		_press(&"restart")
		assert_eq(LevelBuilder.to_text(_level.board), opening, LevelBuilder.level_id(number))
		assert_eq(Game.pops, 0)
		assert_true(_level.board_view.matches_board())


func test_pause_holds_the_round_and_resumes_it() -> void:
	_press(&"pause")
	assert_eq(Game.state, Session.State.PAUSED)
	assert_eq(_level.menus.screen, Menus.SCREEN_PAUSE)
	assert_null(_level.try_pop(_level.board.legal_pops()[0]))
	_press(&"pause")
	assert_true(Game.is_playing())
	assert_false(_level.menus.is_open())
	_level.toggle_pause()
	assert_true(_level.menus.press("resume"))
	assert_true(Game.is_playing())


func test_the_pause_menu_restarts_and_leads_to_the_map() -> void:
	_level.try_pop(_level.board.legal_pops()[0])
	_level.board_view.finish_animation()
	_level.toggle_pause()
	assert_true(_level.menus.press("retry"))
	assert_true(Game.is_playing())
	assert_eq(Game.pops, 0)
	_level.toggle_pause()
	assert_true(_level.menus.press("map"))
	assert_eq(_level.menus.screen, Menus.SCREEN_MAP)
	assert_true(_level.menus.press("back"))
	assert_eq(_level.menus.screen, Menus.SCREEN_TITLE)


func test_escape_and_the_pads_cancel_button_back_out_of_the_map() -> void:
	_level.open_map()
	_press(&"pause")
	assert_eq(_level.menus.screen, Menus.SCREEN_TITLE)
	_level.open_map()
	_press(&"ui_cancel")
	assert_eq(_level.menus.screen, Menus.SCREEN_TITLE)
	_press(&"pause")
	assert_eq(_level.menus.screen, Menus.SCREEN_TITLE, "there is nothing behind the title")
	assert_false(Game.is_playing())


func test_the_hint_is_the_solvers_pick_and_any_input_dismisses_it() -> void:
	_level.load_level(4)
	var expected := Solver.best_move(_level.board, Game.objective, Game.progress)
	assert_eq(_level.show_hint(), expected)
	for member: Vector2i in _level.board.group_at(expected):
		assert_eq(_level.board_view.mark_at(member), Tile.Mark.HINT)
	assert_eq(_level.hud.preview_text(), HUD.format_preview(_level.board.preview(expected)))
	_tap(&"move_left")
	assert_ne(_level.board_view.mark_at(expected), Tile.Mark.HINT, "moving the cursor clears it")


func test_the_hint_key_asks_for_it() -> void:
	_press(&"hint")
	var expected := _level.hint_cell()
	assert_eq(_level.board_view.mark_at(expected), Tile.Mark.HINT)


func test_the_hint_lights_up_by_itself_after_a_quiet_spell() -> void:
	_level.hint_delay = 0.2
	var expected := _level.hint_cell()
	await tree.create_timer(0.6).timeout
	assert_eq(_level.board_view.mark_at(expected), Tile.Mark.HINT)


func test_meeting_the_objective_is_heard_once() -> void:
	_level.try_pop(_level.board.legal_pops()[0])
	Game.advance(Game.goal)
	Game.advance(1)
	assert_eq(_level.sounds.play_count(&"target"), 1)


func test_a_chain_is_heard_and_felt_link_by_link() -> void:
	_show("bcbcbcb\na1wcbc*\nbcbcbcb")
	var result := _level.try_pop(Vector2i(0, 1))
	assert_eq(result.chain(), 4)
	var shook := false
	var sprayed := false
	for i in 900:
		await tree.process_frame
		shook = shook or _level.shake.is_active()
		sprayed = sprayed or _level.get_node(^"World/Effects").get_child_count() > 0
		if _level.board_view.is_idle():
			break
	assert_eq(_level.sounds.play_count(&"pop"), 1)
	assert_eq(_level.sounds.play_count(&"bomb"), 1)
	assert_eq(_level.sounds.play_count(&"line"), 1)
	assert_eq(_level.sounds.play_count(&"prism"), 1)
	assert_eq(_level.sounds.play_count(&"chain"), 3, "every link after the first rings the note")
	assert_eq(_level.chain_pitches.size(), 3)
	assert_almost_eq(_level.chain_pitches[0], 1.0, 0.0001, "the first as it was generated")
	assert_true(_level.chain_pitches[1] > _level.chain_pitches[0], "and each one higher")
	assert_true(_level.chain_pitches[2] > _level.chain_pitches[1])
	assert_true(shook, "blasts shake the board")
	assert_true(sprayed, "and throw particles")


func test_a_long_chain_is_called_out_by_name() -> void:
	_show("bcbcbcb\na1wcbc*\nbcbcbcb")
	_level.try_pop(Vector2i(0, 1))
	var called := false
	for i in 900:
		await tree.process_frame
		for child in _level.get_node(^"World/Effects").get_children():
			called = called or (child is Label and (child as Label).text == "CHAIN x4!")
		if _level.board_view.is_idle():
			break
	assert_true(called)


func test_a_plain_pop_rings_no_chain_note_and_the_next_pop_starts_the_climb_again() -> void:
	_show("aabb\naabb\ncdcd")
	_level.try_pop(Vector2i(0, 0))
	await _settle()
	assert_eq(_level.sounds.play_count(&"chain"), 0)
	assert_eq(_level.chain_pitches.size(), 0)
	_show("bcbcbcb\na1wcbc*\nbcbcbcb")
	_level.try_pop(Vector2i(0, 1))
	await _settle()
	var first := _level.chain_pitches.duplicate()
	_show("ccbcb\na1bcb")
	_level.try_pop(Vector2i(0, 1))
	await _settle()
	assert_eq(first.size(), 3)
	assert_eq(_level.chain_pitches.size(), 1, "the list belongs to the pop being played")
	assert_almost_eq(_level.chain_pitches[0], 1.0, 0.0001, "a new chain starts from the bottom")


func test_the_chain_pitch_climbs_a_pentatonic_scale_and_tops_out() -> void:
	assert_almost_eq(Level.chain_pitch(2), 1.0)
	assert_almost_eq(Level.chain_pitch(3), pow(2.0, 2.0 / 12.0))
	assert_almost_eq(Level.chain_pitch(6), pow(2.0, 9.0 / 12.0))
	assert_almost_eq(Level.chain_pitch(7), 2.0, 0.0001, "the sixth note is the octave")
	var previous := 0.0
	for link in range(2, 2 + Level.CHAIN_TOP_STEP + 1):
		var pitch := Level.chain_pitch(link)
		assert_true(pitch > previous, "link %d did not rise: %f" % [link, pitch])
		previous = pitch
	assert_almost_eq(
		Level.chain_pitch(50), previous, 0.0001, "a very long chain holds the top note"
	)
	assert_almost_eq(Level.chain_pitch(1), 1.0, 0.0001, "the first link has no chain note to bend")
	assert_true(previous <= 4.0, "two octaves is as far as the note is stretched")


func test_meeting_the_objective_is_announced_in_the_panel_not_over_the_board() -> void:
	_level.try_pop(_level.board.legal_pops()[0])
	Game.advance(Game.goal)
	assert_true(_level.hud.objective_banner_shown())
	for child in _level.get_node(^"World/Effects").get_children():
		if child is Label:
			assert_ne((child as Label).text, HUD.OBJECTIVE_MET, "no banner across the board frame")


func test_a_new_special_and_broken_blockers_are_heard() -> void:
	_show("#aaaaaA\nbcbcbcb")
	_level.try_pop(Vector2i(1, 0))
	await _settle()
	assert_eq(_level.sounds.play_count(&"pop_big"), 1, "a group of five is a big pop")
	assert_eq(_level.sounds.play_count(&"stone"), 1)
	assert_eq(_level.sounds.play_count(&"ice"), 1)
	assert_eq(_level.sounds.play_count(&"special"), 1)
	assert_eq(_level.sounds.play_count(&"fall"), 0, "nothing had anywhere to fall")


func test_the_shake_dies_away_and_leaves_the_board_exactly_in_place() -> void:
	_level.shake.add(1.0)
	await tree.process_frame
	await tree.create_timer(1.2).timeout
	assert_false(_level.shake.is_active())
	assert_eq((_level.get_node(^"World") as Node2D).position, Vector2.ZERO)


func test_surge_opens_with_rows_drawn_from_its_seed() -> void:
	_level.start_surge(4242)
	assert_eq(Game.mode, Game.MODE_SURGE)
	assert_true(Game.is_playing())
	assert_eq(_level.board.size, Level.SURGE_SIZE)
	assert_eq(_level.board.remaining(), Surge.START_ROWS * Level.SURGE_SIZE.x)
	for i in Surge.START_ROWS:
		var y := Level.SURGE_SIZE.y - Surge.START_ROWS + i
		for x in Level.SURGE_SIZE.x:
			var planned := Surge.plan_row(4242, i, Level.SURGE_SIZE.x)[x]
			assert_eq(_level.board.value_at(Vector2i(x, y)), planned, "row %d" % i)
	assert_true(_level.board_view.show_limit)
	assert_true(_level.board_view.matches_board())
	assert_eq(_level.hud.mode_text(), "SURGE  seed 4242")


func test_the_same_seed_is_the_same_run_and_restart_keeps_it() -> void:
	_level.start_surge(777)
	var opening := LevelBuilder.to_text(_level.board)
	_level.push_row()
	_level.board_view.finish_animation()
	var after_one := LevelBuilder.to_text(_level.board)
	_level.restart()
	assert_eq(_level.surge.seed_value, 777)
	assert_eq(LevelBuilder.to_text(_level.board), opening)
	_level.push_row()
	assert_eq(LevelBuilder.to_text(_level.board), after_one, "row for row")
	_level.start_surge(778)
	assert_ne(LevelBuilder.to_text(_level.board), opening)


func test_a_run_with_no_seed_given_picks_one() -> void:
	_level.start_surge()
	assert_true(_level.surge.seed_value > 0)


func test_the_clock_pushes_a_row_when_it_runs_out() -> void:
	_level.start_surge(4242)
	var before := _level.board.remaining()
	_level.surge.time_to_row = 0.05
	await _until(func() -> bool: return Game.rows >= 1)
	assert_eq(Game.rows, 1)
	assert_eq(_level.board.remaining(), before + Level.SURGE_SIZE.x)
	assert_eq(_level.sounds.play_count(&"row"), 1)
	assert_false(_level.surge.is_due(), "and the countdown started again")
	await _settle()
	assert_true(_level.board_view.matches_board())
	assert_eq(_level.board_view.resyncs, 0)


func test_a_row_waits_for_a_pop_to_finish_landing() -> void:
	_level.start_surge(4242)
	assert_not_null(_level.try_pop(_level.board.legal_pops()[0]))
	_level.surge.time_to_row = 0.0
	await tree.process_frame
	assert_false(_level.board_view.is_idle())
	assert_eq(Game.rows, 0, "the board is busy")
	await _until(func() -> bool: return Game.rows >= 1)
	assert_eq(Game.rows, 1)


func test_calling_a_row_early_pays() -> void:
	_level.start_surge(4242)
	_press(&"raise")
	assert_eq(Game.rows, 1)
	assert_eq(Game.score, Surge.RAISE_POINTS)
	assert_false(_level.raise_row(), "not while the last one is still sliding in")
	_level.load_level(1)
	assert_false(_level.raise_row(), "and never in Journey")


func test_a_chain_freezes_the_rise() -> void:
	_level.start_surge(4242)
	_show("bcbcbcb\na1wcbc*\nbcbcbcb")
	_level.try_pop(Vector2i(0, 1))
	assert_almost_eq(_level.surge.freeze_left, 3.0 * Surge.FREEZE_PER_LINK, 0.05)
	assert_eq(_level.sounds.play_count(&"freeze"), 1)
	assert_eq(Game.moves_left, 0, "Surge has no move budget to spend")


func test_a_plain_pop_earns_no_freeze() -> void:
	_level.start_surge(4242)
	_show("aabb\naabb\ncdcd")
	_level.try_pop(Vector2i(0, 0))
	assert_almost_eq(_level.surge.freeze_left, 0.0)
	assert_eq(_level.sounds.play_count(&"freeze"), 0)


func test_emptying_the_surge_board_pays_and_buys_time() -> void:
	_level.start_surge(4242)
	_show("aa")
	_level.try_pop(Vector2i(0, 0))
	assert_eq(Game.score, 2 + Level.SURGE_CLEAR_BONUS)
	assert_almost_eq(_level.surge.freeze_left, Surge.MAX_FREEZE, 0.05)
	assert_true(Game.is_playing(), "an empty board is not an ending here")


func test_a_surge_board_with_nothing_to_pop_is_fed_at_once() -> void:
	_level.start_surge(4242)
	_show("....\n....\nabab\nbaba")
	assert_true(_level.board.is_stuck())
	await _until(func() -> bool: return Game.rows >= 1)
	assert_true(Game.rows >= 1, "the mode cannot jam")
	assert_true(Game.is_playing())


func test_the_keyboard_cursor_rides_up_with_its_tile() -> void:
	_level.start_surge(4242)
	_level.move_cursor_to(Vector2i(3, 9))
	var value := _level.board.value_at(_level.cursor)
	_level.push_row()
	assert_eq(_level.cursor, Vector2i(3, 8))
	assert_eq(_level.board.value_at(_level.cursor), value, "still on the same tile")


func test_a_column_near_the_line_raises_the_alarm_once() -> void:
	_level.start_surge(4242)
	_level.surge.freeze(Surge.MAX_FREEZE)
	while _level.board.tallest_column() < Level.SURGE_SIZE.y - 1:
		_level.push_row()
		_level.board_view.finish_animation()
	await tree.process_frame
	await tree.process_frame
	assert_true(_level.board_view.danger)
	assert_eq(_level.sounds.play_count(&"warn"), 1)
	assert_true(_level.hud.surge_text().begins_with("DANGER"))
	await tree.process_frame
	assert_eq(_level.sounds.play_count(&"warn"), 1, "once, not every frame")


func test_topping_out_ends_the_run_and_files_the_score() -> void:
	_level.start_surge(4242)
	_level.try_pop(_level.board.legal_pops()[0])
	_level.board_view.finish_animation()
	var score := Game.score
	assert_true(score > 0)
	for i in Level.SURGE_SIZE.y + 2:
		if not Game.is_playing():
			break
		_level.push_row()
		_level.board_view.finish_animation()
	assert_eq(Game.state, Session.State.LOST)
	assert_true(Game.rows > 0)
	assert_eq(_store.surge_best(), score)
	assert_eq(_store.surge_scores()[0][ScoreStore.KEY_SEED], 4242)
	_level.show_result()
	assert_eq(_level.menus.screen, Menus.SCREEN_SURGE_OVER)
	assert_true(_level.menus.lines().has("Score %d" % score))
	assert_true(_level.menus.lines().has("New high score!"))
	assert_true(_level.menus.press("retry"))
	assert_true(Game.is_playing())
	assert_eq(_level.surge.seed_value, 4242)
	assert_eq(Game.rows, 0)


func test_a_run_that_scored_nothing_is_not_filed() -> void:
	_level.start_surge(4242)
	for i in Level.SURGE_SIZE.y + 2:
		if not Game.is_playing():
			break
		_level.push_row()
		_level.board_view.finish_animation()
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(_store.surge_scores().size(), 0)
	_level.show_result()
	assert_false(_level.menus.lines().has("New high score!"))


func test_the_surge_results_lead_back_to_the_title() -> void:
	_level.start_surge(4242)
	while Game.is_playing():
		_level.push_row()
		_level.board_view.finish_animation()
	_level.show_result()
	assert_true(_level.menus.press("title"))
	assert_eq(_level.menus.screen, Menus.SCREEN_TITLE)
	assert_true(_level.menus.press("journey"))
	assert_true(_level.menus.press("level_1"))
	assert_eq(Game.mode, Game.MODE_JOURNEY)
	assert_null(_level.surge)
	assert_false(_level.board_view.show_limit)
	assert_true(Game.is_playing())


## Builds a fresh main scene. [param starting] overrides where Journey opens.
func _open(on_title: bool, starting: int = 0) -> void:
	if _level != null:
		await free_node(_level)
	_level = MAIN_SCENE.instantiate() as Level
	_level.open_on_title = on_title
	_level.hint_delay = 0.0
	_level.starting_level = starting
	_level.score_store = _store
	add_node(_level)
	await tree.process_frame


## Puts an inline board on screen in place of the one the round opened with.
func _show(text: String) -> void:
	_level.board = LevelBuilder.from_text(text)
	_level.board_view.render(_level.board)
	_level.move_cursor_to(Vector2i.ZERO)


func _assert_board_fits(what: String) -> void:
	var view := _level.board_view
	var frame := Rect2(view.position, view.board_size()).grow(BoardView.FRAME_MARGIN)
	assert_true(
		Level.BOARD_AREA.encloses(frame), "%s: %s leaves %s" % [what, frame, Level.BOARD_AREA]
	)
	assert_true(view.matches_board(), what)


func _move(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_level._unhandled_input(motion)


func _click(point: Vector2) -> void:
	_move(point)
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	button.position = point
	button.global_position = point
	_level._unhandled_input(button)


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	_level._unhandled_input(event)


func _release(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = false
	_level._unhandled_input(event)


func _tap(action: StringName) -> void:
	_press(action)
	_release(action)


func _settle() -> void:
	await _until(func() -> bool: return _level.board_view.is_idle())


func _until(done: Callable) -> void:
	for i in 900:
		await tree.process_frame
		if done.call():
			return
	fail("waited 900 frames for something that never happened")


func _solution(id: String) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for line: String in FileAccess.get_file_as_string(SOLUTIONS_PATH).split("\n", false):
		var parts := line.split(" ", false)
		if parts[0] != id:
			continue
		for i in range(2, parts.size()):
			var pair := parts[i].split(",")
			cells.append(Vector2i(int(pair[0]), int(pair[1])))
	return cells
