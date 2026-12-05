extends GodotGoTest
## The screens over the board: what each says, which buttons it offers, and the
## signal each button sends.

const TEST_SLOT := "cascade-test-menus"

var _menus: Menus
var _store: ScoreStore


func before_each() -> void:
	Game.reset()
	SaveSystem.erase(TEST_SLOT)
	_store = ScoreStore.new(TEST_SLOT)
	_menus = Menus.new()
	add_node(_menus)


func after_each() -> void:
	await free_node(_menus)
	SaveSystem.erase(TEST_SLOT)
	Game.reset()


func test_nothing_is_open_to_begin_with() -> void:
	assert_false(_menus.is_open())
	assert_eq(_menus.screen, Menus.SCREEN_NONE)
	assert_eq(_menus.button_names().size(), 0)
	assert_false(_menus.press("journey"))


func test_the_title_offers_both_modes_with_the_players_standing() -> void:
	_menus.show_title(7, 48, 4200)
	assert_true(_menus.is_open())
	assert_eq(_menus.screen, Menus.SCREEN_TITLE)
	assert_eq(_menus.button_names(), PackedStringArray(["journey", "surge"]))
	assert_true(_menus.lines().has("CASCADE"))
	var journey := record(_menus.journey_chosen)
	var surge := record(_menus.surge_chosen)
	assert_true(_menus.press("journey"))
	assert_true(_menus.press("surge"))
	assert_eq(journey.size(), 1)
	assert_eq(surge.size(), 1)


func test_the_map_lists_every_level_and_locks_the_ones_not_reached() -> void:
	_store.record_level(LevelBuilder.level_id(1), 500, 2, 1)
	_menus.show_map(_store)
	assert_eq(_menus.screen, Menus.SCREEN_MAP)
	for number in range(1, LevelBuilder.level_count() + 1):
		assert_true(_menus.button_names().has("level_%d" % number))
	assert_true(_menus.has_button("level_1"))
	assert_true(_menus.has_button("level_2"), "level 1 has a star, so 2 is open")
	assert_false(_menus.has_button("level_3"), "locked")
	assert_true(_menus.lines().has("1 First Drop 2"))
	assert_true(_menus.lines().has("3 Short Fuse 0 locked"))
	var chosen := record(_menus.level_chosen)
	assert_true(_menus.press("level_2"))
	assert_false(_menus.press("level_3"), "a locked level cannot be pressed")
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][0], 2)
	var back := record(_menus.title_chosen)
	_menus.press("back")
	assert_eq(back.size(), 1)


func test_the_complete_panel_shows_the_result_and_reveals_the_stars_in_turn() -> void:
	var shown := record(_menus.star_shown)
	(
		_menus
		. show_complete(
			{
				"name": "Quarry",
				"stars": 2,
				"score": 760,
				"bonus": 90,
				"best": 760,
				"chain": 3,
				"new_best": true,
				"has_next": true,
			}
		)
	)
	assert_eq(_menus.screen, Menus.SCREEN_COMPLETE)
	assert_eq(_menus.button_names(), PackedStringArray(["next", "retry", "map"]))
	assert_true(_menus.lines().has("Score 760"))
	assert_true(_menus.lines().has("New best!"))
	assert_true(_menus.lines().has("Longest chain x3"))
	assert_eq(_menus.stars_shown, 0, "none lit yet")
	await tree.create_timer(Menus.STAR_INTERVAL * 2.0 + 0.4).timeout
	assert_eq(_menus.stars_shown, 2)
	assert_eq(shown.size(), 2)
	assert_eq(shown[1][0], 2)


func test_the_last_level_has_no_next_button() -> void:
	_menus.show_complete({"name": "Gauntlet", "stars": 1, "score": 10, "has_next": false})
	assert_eq(_menus.button_names(), PackedStringArray(["retry", "map"]))
	assert_true(_menus.lines().has("Best 0"))


func test_the_failed_panel_says_why_and_how_close() -> void:
	var info := {
		"name": "Quarry",
		"reason": Game.REASON_MOVES,
		"objective": "Break every stone",
		"progress": "6 / 9",
	}
	_menus.show_failed(info)
	assert_eq(_menus.screen, Menus.SCREEN_FAILED)
	assert_true(_menus.lines().has("OUT OF MOVES"))
	assert_true(_menus.lines().has("6 / 9"))
	assert_eq(_menus.button_names(), PackedStringArray(["retry", "map"]))
	info["reason"] = Game.REASON_STUCK
	_menus.show_failed(info)
	assert_true(_menus.lines().has("NO POPS LEFT"))
	var retry := record(_menus.retry_chosen)
	_menus.press("retry")
	assert_eq(retry.size(), 1)


func test_the_surge_results_show_the_table_and_the_place() -> void:
	_store.record_surge(3000, 30, 4, 1)
	var place := _store.record_surge(2000, 20, 3, 2)
	_menus.show_surge_over(
		{"score": 2000, "rows": 20, "chain": 3, "place": place, "table": _store.surge_scores()}
	)
	assert_eq(_menus.screen, Menus.SCREEN_SURGE_OVER)
	assert_true(_menus.lines().has("Score 2000"))
	assert_true(_menus.lines().has("Number 2 on the table"))
	assert_true(_menus.lines().has("1.  3000   (30 rows)"))
	assert_eq(_menus.button_names(), PackedStringArray(["retry", "new_run", "title"]))
	var fresh := record(_menus.new_run_chosen)
	_menus.press("new_run")
	assert_eq(fresh.size(), 1)


func test_a_run_at_the_top_of_the_table_is_called_a_high_score() -> void:
	_menus.show_surge_over({"score": 500, "rows": 5, "chain": 1, "place": 1, "table": []})
	assert_true(_menus.lines().has("New high score!"))
	_menus.show_surge_over({"score": 0, "rows": 5, "chain": 0, "place": 0, "table": []})
	assert_false(_menus.lines().has("New high score!"))


func test_the_pause_menu_leads_back_to_the_right_place_for_each_mode() -> void:
	_menus.show_pause(false)
	assert_eq(_menus.button_names(), PackedStringArray(["resume", "retry", "map"]))
	_menus.show_pause(true)
	assert_eq(_menus.button_names(), PackedStringArray(["resume", "retry", "title"]))
	var resumed := record(_menus.resume_chosen)
	_menus.press("resume")
	assert_eq(resumed.size(), 1)


func test_opening_a_screen_replaces_the_one_before_and_close_clears_it() -> void:
	_menus.show_title(0, 48, 0)
	_menus.show_pause(false)
	assert_eq(_menus.screen, Menus.SCREEN_PAUSE)
	assert_false(_menus.has_button("journey"), "the title's buttons went with it")
	_menus.close()
	assert_false(_menus.is_open())
	assert_eq(_menus.lines().size(), 0)


func test_the_first_button_takes_focus_so_a_pad_can_drive_the_menus() -> void:
	_menus.show_title(0, 48, 0)
	await tree.process_frame
	await tree.process_frame
	var focused := _menus.get_viewport().gui_get_focus_owner()
	assert_not_null(focused)
	assert_eq((focused as Button).text.begins_with("Journey"), true)
