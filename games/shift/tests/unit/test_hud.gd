extends GodotGoTest
## The HUD on its own: what it says for each state, how it follows the
## session's signals, and what the solved panel reports.

var _hud: HUD


func before_each() -> void:
	Game.reset()
	_hud = HUD.new()
	add_node(_hud)


func after_each() -> void:
	await free_node(_hud)
	Game.reset()


func test_the_status_line_for_each_state() -> void:
	assert_eq(HUD.message_for(Session.State.PLAYING, false), "Put a crate on every mark.")
	assert_eq(HUD.message_for(Session.State.PAUSED, false), "Paused.")
	assert_eq(HUD.message_for(Session.State.WON, false), "Solved.")
	assert_eq(HUD.message_for(Session.State.LOST, false), "Level left unfinished.")
	assert_eq(HUD.message_for(Session.State.READY, false), "")


func test_being_stuck_outranks_the_usual_prompt_only_while_playing() -> void:
	var stuck := HUD.message_for(Session.State.PLAYING, true)
	assert_true(stuck.contains("Undo"))
	assert_true(stuck.contains("restart"))
	assert_eq(HUD.message_for(Session.State.WON, true), "Solved.")


func test_it_names_the_level_the_wing_and_the_records() -> void:
	_hud.set_title("Shift")
	_hud.set_level(7, 24, "Backstop", "Cold Store")
	_hud.set_par(21)
	_hud.set_best(0, 0)
	assert_eq(_hud.title_text(), "SHIFT")
	assert_eq(_hud.level_text(), "7/24  Backstop")
	assert_eq(_hud.wing_text(), "COLD STORE")
	assert_eq(_hud.par_text(), "21")
	assert_eq(_hud.best_text(), "-", "never solved")
	_hud.set_best(23, 2)
	assert_eq(_hud.best_text(), "23  **")


func test_counters_follow_the_session() -> void:
	Game.begin_level(1, 2, 10)
	assert_eq(_hud.moves_text(), "0")
	assert_eq(_hud.targets_text(), "0 / 2")
	Game.set_counts(4, 3)
	assert_eq(_hud.moves_text(), "4")
	assert_eq(_hud.pushes_text(), "3")
	Game.set_targets_filled(1)
	assert_eq(_hud.targets_text(), "1 / 2")
	Game.set_targets_filled(0)
	assert_eq(_hud.targets_text(), "0 / 2", "and back down")


func test_the_stars_go_out_as_par_is_passed() -> void:
	Game.begin_level(1, 1, 10)
	Game.set_counts(10, 4)
	assert_eq(_hud.stars_lit(), 3)
	Game.set_counts(11, 4)
	assert_eq(_hud.stars_lit(), 2)
	Game.set_counts(14, 4)
	assert_eq(_hud.stars_lit(), 1)
	Game.set_counts(9, 4)
	assert_eq(_hud.stars_lit(), 3, "undo lights them again")


func test_the_message_follows_the_round() -> void:
	Game.begin_level(1, 1, 10)
	assert_eq(_hud.message_text(), "Put a crate on every mark.")
	Game.pause()
	assert_eq(_hud.message_text(), "Paused.")
	Game.resume()
	Game.give_up()
	assert_eq(_hud.message_text(), "Level left unfinished.")


func test_a_notice_stands_in_for_the_message_until_cleared() -> void:
	Game.begin_level(1, 1, 10)
	_hud.set_notice("Hint: go left. 4 to finish.")
	assert_eq(_hud.message_text(), "Hint: go left. 4 to finish.")
	_hud.set_notice("")
	assert_eq(_hud.message_text(), "Put a crate on every mark.")


func test_a_lesson_replaces_the_plain_prompt_only_while_playing() -> void:
	Game.begin_level(5, 1, 8)
	_hud.set_lesson("On ice, nothing stops until something stops it.")
	assert_eq(_hud.message_text(), "On ice, nothing stops until something stops it.")
	_hud.set_notice("Thinking...")
	assert_eq(_hud.message_text(), "Thinking...", "a notice still comes first")
	_hud.set_notice("")
	Game.give_up()
	assert_eq(_hud.message_text(), "Level left unfinished.")


func test_being_stuck_is_shown_over_any_notice() -> void:
	Game.begin_level(1, 1, 10)
	_hud.set_notice("Thinking...")
	Game.set_stuck(true)
	assert_eq(_hud.message_text(), HUD.message_for(Session.State.PLAYING, true))
	Game.set_stuck(false)
	assert_eq(_hud.message_text(), "Thinking...")


func test_the_solved_panel_reports_the_result() -> void:
	assert_false(_hud.is_solved_panel_visible())
	_hud.show_solved(12, 10, 2, true, false)
	assert_true(_hud.is_solved_panel_visible())
	assert_eq(_hud.solved_text(), "12 moves, par 10")
	assert_eq(_hud.solved_stars(), 2)
	assert_eq(_hud.solved_best_text(), "New best!")
	_hud.hide_solved()
	assert_false(_hud.is_solved_panel_visible())
	assert_eq(_hud.solved_stars(), 0)


func test_the_solved_panel_owns_up_to_the_hints_taken() -> void:
	Game.begin_level(1, 1, 10)
	Game.use_hint()
	_hud.show_solved(10, 10, 3, true, false)
	assert_eq(_hud.solved_text(), "10 moves, par 10, 1 hint")
	Game.use_hint()
	_hud.show_solved(10, 10, 3, false, false)
	assert_eq(_hud.solved_text(), "10 moves, par 10, 2 hints")


func test_the_solved_panel_does_not_claim_a_best_that_was_not_one() -> void:
	_hud.show_solved(30, 10, 1, false, true)
	assert_eq(_hud.solved_best_text(), "")
	assert_eq(_hud.solved_stars(), 1)


func test_the_solved_panel_never_awards_more_than_three_stars() -> void:
	_hud.show_solved(5, 10, 9, true, false)
	assert_eq(_hud.solved_stars(), 3)


func test_the_stars_are_revealed_one_at_a_time_with_a_sound_each() -> void:
	var bank := SoundBank.new()
	bank.min_interval = 0.0
	_hud.add_child(bank)
	bank.add(&"star", AudioStreamWAV.new())
	_hud.sounds = bank
	_hud.show_solved(10, 10, 3, true, false)
	assert_eq(bank.play_count(&"star"), 0, "not all at once")
	await tree.create_timer(1.0).timeout
	assert_eq(bank.play_count(&"star"), 3)


func test_nothing_in_the_hud_eats_a_click_meant_for_the_board() -> void:
	for node in _hud.find_children("*", "Control", true, false):
		var control := node as Control
		assert_eq(control.mouse_filter, Control.MOUSE_FILTER_IGNORE, "%s takes clicks" % node)
