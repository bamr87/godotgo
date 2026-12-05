extends GodotGoTest
## What the player reads: the formatters on their own, then the real HUD
## reacting to the session.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const TEST_SLOT := "cascade-test-hud"

var _level: Level
var _hud: HUD


func before_each() -> void:
	Game.reset()
	SaveSystem.erase(TEST_SLOT)
	_level = MAIN_SCENE.instantiate() as Level
	_level.open_on_title = false
	_level.hint_delay = 0.0
	_level.score_store = ScoreStore.new(TEST_SLOT)
	add_node(_level)
	_hud = _level.hud
	await tree.process_frame


func after_each() -> void:
	await free_node(_level)
	SaveSystem.erase(TEST_SLOT)
	Game.reset()


func test_a_plain_group_previews_its_size_points_and_what_it_is_short_of() -> void:
	var board := LevelBuilder.from_text("aaab\ncdcd")
	var text := HUD.format_preview(board.preview(Vector2i(0, 0)))
	assert_eq(text, "Group of 3: 6 pts\n2 more would leave a BOMB")


func test_a_big_group_previews_the_special_it_leaves() -> void:
	var board := LevelBuilder.from_text("aaaaa\nbcbcb")
	assert_eq(
		HUD.format_preview(board.preview(Vector2i(0, 0))), "Group of 5: 20 pts\nLeaves a BOMB"
	)
	var seven := LevelBuilder.from_text("aaaaaaa\nbcbcbcb")
	assert_true(HUD.format_preview(seven.preview(Vector2i(0, 0))).ends_with("Leaves a LINE"))
	var nine := LevelBuilder.from_text("aaaaaaaaa\nbcbcbcbcb")
	assert_true(HUD.format_preview(nine.preview(Vector2i(0, 0))).ends_with("Leaves a PRISM"))


func test_a_chain_previews_its_length_and_its_whole_payout() -> void:
	var board := LevelBuilder.from_text("ccbcb\na1bcb")
	var result := board.preview(Vector2i(0, 1))
	assert_eq(HUD.format_preview(result), "Group of 2: 2 pts\nChain x2: 82 pts in all")
	assert_eq(board.pop(Vector2i(0, 1)).score, 82, "the readout is what the pop then pays")


func test_a_lone_special_previews_what_it_would_set_off() -> void:
	var board := LevelBuilder.from_text("bcb\nc1c\nbcb")
	assert_eq(HUD.format_preview(board.preview(Vector2i(1, 1))), "Set off the BOMB\n90 pts")


func test_no_legal_pop_previews_as_an_invitation() -> void:
	assert_eq(HUD.format_preview(null), "Point at a group of two or more.")


func test_the_chain_readout() -> void:
	assert_eq(HUD.format_chain(0, 0), "Chain -")
	assert_eq(HUD.format_chain(1, 1), "Chain -", "one link is just a pop")
	assert_eq(HUD.format_chain(3, 3), "Chain x3!   best x3")
	assert_eq(HUD.format_chain(1, 4), "Chain -   best x4")


func test_the_objective_line_is_a_count_until_it_is_a_banner() -> void:
	assert_eq(HUD.format_progress(12, 40, false), "12 / 40")
	assert_eq(HUD.format_progress(55, 40, false), "40 / 40", "never overshoots")
	assert_eq(HUD.format_progress(55, 40, true), "OBJECTIVE MET!")


func test_the_moves_readout() -> void:
	assert_eq(HUD.format_moves(7, 12), "7")
	assert_eq(HUD.format_moves(0, 0), "-", "no limit")


func test_the_next_star_readout() -> void:
	assert_eq(HUD.format_next_star(10, 100, 200), "2 stars at 100")
	assert_eq(HUD.format_next_star(100, 100, 200), "3 stars at 200")
	assert_eq(HUD.format_next_star(250, 100, 200), "3-star score!")


func test_the_surge_readout() -> void:
	assert_eq(HUD.format_surge(2, 13, 0.0, false), "Speed 2  -  row 13")
	assert_eq(HUD.format_surge(2, 13, 1.25, false), "FROZEN 1.2s  -  row 13")
	assert_eq(HUD.format_surge(2, 13, 1.25, true), "DANGER  -  row 13", "danger outranks a freeze")


func test_the_status_line_for_each_state_and_mode() -> void:
	var playing := Session.State.PLAYING
	var lost := Session.State.LOST
	assert_true(HUD.message_for(playing, Game.MODE_JOURNEY, false).begins_with("Click a group"))
	assert_true(HUD.message_for(playing, Game.MODE_JOURNEY, true).begins_with("Objective met!"))
	assert_true(HUD.message_for(playing, Game.MODE_SURGE, false).begins_with("Pop fast"))
	assert_eq(HUD.message_for(Session.State.PAUSED, Game.MODE_JOURNEY, false), "Paused.")
	assert_eq(HUD.message_for(Session.State.WON, Game.MODE_JOURNEY, true), "Level complete!")
	assert_eq(HUD.message_for(lost, Game.MODE_JOURNEY, false, Game.REASON_MOVES), "Out of moves.")
	assert_eq(HUD.message_for(lost, Game.MODE_JOURNEY, false, Game.REASON_STUCK), "No pops left.")
	assert_eq(HUD.message_for(lost, Game.MODE_SURGE, false, Game.REASON_TOP), "Topped out.")
	assert_eq(HUD.message_for(Session.State.READY, Game.MODE_JOURNEY, false), "")


