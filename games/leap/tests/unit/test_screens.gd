extends GodotGoTest
## The overlays: what each says, which buttons it offers, and that a button
## only ever announces a choice.

const SLOT := "leap_test_screens"

var _screens: Screens
var _real_slot := ""


func before_each() -> void:
	_real_slot = Records.slot_name
	Records.slot_name = SLOT
	Records.erase()
	Game.reset()
	_screens = Screens.new()
	add_node(_screens)


func after_each() -> void:
	await free_node(_screens)
	Records.erase()
	Records.slot_name = _real_slot
	Game.reset()


func _levels(count: int = 3) -> Array[LevelData]:
	var levels: Array[LevelData] = []
	for i in count:
		var data := LevelData.new()
		data.id = "probe_%d" % i
		data.name = "Probe %d" % i
		levels.append(data)
	return levels


func test_nothing_is_open_to_begin_with() -> void:
	assert_false(_screens.is_open())
	assert_eq(_screens.current, Screens.SCREEN_NONE)
	assert_eq(_screens.button_texts().size(), 0)


func test_a_card_says_locked_not_finished_or_the_record() -> void:
	var empty := {"completed": false, "time": 0.0, "gems": [], "medal": ""}
	assert_eq(Screens.card_text(0, "First Steps", empty, true), "1. First Steps\nNot finished")
	assert_eq(Screens.card_text(4, "Lock and Key", empty, false), "5. Lock and Key\nLocked")
	var done := {"completed": true, "time": 83.4, "gems": [0, 2], "medal": "silver"}
	assert_eq(
		Screens.card_text(1, "Springwood", done, true), "2. Springwood\nBest 01:23.4\nGems 2 / 3"
	)


func test_the_level_select_has_a_card_per_level_and_locks_what_is_not_open() -> void:
	var records := Records.new()
	_screens.show_select(_levels(3), records, 0)
	assert_eq(_screens.current, Screens.SCREEN_SELECT)
	var texts := _screens.button_texts()
	assert_eq(texts.size(), 3)
	assert_true(texts[0].contains("Not finished"))
	assert_true(texts[1].contains("Locked"))
	assert_true(texts[2].contains("Locked"))
	assert_true(_screens.lines()[1].contains("0 / 9"), "the gem total across every level")
	assert_true(
		"\n".join(_screens.lines()).contains("Dash"), "the controls are on the first screen"
	)


func test_choosing_a_card_announces_its_index() -> void:
	var records := Records.new()
	records.submit("probe_0", 30.0, [0], 0, Game.MEDAL_SILVER)
	_screens.show_select(_levels(3), records, 1)
	var chosen := record(_screens.level_chosen)
	assert_true(_screens.press("2."))
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][0], 1)
	assert_true(_screens.button_texts()[0].contains("Gems 1 / 3"))


func test_a_locked_card_cannot_be_pressed() -> void:
	_screens.show_select(_levels(3), Records.new(), 0)
	var chosen := record(_screens.level_chosen)
	assert_false(_screens.press("3."))
	assert_eq(chosen.size(), 0)


func test_the_pause_menu_offers_resume_restart_and_levels() -> void:
	_screens.show_pause("Hollow Climb")
	assert_eq(_screens.current, Screens.SCREEN_PAUSE)
	assert_eq(_screens.button_texts(), ["Resume", "Restart level", "Levels"] as PackedStringArray)
	assert_eq(_screens.lines(), ["Paused", "Hollow Climb"] as PackedStringArray)
	var resumes := record(_screens.resume_requested)
	var restarts := record(_screens.restart_requested)
	var selects := record(_screens.select_requested)
	assert_true(_screens.press("Resume"))
	assert_true(_screens.press("Restart"))
	assert_true(_screens.press("Levels"))
	assert_eq([resumes.size(), restarts.size(), selects.size()], [1, 1, 1])


func test_a_win_reads_out_the_run() -> void:
	var summary := {
		"medal": "gold",
		"elapsed": 23.47,
		"gems": [0, 1],
		"progress": 12,
		"goal": 19,
		"deaths": 1,
		"score": 1850,
	}
	var improved := {"first_clear": false, "new_time": true, "new_gems": 1}
	var text := Screens.result_lines(true, summary, improved)
	assert_eq(text[0], "Gold medal in 00:23.4")
	assert_eq(text[1], "New best time!")
	assert_eq(text[2], "Gems 2 / 3     Coins 12 / 19")
	assert_eq(text[3], "New gems found: 1")
	assert_eq(text[4], "Hearts lost 1     Score 1850")
	assert_eq(text.size(), 5, "short enough to fit the panel on one screen")


func test_a_first_clear_is_not_announced_as_a_new_best_time() -> void:
	var summary := {"medal": "bronze", "elapsed": 60.0, "gems": []}
	var improved := {"first_clear": true, "new_time": true, "new_gems": 0}
	var text := Screens.result_lines(true, summary, improved)
	assert_false(text.has("New best time!"), "there was no old time to beat")
	assert_eq(text[0], "Bronze medal in 01:00.0")


func test_a_loss_says_so_without_a_medal() -> void:
	var text := Screens.result_lines(false, {"progress": 4, "goal": 19}, {})
	assert_eq(text[0], "Coins 4 / 19")
	assert_false("\n".join(text).contains("medal"))


func test_the_win_panel_offers_the_next_level_only_when_there_is_one() -> void:
	_screens.show_result(true, {"medal": "silver"}, {}, true)
	assert_eq(_screens.current, Screens.SCREEN_RESULT)
	assert_eq(_screens.lines()[0], "Level clear!")
	assert_eq(_screens.button_texts(), ["Next level", "Retry", "Levels"] as PackedStringArray)
	var nexts := record(_screens.next_requested)
	assert_true(_screens.press("Next"))
	assert_eq(nexts.size(), 1)
	_screens.show_result(true, {"medal": "silver"}, {}, false)
	assert_eq(_screens.button_texts(), ["Retry", "Levels"] as PackedStringArray)


func test_the_loss_panel_offers_retry_and_levels() -> void:
	_screens.show_result(false, {}, {}, false)
	assert_eq(_screens.lines()[0], "Out of hearts")
	assert_eq(_screens.button_texts(), ["Retry", "Levels"] as PackedStringArray)


func test_closing_takes_everything_down() -> void:
	_screens.show_pause("x")
	_screens.close()
	assert_false(_screens.is_open())
	assert_eq(_screens.button_texts().size(), 0)
	assert_false(_screens.press("Resume"), "a closed overlay has no buttons to press")


func test_opening_one_overlay_replaces_another() -> void:
	_screens.show_pause("x")
	_screens.show_result(false, {}, {}, false)
	assert_eq(_screens.current, Screens.SCREEN_RESULT)
	assert_false(_screens.button_texts().has("Resume"))


func test_overlays_keep_working_while_the_tree_is_paused() -> void:
	assert_eq(_screens.process_mode, Node.PROCESS_MODE_ALWAYS)
