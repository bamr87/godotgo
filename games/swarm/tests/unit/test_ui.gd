extends GodotGoTest
## What the player reads: the HUD's formatters and reactions, the upgrade
## cards, and the title, pause and end panels.

var _nodes: Array[Node] = []


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	for node in _nodes:
		await free_node(node)
	_nodes.clear()
	Game.reset()


func test_the_wave_line() -> void:
	assert_eq(HUD.format_wave(3, 10), "WAVE 3 / 10")
	assert_eq(HUD.format_wave(0, 10), "WAVE 1 / 10", "before the first wave it names the first")


func test_scores_get_thousands_separators() -> void:
	assert_eq(HUD.format_score(0), "0")
	assert_eq(HUD.format_score(999), "999")
	assert_eq(HUD.format_score(1000), "1,000")
	assert_eq(HUD.format_score(1234567), "1,234,567")
	assert_eq(HUD.format_score(-4500), "-4,500")


func test_the_combo_line_appears_at_two_kills() -> void:
	assert_eq(HUD.format_combo(0, 1), "")
	assert_eq(HUD.format_combo(1, 1), "")
	assert_eq(HUD.format_combo(2, 1), "x1   2 CHAIN")
	assert_eq(HUD.format_combo(17, 4), "x4   17 CHAIN")


func test_level_enemies_and_time() -> void:
	assert_eq(HUD.format_level(4), "LV 4")
	assert_eq(HUD.format_enemies(12), "ENEMIES 12")
	assert_eq(HUD.format_enemies(0), "")
	assert_eq(HUD.format_time(0.0), "0:00")
	assert_eq(HUD.format_time(75.9), "1:15")
	assert_eq(HUD.format_time(-3.0), "0:00")


func test_the_hud_draws_itself_from_a_round_already_running() -> void:
	Game.start(10)
	Game.start_wave(6)
	var hud := _hud()
	assert_eq(hud.wave_text(), "WAVE 1 / 10")
	assert_eq(hud.enemies_text(), "ENEMIES 6")
	assert_eq(hud.score_text(), "0")
	assert_eq(hud.level_text(), "LV 1")
	assert_eq(hud.hull_slots(), Game.BASE_HULL)
	assert_eq(hud.hull_pips(), Game.BASE_HULL)
	assert_eq(hud.combo_text(), "")
	assert_false(hud.boss_visible())


func test_hull_pips_go_dark_one_by_one_and_plating_adds_a_slot() -> void:
	Game.start(10)
	var hud := _hud()
	Game.take_damage()
	assert_eq(hud.hull_pips(), Game.BASE_HULL - 1)
	assert_eq(hud.hull_slots(), Game.BASE_HULL)
	Game.hull_changed.emit(5, 5)
	assert_eq(hud.hull_slots(), 5)
	assert_eq(hud.hull_pips(), 5)
	Game.hull_changed.emit(2, 4)
	assert_eq(hud.hull_slots(), 4)
	assert_eq(hud.hull_pips(), 2)


func test_score_combo_and_the_enemy_count_follow_the_kills() -> void:
	Game.start(10)
	Game.start_wave(8)
	var hud := _hud()
	for i in 5:
		Game.register_kill(100)
	assert_eq(hud.score_text(), "600", "four at x1 and the fifth at x2")
	assert_eq(hud.combo_text(), "x2   5 CHAIN")
	assert_eq(hud.enemies_text(), "ENEMIES 3")
	Game.take_damage()
	assert_eq(hud.combo_text(), "", "a hit breaks the chain on screen too")


func test_the_experience_bar_fills_and_the_level_ticks_over() -> void:
	Game.start(10)
	var hud := _hud()
	Game.add_xp(2)
	assert_almost_eq(hud.xp_fraction(), 2.0 / float(Game.XP_BASE), 0.001)
	Game.add_xp(Game.XP_BASE - 2)
	assert_eq(hud.level_text(), "LV 2")
	assert_almost_eq(hud.xp_fraction(), 0.0, 0.001)


func test_the_build_row_shows_one_icon_per_upgrade_held() -> void:
	Game.start(10)
	var hud := _hud()
	assert_eq(hud.upgrade_icons(), 0)
	var build := Loadout.new()
	build.add(Upgrades.RAPID)
	build.add(Upgrades.RAPID)
	build.add(Upgrades.NOVA)
	hud.set_upgrades(build)
	await tree.process_frame
	assert_eq(hud.upgrade_icons(), 2, "two stacks of one upgrade is one icon")
	hud.set_upgrades(null)
	await tree.process_frame
	assert_eq(hud.upgrade_icons(), 0)


func test_the_boss_bar_shows_updates_and_hides() -> void:
	var hud := _hud()
	hud.set_boss("Brood Mother", 0.4)
	assert_true(hud.boss_visible())
	assert_almost_eq(hud.boss_fraction(), 0.4, 0.001)
	hud.set_boss("Brood Mother", 7.0)
	assert_almost_eq(hud.boss_fraction(), 1.0, 0.001, "clamped")
	hud.clear_boss()
	assert_false(hud.boss_visible())


func test_the_banner_takes_the_latest_announcement() -> void:
	var hud := _hud()
	hud.announce("WAVE 2", false)
	assert_eq(hud.announcement_text(), "WAVE 2")
	hud.announce("BROOD MOTHER", true)
	assert_eq(hud.announcement_text(), "BROOD MOTHER")
	hud.flash_damage()
	hud.set_dash_charge(0.5)