func test_a_level_opens_with_its_name_objective_budget_and_tip() -> void:
	_level.load_level(4)
	assert_eq(_hud.title_text(), "CASCADE")
	assert_eq(_hud.mode_text(), "JOURNEY  4 / %d" % LevelBuilder.level_count())
	assert_eq(_hud.level_text(), "Quarry")
	assert_eq(_hud.objective_text(), "Break every stone")
	assert_eq(_hud.progress_text(), "0 / %d" % Game.goal)
	assert_eq(_hud.moves_text(), str(LevelBuilder.moves_for(4)))
	assert_eq(_hud.score_text(), "0")
	assert_eq(_hud.stars_lit(), 0)
	assert_eq(_hud.message_text(), LevelBuilder.level_tip(4))
	assert_eq(_hud.chain_text(), "Chain -")


func test_the_counters_follow_the_session() -> void:
	_level.load_level(1)
	var cell := _level.board.legal_pops()[0]
	var result := _level.try_pop(cell)
	assert_eq(_hud.score_text(), str(result.score))
	assert_eq(_hud.moves_text(), str(LevelBuilder.moves_for(1) - 1))
	assert_eq(_hud.progress_text(), "%d / %d" % [Game.progress, Game.goal])


func test_the_stars_light_only_once_the_objective_is_met() -> void:
	_level.load_level(1)
	Game.add_score(5000)
	assert_eq(_hud.stars_lit(), 0, "a big score without the objective earns no star yet")
	assert_false(_hud.objective_banner_shown())
	Game.advance(Game.goal)
	assert_true(_hud.target_met())
	assert_true(_hud.objective_banner_shown(), "the panel says so, clear of the board")
	assert_eq(_hud.progress_text(), "OBJECTIVE MET!")
	assert_eq(_hud.stars_lit(), 3)
	assert_true(_hud.message_text().begins_with("Objective met!"))
	assert_eq(_hud.next_star_text(), "3-star score!")


func test_restarting_a_level_forgets_that_the_objective_was_met() -> void:
	_level.load_level(1)
	Game.advance(Game.goal)
	_level.restart()
	assert_false(_hud.target_met())
	assert_false(_hud.objective_banner_shown())
	assert_eq(_hud.stars_lit(), 0)
	assert_eq(_hud.progress_text(), "0 / %d" % Game.goal)


func test_the_chain_readout_follows_the_last_pop() -> void:
	_level.load_level(11)
	var best := Vector2i(-1, -1)
	var longest := 0
	for cell: Vector2i in _level.board.legal_pops():
		var chain := _level.board.preview(cell).chain()
		if chain > longest:
			longest = chain
			best = cell
	assert_true(longest >= 2, "Chain Gang should open with a chain on offer")
	_level.try_pop(best)
	assert_eq(_hud.chain_text(), "Chain x%d!   best x%d" % [longest, longest])


func test_the_status_line_says_why_a_level_was_lost_and_forgets_it_on_a_retry() -> void:
	_level.load_level(9)
	Game.moves_left = 1
	var cells := _level.board.legal_pops()
	_level.try_pop(cells[cells.size() - 1])
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(_hud.message_text(), "Out of moves.", "the same reason the panel gives")
	_level.restart()
	assert_eq(_hud.message_text(), LevelBuilder.level_tip(9))
	Game.pause()
	assert_eq(_hud.message_text(), "Paused.")


func test_surge_swaps_the_moves_for_the_row_clock() -> void:
	_level.start_surge(4242)
	assert_eq(_hud.mode_text(), "SURGE  seed 4242")
	assert_eq(_hud.level_text(), "No best yet")
	assert_true(_hud.objective_text().begins_with("Survive"))
	_hud.set_surge_clock(0.5, 0.0, 3, false)
	assert_eq(_hud.surge_text(), "Speed 3  -  row 0")
	_hud.set_surge_clock(0.5, 2.0, 3, false)
	assert_true(_hud.surge_text().begins_with("FROZEN"))
	assert_eq(_hud.next_star_text(), "", "there are no stars in Surge")


func test_the_status_line_stays_clear_of_the_panel_and_the_board() -> void:
	assert_true(
		HUD.PANEL_WIDTH <= Level.BOARD_AREA.position.x, "the board is laid out past the HUD"
	)
	assert_true(Level.BOARD_AREA.end.y <= 512.0, "and above the status line")
