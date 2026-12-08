extends GodotGoTest
## The heads-up display: what the player reads, driven by the session.

var _hud: HUD


func before_each() -> void:
	Game.reset()
	_hud = HUD.new()
	add_node(_hud)


func after_each() -> void:
	await free_node(_hud)
	Game.reset()


func _begin(coins: int = 6, gems: int = 3) -> void:
	Game.begin_level("level_test", coins, gems, 20.0, 40.0)


func test_time_is_formatted_as_minutes_seconds_and_tenths() -> void:
	assert_eq(HUD.format_time(0.0), "00:00.0")
	assert_eq(HUD.format_time(9.87), "00:09.8", "tenths are cut, not rounded up")
	assert_eq(HUD.format_time(75.3), "01:15.3")
	assert_eq(HUD.format_time(600.0), "10:00.0")
	assert_eq(HUD.format_time(-4.0), "00:00.0", "never negative")


func test_coins_are_formatted_as_found_of_total() -> void:
	assert_eq(HUD.format_coins(3, 18), "3 / 18")


func test_there_are_never_fewer_heart_slots_than_a_level_starts_with() -> void:
	assert_eq(HUD.heart_slots_for(0), Game.START_HEARTS)
	assert_eq(HUD.heart_slots_for(2), Game.START_HEARTS)
	assert_eq(HUD.heart_slots_for(5), 5)


func test_hearts_follow_the_session() -> void:
	_begin()
	assert_eq(_hud.hearts_shown(), Game.START_HEARTS)
	assert_eq(_hud.heart_slots(), Game.START_HEARTS)
	Game.take_hit()
	assert_eq(_hud.hearts_shown(), Game.START_HEARTS - 1)
	assert_eq(_hud.heart_slots(), Game.START_HEARTS, "a lost heart leaves an empty slot")
	Game.collect_heart()
	Game.collect_heart()
	assert_eq(_hud.hearts_shown(), Game.START_HEARTS + 1)
	assert_eq(_hud.heart_slots(), Game.START_HEARTS + 1, "extra hearts get extra slots")


func test_gems_show_a_slot_each_and_fill_as_they_are_found() -> void:
	_begin(6, 3)
	assert_eq(_hud.gem_slots(), 3)
	assert_eq(_hud.gems_shown(), 0)
	Game.collect_gem(1)
	assert_eq(_hud.gems_shown(), 1)
	Game.collect_gem(1)
	assert_eq(_hud.gems_shown(), 1, "the same gem again changes nothing")
	Game.collect_gem(0)
	Game.collect_gem(2)
	assert_eq(_hud.gems_shown(), 3)


func test_the_coin_counter_follows_the_session() -> void:
	_begin(6)
	assert_eq(_hud.coins_text(), "0 / 6")
	Game.collect_coin()
	Game.collect_coin()
	assert_eq(_hud.coins_text(), "2 / 6")


func test_the_key_only_shows_while_one_is_held() -> void:
	_begin()
	assert_eq(_hud.keys_text(), "")
	Game.collect_key()
	assert_eq(_hud.keys_text(), "x1")
	Game.use_key()
	assert_eq(_hud.keys_text(), "", "spent on a door")


func test_the_level_name_and_hint_are_shown() -> void:
	_hud.set_level("Hollow Climb", "Kick off the walls.")
	assert_eq(_hud.title_text(), "Hollow Climb")
	assert_eq(_hud.hint_text(), "Kick off the walls.")


func test_the_clock_counts_up_with_the_session() -> void:
	_begin()
	Game.tick(12.34)
	await tree.process_frame
	assert_true(_hud.time_text().begins_with("00:12."), "showed %s" % _hud.time_text())


func test_the_medal_beside_the_clock_drops_as_time_passes() -> void:
	_begin()
	await tree.process_frame
	assert_eq(_hud.medal_shown(), Game.MEDAL_GOLD)
	Game.tick(25.0)
	await tree.process_frame
	assert_eq(_hud.medal_shown(), Game.MEDAL_SILVER)
	Game.tick(25.0)
	await tree.process_frame
	assert_eq(_hud.medal_shown(), Game.MEDAL_BRONZE)


func test_a_new_level_resets_what_is_shown() -> void:
	_begin(6, 3)
	Game.collect_coin()
	Game.collect_gem(0)
	Game.collect_key()
	Game.take_hit()
	_begin(9, 3)
	assert_eq(_hud.coins_text(), "0 / 9")
	assert_eq(_hud.gems_shown(), 0)
	assert_eq(_hud.keys_text(), "")
	assert_eq(_hud.hearts_shown(), Game.START_HEARTS)


func test_strip_frame_cuts_one_frame_out_of_a_strip() -> void:
	var frame := HUD.strip_frame(HUD.MEDALS, 3, 1)
	var width := HUD.MEDALS.get_width() / 3.0
	assert_eq(frame.region, Rect2(width, 0.0, width, HUD.MEDALS.get_height()))
	assert_eq(HUD.strip_frame(HUD.MEDALS, 3, 99).region.position.x, width * 2.0, "clamped")
