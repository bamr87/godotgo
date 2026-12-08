extends GodotGoTest
## The real main scene, driven the way a player drives it: moves in; board,
## HUD, hints, stuck warnings and the save file out.
##
## The scene's own [ProgressStore] is swapped for a scratch slot before
## anything can be solved, so a test run never rewrites the records of whoever
## is actually playing this game.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const SLOT := "shift-test-level"
const R := Puzzle.RIGHT
const L := Puzzle.LEFT
## Wedges level 1's only crate into the bottom-left corner.
const LEVEL_1_INTO_THE_CORNER := "LLLRRUULLLDD"

var _level: Level


func before_each() -> void:
	Game.reset()
	SaveSystem.erase(SLOT)
	_level = add_scene(MAIN_SCENE) as Level
	await tree.process_frame
	_level.progress_store = ProgressStore.new(SLOT)
	# Counts are asserted move by move here, faster than any hand could play,
	# so the bank's guard against one sound retriggering is switched off.
	_level.sounds.min_interval = 0.0
	_level.open_level(1)


func after_each() -> void:
	for action in InputMap.get_actions():
		Input.action_release(action)
	await free_node(_level)
	SaveSystem.erase(SLOT)
	Game.reset()


## Plays move letters through the scene, as fast as a held key.
func play(letters: String) -> void:
	for letter in letters:
		var dir := Puzzle.DIRECTION_LETTERS.find(letter)
		assert_true(_level.try_move(Puzzle.DIRECTIONS[dir]), "move %s was refused" % letter)


