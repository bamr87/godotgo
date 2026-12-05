extends GodotGoTest
## The real main scene, start to finish: the level select it boots into, a
## level won and recorded, a level lost and retried, pausing, and the next
## level unlocking. Records go to a slot of the suite's own.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const SLOT := "leap_test_main"

var _main: Main
var _real_slot := ""


func before_each() -> void:
	_real_slot = Records.slot_name
	Records.slot_name = SLOT
	Records.erase()
	Game.reset()
	_main = add_scene(MAIN_SCENE) as Main
	await tree.physics_frame


func after_each() -> void:
	await free_node(_main)
	Records.erase()
	Records.slot_name = _real_slot
	Game.reset()


func _send(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	Input.parse_input_event(event)
	await tree.process_frame
	await tree.process_frame
	var release := InputEventAction.new()
	release.action = action
	release.pressed = false
	Input.parse_input_event(release)
	await tree.process_frame


func test_it_boots_into_the_level_select_with_the_round_started_and_held() -> void:
	assert_eq(Game.state, Session.State.PAUSED, "started, so smoke sees it; paused, so it waits")
	assert_eq(_main.screens.current, Screens.SCREEN_SELECT)
	assert_eq(_main.level_index, 0)
	assert_eq(Game.level_id, "level_1")
	assert_eq(_main.hud.title_text(), _main.level.data.name)
	assert_eq(_main.level.process_mode, Node.PROCESS_MODE_DISABLED)


func test_the_clock_does_not_run_behind_the_menu() -> void:
	await physics_frames(20)
	assert_eq(Game.elapsed, 0.0)


func test_a_fresh_save_shows_six_cards_with_only_the_first_open() -> void:
	var cards := _main.screens.button_texts()
	assert_eq(cards.size(), LevelCatalog.size())
	assert_true(cards[0].contains("Not finished"))
	for i in range(1, cards.size()):
		assert_true(cards[i].contains("Locked"), "card %d should be locked" % (i + 1))
	assert_false(_main.screens.press("2."), "a locked level cannot be chosen")


func test_choosing_a_level_starts_it() -> void:
	assert_true(_main.screens.press("1."))
	assert_eq(Game.state, Session.State.PLAYING)
	assert_false(_main.screens.is_open())
	assert_eq(_main.level.process_mode, Node.PROCESS_MODE_INHERIT)
	assert_eq(_main.sounds.play_count(&"select"), 1)
	await physics_frames(30)
	assert_true(Game.elapsed > 0.2, "now the clock runs")
	assert_true(_main.level.hero.is_on_floor(), "and the hero has landed at the start")


func test_pausing_holds_the_level_and_resuming_lets_it_go() -> void:
	_main.play_level(0)
	await physics_frames(10)
	_main.toggle_pause()
	assert_eq(Game.state, Session.State.PAUSED)
	assert_eq(_main.screens.current, Screens.SCREEN_PAUSE)
	assert_eq(_main.level.process_mode, Node.PROCESS_MODE_DISABLED)
	var held_at := Game.elapsed
	await physics_frames(20)
	assert_eq(Game.elapsed, held_at, "nothing moves while paused")
	assert_true(_main.screens.press("Resume"))
	assert_eq(Game.state, Session.State.PLAYING)
	assert_false(_main.screens.is_open())
	assert_eq(_main.level.process_mode, Node.PROCESS_MODE_INHERIT)


func test_the_pause_button_toggles() -> void:
	_main.play_level(0)
	await _send(Main.ACTION_PAUSE)
	assert_eq(Game.state, Session.State.PAUSED)
	await _send(Main.ACTION_PAUSE)
	assert_eq(Game.state, Session.State.PLAYING)


func test_pause_does_nothing_on_the_level_select() -> void:
	_main.toggle_pause()
	assert_eq(_main.screens.current, Screens.SCREEN_SELECT)


func test_winning_records_the_run_and_offers_the_next_level() -> void:
	_main.play_level(0)
	Game.tick(12.0)
	_main.level.pickups_of(Pickup.Kind.GEM)[0].fire()
	_main.level.goal().fire()
	assert_eq(Game.state, Session.State.WON)
	assert_eq(_main.screens.current, Screens.SCREEN_RESULT)
	assert_eq(_main.screens.lines()[0], "Level clear!")
	var entry := _main.records.entry("level_1")
	assert_true(entry["completed"])
	assert_true(entry["time"] >= 12.0)
	assert_eq(entry["medal"], Game.MEDAL_GOLD)
	assert_eq(entry["gems"].size(), 1)
	assert_true(_main.last_improved["first_clear"])
	assert_true(_main.has_next_level())
	assert_true(_main.screens.button_texts().has("Next level"))
	assert_true(Records.new().is_completed("level_1"), "and it is on disk")


func test_next_level_moves_on_once_it_is_unlocked() -> void:
	assert_false(_main.next_level(), "level 2 is locked on a fresh save")
	_main.play_level(0)
	_main.level.goal().fire()
	assert_true(_main.screens.press("Next"))
	assert_eq(_main.level_index, 1)
	assert_eq(Game.level_id, "level_2")
	assert_eq(Game.state, Session.State.PLAYING)
	assert_eq(_main.hud.title_text(), LevelCatalog.load_level("level_2").name)
	assert_eq(Game.hearts, Game.START_HEARTS)


func test_losing_shows_the_panel_and_retry_starts_over() -> void:
	_main.play_level(0)
	_main.level.pickups_of(Pickup.Kind.COIN)[0].fire()
	for i in Game.START_HEARTS:
		_main.level.hurt_hero(true)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(_main.screens.current, Screens.SCREEN_RESULT)
	assert_eq(_main.screens.lines()[0], "Out of hearts")
	assert_eq(_main.screens.button_texts(), ["Retry", "Levels"] as PackedStringArray)
	assert_false(_main.records.is_completed("level_1"), "a loss records nothing")
	assert_true(_main.screens.press("Retry"))
	assert_eq(Game.state, Session.State.PLAYING)
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_eq(Game.progress, 0)
	assert_true(_main.level.hero.visible)


func test_the_restart_button_starts_the_level_again() -> void:
	_main.play_level(0)
	Game.tick(9.0)
	_main.level.hurt_hero(true)
	var old_level := _main.level
	await _send(Main.ACTION_RESTART)
	assert_ne(_main.level, old_level, "a fresh level, not the old one rewound")
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_true(Game.elapsed < 1.0)
	assert_eq(Game.state, Session.State.PLAYING)


func test_going_back_to_the_levels_shows_what_was_won() -> void:
	_main.play_level(0)
	_main.level.goal().fire()
	assert_true(_main.screens.press("Levels"))
	assert_eq(_main.screens.current, Screens.SCREEN_SELECT)
	var cards := _main.screens.button_texts()
	assert_true(cards[0].contains("Best "), "level 1 shows its time: %s" % cards[0])
	assert_true(cards[1].contains("Not finished"), "level 2 is open now")
	assert_true(cards[2].contains("Locked"))


func test_a_later_boot_opens_on_the_first_level_not_yet_finished() -> void:
	_main.play_level(0)
	_main.level.goal().fire()
	await free_node(_main)
	Game.reset()
	_main = add_scene(MAIN_SCENE) as Main
	await tree.physics_frame
	assert_eq(_main.level_index, 1)
	assert_eq(Game.level_id, "level_2")
	assert_eq(_main.screens.current, Screens.SCREEN_SELECT)


func test_every_level_can_be_loaded_and_played_from_main() -> void:
	for i in LevelCatalog.size():
		_main.play_level(i)
		await physics_frames(3)
		assert_eq(Game.state, Session.State.PLAYING, "level %d did not start" % (i + 1))
		assert_eq(Game.level_id, LevelCatalog.id_at(i))
		assert_eq(Game.gem_total, 3)
		assert_true(Game.goal > 0, "level %d has coins" % (i + 1))
		assert_not_null(_main.level.goal(), "level %d has a flag" % (i + 1))
		assert_eq(_main.get_children().filter(func(n: Node) -> bool: return n is Level).size(), 1)


func test_the_scene_carries_a_debug_overlay() -> void:
	assert_eq(_main.find_children("*", "DebugOverlay", true, false).size(), 1)