func test_cards_open_on_a_level_with_one_card_per_choice() -> void:
	Game.start(10)
	var cards := _cards()
	assert_false(cards.is_open())
	_level_up()
	assert_true(cards.is_open())
	assert_eq(cards.card_count(), Game.CHOICES_PER_LEVEL)
	for i in cards.card_count():
		assert_eq(cards.card_title(i), Upgrades.title(Game.choices[i]))
	assert_eq(cards.card_title(9), "")


func test_cards_cannot_be_picked_the_instant_they_appear() -> void:
	Game.start(10)
	var cards := _cards()
	_level_up()
	assert_false(cards.is_armed())
	assert_false(cards.choose(0), "a stray click must not spend the choice")
	assert_true(Game.is_choosing())
	cards.arm_now()
	assert_true(cards.is_armed())
	assert_true(cards.choose(0))
	assert_false(cards.is_open())
	assert_true(Game.is_playing())


func test_cards_stay_up_with_a_new_hand_while_levels_are_owed() -> void:
	Game.start(10)
	var cards := _cards()
	Game.add_xp(Game.xp_needed(1) + Game.xp_needed(2))
	Game.deal_pending()
	cards.arm_now()
	assert_true(cards.choose(0))
	assert_true(cards.is_open(), "a second hand is owed")
	assert_false(cards.is_armed(), "and it has to be armed afresh")
	cards.arm_now()
	assert_true(cards.choose(1))
	assert_false(cards.is_open())


func test_cards_that_open_into_a_pending_choice_show_it() -> void:
	Game.start(10)
	_level_up()
	var cards := _cards()
	assert_true(cards.is_open())
	assert_eq(cards.card_count(), Game.CHOICES_PER_LEVEL)


func test_cards_close_if_the_round_is_reset_under_them() -> void:
	Game.start(10)
	var cards := _cards()
	_level_up()
	assert_true(cards.is_open())
	Game.reset()
	assert_false(cards.is_open())


func test_the_end_panel_headlines() -> void:
	assert_eq(Screens.headline(true), "ARENA HELD")
	assert_eq(Screens.headline(false), "HULL BREACHED")
	assert_eq(Screens.rank_line(1), "NEW BEST RUN")
	assert_eq(Screens.rank_line(3), "No. 3 on the board")
	assert_eq(Screens.rank_line(0), "Not on the board this time")


func test_the_stats_line_and_a_table_row() -> void:
	var line := Screens.stats_line(
		{"score": 12500, "wave": 7, "level": 9, "kills": 143, "best_combo": 31, "elapsed": 185.0}
	)
	for piece in ["12,500", "Wave 7", "Level 9", "Kills 143", "Best chain 31", "3:05"]:
		assert_true(line.contains(piece), "'%s' is missing from: %s" % [piece, line])
	var row := Screens.table_row(
		2, {"score": 9000, "wave": 10, "level": 12, "seconds": 600, "won": true}
	)
	for piece in ["2.", "9,000", "wave 10", "lv 12", "10:00", "WON"]:
		assert_true(row.contains(piece), "'%s' is missing from: %s" % [piece, row])
	assert_false(Screens.table_row(1, {"score": 5}).contains("WON"))


func test_the_title_and_pause_panels_show_and_hide() -> void:
	var screens := _screens()
	assert_false(screens.title_visible())
	screens.show_title(1200)
	assert_true(screens.title_visible())
	screens.hide_title()
	assert_false(screens.title_visible())
	screens.show_pause()
	assert_true(screens.pause_visible())
	screens.hide_pause()
	assert_false(screens.pause_visible())


func test_the_end_panel_lists_the_board_and_holds_before_it_can_be_dismissed() -> void:
	var screens := _screens()
	var top: Array[Dictionary] = [
		{"score": 900, "wave": 5, "level": 6, "seconds": 80, "won": false},
		{"score": 400, "wave": 2, "level": 3, "seconds": 40, "won": false},
	]
	screens.show_pause()
	screens.show_end(false, {"score": 400, "wave": 2, "level": 3, "kills": 9}, top, 2)
	assert_true(screens.end_visible())
	assert_false(screens.pause_visible(), "the end panel replaces the pause panel")
	assert_eq(screens.end_headline(), "HULL BREACHED")
	assert_eq(screens.end_rank(), "No. 2 on the board")
	assert_true(screens.end_stats().contains("Wave 2"))
	assert_false(screens.end_ready(), "the shot that ended the round must not skip the summary")
	await tree.process_frame
	assert_eq(screens.end_rows(), 2)
	await tree.create_timer(Screens.END_HOLD + 0.1).timeout
	assert_true(screens.end_ready())


func _level_up() -> void:
	Game.add_xp(Game.xp_needed(Game.level))
	Game.deal_pending()


func _hud() -> HUD:
	var hud := HUD.new()
	add_node(hud)
	_nodes.append(hud)
	return hud


func _cards() -> UpgradeCards:
	var cards := UpgradeCards.new()
	add_node(cards)
	_nodes.append(cards)
	return cards


func _screens() -> Screens:
	var screens := Screens.new()
	add_node(screens)
	_nodes.append(screens)
	return screens