## Presses and releases an action the way the OS would, so _unhandled_input is
## exercised and the hold-to-repeat sees the key come up again.
func tap(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await tree.process_frame


func settle() -> void:
	for i in 240:
		if not _level.board.is_busy():
			return
		await tree.process_frame
	fail("the board never settled")


func test_the_scene_boots_into_a_round_on_a_level() -> void:
	assert_true(Game.is_playing())
	assert_eq(Game.level_number, 1)
	assert_eq(Game.par, _level.spec.par)
	assert_eq(Game.goal, 1)
	assert_eq(_level.hud.title_text(), "SHIFT")
	assert_eq(_level.hud.level_text(), "1/24  First Push")
	assert_eq(_level.hud.wing_text(), "LOADING DOCK")
	assert_eq(_level.hud.par_text(), "7")
	assert_eq(_level.hud.best_text(), "-")
	assert_eq(_level.hud.moves_text(), "0")
	assert_eq(_level.hud.targets_text(), "0 / 1")
	assert_eq(_level.hud.stars_lit(), 3)
	assert_eq(_level.hud.message_text(), Campaign.wing_lesson(1), "the wing's one-line lesson")
	assert_false(_level.select.is_open())


func test_no_round_in_this_game_has_a_countdown() -> void:
	assert_eq(Game.time_limit, 0.0)
	_level.open_level(24)
	assert_eq(Game.time_limit, 0.0)


func test_there_is_no_physics_node_anywhere_in_the_scene() -> void:
	_level.open_level(24)
	play("DR")
	_level.open_select()
	for node in _descendants(_level):
		assert_false(node is CollisionObject2D, "%s is a physics body" % node.name)
		assert_false(node is CollisionShape2D, "%s is a collision shape" % node.name)
		assert_false(node is CollisionPolygon2D, "%s is a collision shape" % node.name)
		assert_false(node is RayCast2D, "%s is a physics query" % node.name)
		assert_false(node is TileMapLayer, "%s is a tilemap" % node.name)


func test_a_move_reaches_the_session_the_hud_and_the_board() -> void:
	assert_true(_level.try_move(L))
	assert_eq(Game.moves, 1)
	assert_eq(_level.hud.moves_text(), "1")
	await settle()
	assert_eq(_level.board.mover_cell(), _level.puzzle.player)
	assert_true(_level.try_move(L), "into the crate")
	assert_eq(Game.pushes, 1)
	assert_eq(_level.hud.pushes_text(), "1")
	assert_eq(_level.sounds.play_count(&"push"), 1)


func test_a_refused_move_counts_for_nothing() -> void:
	assert_true(_level.try_move(R))
	assert_false(_level.try_move(R), "that is the wall")
	assert_eq(Game.moves, 1)
	assert_eq(_level.puzzle.move_count(), 1)
	assert_eq(_level.sounds.play_count(&"bump"), 1)


func test_undo_and_redo_keep_the_session_in_step() -> void:
	play("LL")
	assert_true(_level.undo_move())
	assert_eq(Game.moves, 1)
	assert_eq(Game.pushes, 0)
	assert_eq(_level.board.crate_cells(), _level.puzzle.crates())
	assert_true(_level.redo_move())
	assert_eq(Game.moves, 2)
	assert_eq(Game.pushes, 1)
	assert_false(_level.redo_move(), "nothing left to redo")
	assert_eq(_level.sounds.play_count(&"undo"), 2)


func test_restart_rewinds_and_redo_walks_forward_again() -> void:
	play("LL")
	_level.restart_level()
	assert_eq(Game.moves, 0)
	assert_true(Game.is_playing())
	assert_eq(_level.board.mover_cell(), _level.puzzle.player)
	assert_true(_level.redo_move(), "a restart by accident is not the end of the attempt")
	assert_eq(Game.moves, 1)


func test_solving_wins_the_round_and_records_it() -> void:
	play(_level.spec.solution)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(_level.progress_store.best_moves("level_01"), 7)
	assert_eq(_level.progress_store.stars("level_01"), 3)
	assert_true(_level.hud.is_solved_panel_visible())
	assert_eq(_level.hud.solved_text(), "7 moves, par 7")
	assert_eq(_level.hud.solved_stars(), 3)
	assert_eq(_level.hud.solved_best_text(), "New best!")
	assert_eq(_level.hud.best_text(), "7  ***")
	assert_eq(_level.sounds.play_count(&"solved"), 1)
	assert_false(_level.try_move(R), "a solved board takes no more moves")
	assert_false(_level.undo_move())


func test_a_slower_solve_earns_fewer_stars_and_does_not_replace_a_better_one() -> void:
	play(_level.spec.solution)
	_level.restart_level()
	play("RL" + "RL" + "RL" + _level.spec.solution)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(_level.hud.solved_stars(), 1, "thirteen moves against a par of seven")
	assert_eq(_level.hud.solved_best_text(), "")
	assert_eq(_level.progress_store.best_moves("level_01"), 7)
	assert_eq(_level.progress_store.stars("level_01"), 3)


func test_next_level_is_refused_until_the_board_is_solved() -> void:
	assert_false(_level.next_level())
	assert_eq(_level.level_number, 1)
	play(_level.spec.solution)
	assert_true(_level.next_level())
	assert_eq(_level.level_number, 2)
	assert_true(Game.is_playing())
	assert_eq(Game.moves, 0)
	assert_eq(_level.hud.level_text(), "2/24  Pillars")
	assert_false(_level.hud.is_solved_panel_visible())


func test_restarting_a_solved_level_starts_a_new_round() -> void:
	play(_level.spec.solution)
	_level.restart_level()
	assert_true(Game.is_playing())
	assert_eq(Game.moves, 0)
	assert_false(_level.hud.is_solved_panel_visible())
	assert_false(_level.puzzle.is_solved())


func test_after_the_last_level_the_campaign_goes_to_the_level_select() -> void:
	_level.open_level(Campaign.level_count())
	play(_level.spec.solution)
	assert_eq(Game.state, Session.State.WON)
	assert_true(_level.next_level())
	assert_true(_level.select.is_open())
	assert_eq(_level.level_number, Campaign.level_count())


func test_every_level_fits_beside_the_hud() -> void:
	var view := _level.get_viewport_rect().size
	for number in range(1, Campaign.level_count() + 1):
		_level.open_level(number)
		var origin := _level.board.rest_position
		var extent := _level.board.board_size()
		assert_true(Level.CELL_SIZES.has(_level.board.cell_size), "level %d" % number)
		assert_true(origin.x >= HUD.COLUMN_WIDTH, "level %d runs under the HUD" % number)
		assert_true(origin.y >= 0.0, "level %d runs off the top" % number)
		assert_true(origin.x + extent.x <= view.x, "level %d runs off the right" % number)
		assert_true(origin.y + extent.y <= view.y, "level %d runs off the bottom" % number)
		assert_eq(_level.board.mover_cell(), _level.puzzle.player, "level %d" % number)


func test_a_move_asked_for_mid_animation_waits_its_turn() -> void:
	_level.request_move(L)
	assert_eq(Game.moves, 1)
	assert_true(_level.board.is_busy())
	_level.request_move(L)
	assert_eq(Game.moves, 1, "held, not made and not dropped")
	await settle()
	await tree.process_frame
	await tree.process_frame
	assert_eq(Game.moves, 2)
	await settle()
	assert_eq(_level.board.mover_cell(), _level.puzzle.player)


func test_the_keys_reach_the_board() -> void:
	await tap(&"move_left")
	assert_eq(Game.moves, 1)
	await settle()
	await tap(&"move_left")
	assert_eq(Game.moves, 2)
	await tap(&"undo")
	assert_eq(Game.moves, 1)
	await tap(&"redo")
	assert_eq(Game.moves, 2)
	await tap(&"restart")
	assert_eq(Game.moves, 0)
	await tap(&"hint")
	assert_eq(Game.hints, 1)


func test_a_held_direction_repeats() -> void:
	_level.repeat_delay = 0.05
	_level.repeat_interval = 0.02
	Input.action_press(&"move_right")
	var event := InputEventAction.new()
	event.action = &"move_right"
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await tree.create_timer(0.6).timeout
	Input.action_release(&"move_right")
	# One cell to the wall on the right, then the key keeps asking and the wall
	# keeps refusing: exactly one move, however long it is held.
	assert_eq(Game.moves, 1)
	assert_true(_level.sounds.play_count(&"bump") >= 1, "it did keep trying")


func test_a_click_on_the_board_steps_towards_it() -> void:
	var mover := _level.puzzle.player
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	# The OS reports a click in window pixels and the viewport stretches it onto
	# the canvas, so a test has to hand it over in window pixels as well.
	var on_canvas := _level.board.to_global(_level.board.cell_center(mover + Vector2i(0, -1)))
	click.position = _level.get_viewport().get_final_transform() * on_canvas
	click.global_position = click.position
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	await tree.process_frame
	assert_eq(_level.puzzle.player, mover + Vector2i(0, -1))
	assert_eq(Game.moves, 1)


func test_a_click_on_a_solved_board_moves_on() -> void:
	play(_level.spec.solution)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(10, 10)
	Input.parse_input_event(click)
	Input.flush_buffered_events()
	await tree.process_frame
	assert_eq(_level.level_number, 2)
	assert_true(Game.is_playing())


func test_the_hint_at_the_start_is_the_stored_solutions_first_move() -> void:
	var first := Puzzle.DIRECTIONS[Puzzle.DIRECTION_LETTERS.find(_level.spec.solution[0])]
	assert_eq(_level.known_hint(), first)
	assert_null(_level.solver, "a known line needs no search")
	assert_true(_level.request_hint())
	assert_eq(_level.board.hint_direction(), first)
	assert_eq(Game.hints, 1)
	assert_true(_level.hud.message_text().begins_with("Hint: go left. 7 to finish."))
	assert_eq(_level.sounds.play_count(&"hint"), 1)


func test_a_move_clears_the_hint() -> void:
	_level.request_hint()
	play("L")
	assert_eq(_level.board.hint_direction(), Vector2i.ZERO)
	assert_false(_level.hud.message_text().begins_with("Hint"))


func test_following_the_hints_solves_the_level_in_par() -> void:
	for i in _level.spec.par:
		assert_true(_level.request_hint(), "no hint at move %d" % i)
		_level.try_move(_level.board.hint_direction())
	assert_eq(Game.state, Session.State.WON)
	assert_eq(Game.moves, _level.spec.par)
	assert_eq(Game.hints, _level.spec.par)


func test_off_the_known_line_the_hint_comes_from_the_search() -> void:
	play("R")
	assert_eq(_level.known_hint(), Vector2i.ZERO, "this position is not on the stored line")
	assert_not_null(_level.solver)
	assert_false(_level.request_hint(), "the search has not finished")
	assert_eq(_level.hud.message_text(), "Thinking...")
	_level.finish_search()
	var hint := _level.board.hint_direction()
	assert_ne(hint, Vector2i.ZERO, "the answer arrives without being asked for twice")
	var before := Solver.solve(_level.puzzle).length()
	_level.try_move(hint)
	assert_eq(Solver.solve(_level.puzzle).length(), before - 1, "and it is a shortest move")


func test_a_search_that_runs_out_of_budget_says_it_cannot_see() -> void:
	_level.hint_budget = 1000
	_level.open_level(4)
	play("L")
	_level.finish_search()
	assert_false(_level.request_hint())
	assert_true(_level.hud.message_text().begins_with("Too far ahead"))
	assert_eq(_level.board.hint_direction(), Vector2i.ZERO)
	assert_false(Game.stuck, "not knowing is not the same as being stuck")


func test_wedging_the_crate_in_a_corner_is_noticed_at_once() -> void:
	play(LEVEL_1_INTO_THE_CORNER)
	assert_true(_level.puzzle.is_dead())
	assert_true(Game.stuck)
	assert_true(Game.is_playing(), "and the round goes on")
	assert_eq(_level.hud.message_text(), HUD.message_for(Session.State.PLAYING, true))
	assert_eq(_level.sounds.play_count(&"stuck"), 1)
	assert_true(_level.undo_move())
	assert_false(Game.stuck, "one undo and the board is alive again")
	assert_eq(_level.hud.message_text(), Campaign.wing_lesson(1))


func test_a_hint_on_a_dead_board_says_so_instead_of_pointing() -> void:
	play(LEVEL_1_INTO_THE_CORNER)
	assert_false(_level.request_hint())
	assert_eq(_level.board.hint_direction(), Vector2i.ZERO)
	assert_eq(_level.hud.message_text(), HUD.message_for(Session.State.PLAYING, true))


func test_the_search_finds_dead_boards_the_cheap_test_cannot() -> void:
	_level.open_level(6)
	play("RRR")
	assert_false(_level.puzzle.is_dead(), "no crate is wedged")
	assert_false(Game.stuck, "not known yet")
	_level.finish_search()
	assert_true(Game.stuck, "but there is no longer any way to stop above the chute")
	assert_true(Game.is_playing())
	_level.restart_level()
	assert_false(Game.stuck)


func test_walking_away_is_the_one_way_to_lose() -> void:
	var losses := record(Game.lost)
	assert_true(_level.abandon_level())
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(losses.size(), 1)
	assert_eq(losses[0][0], Session.REASON_QUIT)
	assert_false(_level.try_move(L))
	assert_eq(_level.progress_store.completed_count(), 0, "and nothing is recorded")


func test_the_level_select_pauses_the_round_behind_it() -> void:
	play("L")
	_level.open_select()
	assert_true(_level.select.is_open())
	assert_eq(Game.state, Session.State.PAUSED)
	_level.request_move(L)
	assert_eq(_level.puzzle.move_count(), 1, "the board does not move under the menu")
	_level.select.dismiss()
	assert_false(_level.select.is_open())
	assert_true(Game.is_playing())
	assert_eq(Game.moves, 1, "and the round is where it was left")


func test_choosing_another_level_abandons_this_one() -> void:
	var losses := record(Game.lost)
	play("L")
	_level.open_select()
	_level.select.cursor = 2
	assert_true(_level.select.choose())
	assert_eq(losses.size(), 1, "the round on level 1 was given up")
	assert_eq(_level.level_number, 2)
	assert_true(Game.is_playing())
	assert_eq(Game.moves, 0)
	assert_false(_level.select.is_open())


func test_choosing_the_level_already_open_just_resumes_it() -> void:
	var losses := record(Game.lost)
	play("L")
	_level.open_select()
	assert_true(_level.select.choose())
	assert_eq(losses.size(), 0)
	assert_true(Game.is_playing())
	assert_eq(Game.moves, 1)


func test_a_locked_level_cannot_be_opened_from_the_select() -> void:
	_level.open_select()
	_level.select.cursor = 9
	assert_false(_level.select.choose())
	assert_true(_level.select.is_open())
	assert_eq(_level.level_number, 1)


func test_the_menu_keys_drive_the_level_select() -> void:
	await tap(&"menu")
	assert_true(_level.select.is_open())
	await tap(&"move_right")
	assert_eq(_level.select.cursor, 2)
	assert_eq(_level.puzzle.move_count(), 0, "the mover stayed put")
	await tap(&"next_level")
	assert_false(_level.select.is_open())
	assert_eq(_level.level_number, 2)
	await tap(&"menu")
	await tap(&"menu")
	assert_false(_level.select.is_open(), "the same key backs out")
	assert_true(Game.is_playing())


func test_mute_silences_the_bank_and_unmutes_it() -> void:
	await tap(&"mute")
	assert_true(_level.sounds.muted)
	play("L")
	assert_eq(_level.sounds.play_count(&"step"), 0)
	await tap(&"mute")
	assert_false(_level.sounds.muted)


func test_every_sound_the_game_plays_is_registered() -> void:
	for sound: StringName in Level.SOUNDS:
		assert_true(_level.sounds.has(sound), "%s is not in the bank" % sound)
	assert_eq(_level.board.sounds, _level.sounds)
	assert_eq(_level.hud.sounds, _level.sounds)
	assert_eq(_level.select.sounds, _level.sounds)


func _descendants(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	for child in root.get_children():
		found.append(child)
		found.append_array(_descendants(child))
	return found
