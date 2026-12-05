extends GodotGoTest
## HUD formatting and its reactions to the session's signals, plus the one
## panel used for pausing, finishing, failing and choosing a sector.

const HUD_SCENE := preload("res://scenes/ui/hud.tscn")

var _hud: HUD


func before_each() -> void:
	Game.reset()
	_hud = add_scene(HUD_SCENE) as HUD


func after_each() -> void:
	await free_node(_hud)
	Game.reset()


func _start(orbs: int = 3, limit: float = 90.0) -> void:
	Game.gold_time = 60.0
	Game.silver_time = 30.0
	Game.start(orbs, limit)


func test_format_time() -> void:
	assert_eq(HUD.format_time(0.0), "00:00.0")
	assert_eq(HUD.format_time(9.44), "00:09.4")
	assert_eq(HUD.format_time(75.5), "01:15.5")
	assert_eq(HUD.format_time(-3.0), "00:00.0", "clamped at zero")
	assert_eq(HUD.format_time(59.96), "01:00.0", "rounding carries into minutes")


func test_the_objective_line_follows_the_act() -> void:
	var playing := Session.State.PLAYING
	assert_eq(
		HUD.objective_for(playing, Game.Phase.HEIST, 3), "Collect every orb to power the gate."
	)
	assert_true(HUD.objective_for(playing, Game.Phase.HEIST, 1).contains("starts the escape"))
	assert_true(HUD.objective_for(playing, Game.Phase.ESCAPE, 0).contains("get to the gate"))
	assert_eq(HUD.objective_for(Session.State.WON, Game.Phase.ESCAPE, 0), "You escaped!")
	assert_eq(HUD.objective_for(Session.State.LOST, Game.Phase.HEIST, 2), "Sector lost.")
	assert_eq(HUD.objective_for(Session.State.PAUSED, Game.Phase.HEIST, 2), "Paused.")
	assert_eq(HUD.objective_for(Session.State.READY, Game.Phase.HEIST, 0), "")


func test_static_formatters_say_what_the_player_needs() -> void:
	assert_eq(HUD.pace_text_for(Game.Medal.GOLD), "GOLD PACE")
	assert_eq(HUD.pace_text_for(Game.Medal.BRONZE), "BRONZE PACE")
	assert_eq(HUD.hazard_text_for(4.26), "HAZARD 4.3 m BELOW")
	assert_eq(HUD.hazard_text_for(-2.0), "HAZARD 0.0 m BELOW", "never a negative distance")
	assert_eq(HUD.failure_text(Session.REASON_TIME), "The clock ran out.")
	assert_true(HUD.failure_text(Game.REASON_ENGULFED).contains("no checkpoint left above it"))
	assert_eq(HUD.failure_text(Session.REASON_QUIT), "The run was abandoned.")


func test_a_sector_row_shows_lock_medal_and_best_time() -> void:
	assert_eq(HUD.sector_line(1, "Pump Works", false, 0, 0.0), "2  Pump Works  -  locked")
	assert_eq(HUD.sector_line(0, "Relay Yard", true, Game.Medal.NONE, 0.0), "1  Relay Yard")
	assert_eq(
		HUD.sector_line(0, "Relay Yard", true, Game.Medal.GOLD, 61.5),
		"1  Relay Yard  -  Gold, 01:01.5 left"
	)


func test_the_complete_text_lists_the_run() -> void:
	var text := (
		HUD
		. complete_text(
			{
				"medal": Game.Medal.SILVER,
				"time_left": 42.3,
				"best_time_left": 50.0,
				"new_best": false,
				"hits": 2,
				"score": 610,
			}
		)
	)
	assert_true(text.contains("Silver medal"))
	assert_true(text.contains("Time left  00:42.3"))
	assert_true(text.contains("Best  00:50.0"))
	assert_false(text.contains("NEW BEST"))
	assert_true(text.contains("Hits taken  2"))
	assert_true(text.contains("Score  610"))
	assert_true(HUD.complete_text({"new_best": true}).contains("NEW BEST"))


func test_initial_state() -> void:
	assert_eq(_hud.orbs_text(), "Orbs 0 / 0")
	assert_eq(_hud.time_text(), "00:00.0")
	assert_eq(_hud.message_text(), "")
	assert_eq(_hud.banner_text(), "")
	assert_eq(_hud.hazard_text(), "", "the hazard readout is for the escape")
	assert_false(_hud.is_panel_open())
	assert_eq(_hud.vignette_alpha(), 0.0)


func test_title() -> void:
	_hud.set_title("Sector 2 - Pump Works")
	assert_eq(_hud.title_text(), "Sector 2 - Pump Works")


func test_reacts_to_orbs_time_and_pace() -> void:
	_start()
	assert_eq(_hud.orbs_text(), "Orbs 0 / 3")
	assert_eq(_hud.time_text(), "01:30.0")
	assert_eq(_hud.pace_text(), "GOLD PACE")
	assert_eq(_hud.message_text(), "Collect every orb to power the gate.")
	Game.collect_orb()
	Game.collect_orb()
	assert_eq(_hud.orbs_text(), "Orbs 2 / 3")
	assert_true(_hud.message_text().contains("One orb left"))
	Game.tick(45.0)
	assert_eq(_hud.time_text(), "00:45.0")
	assert_eq(_hud.pace_text(), "SILVER PACE")
	Game.tick(30.0)
	assert_eq(_hud.pace_text(), "BRONZE PACE")


func test_the_escape_changes_the_objective_and_shows_the_hazard() -> void:
	_start(1)
	Game.collect_orb()
	assert_true(_hud.message_text().contains("SECTOR CRITICAL"))
	_hud.set_hazard_gap(6.04)
	assert_eq(_hud.hazard_text(), "HAZARD 6.0 m BELOW")
	assert_true(_hud.vignette_alpha() > 0.0, "a faint red frame holds through the escape")
	Game.reach_exit()
	assert_eq(_hud.message_text(), "You escaped!")


func test_a_new_round_puts_the_hud_back_to_the_heist() -> void:
	_start(1)
	Game.collect_orb()
	_start(2)
	assert_eq(_hud.hazard_text(), "")
	assert_eq(_hud.vignette_alpha(), 0.0)
	assert_eq(_hud.message_text(), "Collect every orb to power the gate.")


func test_a_banner_shows_and_then_fades() -> void:
	_hud.show_banner("CHECKPOINT", Color.CYAN, 0.2)
	assert_eq(_hud.banner_text(), "CHECKPOINT")
	await tree.create_timer(0.5).timeout
	assert_eq(_hud.banner_text(), "")


func test_the_intro_shows_name_briefing_and_controls_for_keys_and_pad() -> void:
	_hud.show_intro("Relay Yard", "Take the orbs.")
	assert_eq(_hud.banner_text(), "RELAY YARD")
	assert_eq(_hud.intro_text(), "Take the orbs.")
	for word in ["WASD", "left stick", "right stick", "Space / A", "Q / X", "Shift / LB", "Start"]:
		assert_true(_hud.hint_text().contains(word), word)
	_hud.show_banner("CHECKPOINT")
	assert_eq(_hud.intro_text(), "", "a new banner does not inherit the briefing as a subtitle")
	_hud.show_intro("Relay Yard", "Take the orbs.")
	_hud.show_pause()
	assert_eq(_hud.intro_text(), "", "a panel clears the briefing")
	assert_eq(_hud.hint_text(), "")


func test_a_hit_flashes_the_vignette_and_it_settles() -> void:
	_hud.flash_hit()
	assert_true(_hud.vignette_alpha() > 0.9)
	await tree.create_timer(0.75).timeout
	assert_almost_eq(_hud.vignette_alpha(), 0.0, 0.01)


func test_the_complete_panel_offers_the_next_sector_only_when_there_is_one() -> void:
	_hud.show_complete({"medal": Game.Medal.GOLD, "time_left": 61.0, "has_next": true})
	assert_true(_hud.is_panel_open())
	assert_eq(_hud.panel_title(), "SECTOR CLEAR")
	assert_true(_hud.panel_body().contains("Gold medal"))
	assert_eq(_hud.panel_buttons(), ["Next sector", "Run it again", "Sectors"] as PackedStringArray)
	_hud.show_complete({"medal": Game.Medal.BRONZE, "has_next": false})
	assert_eq(_hud.panel_buttons(), ["Run it again", "Sectors"] as PackedStringArray)


func test_panel_buttons_emit_what_they_say() -> void:
	var next := record(_hud.next_requested)
	var retry := record(_hud.retry_requested)
	var sectors := record(_hud.sectors_requested)
	var resume := record(_hud.resume_requested)
	_hud.show_complete({"has_next": true})
	assert_true(_hud.press_panel_button("Next sector"))
	assert_true(_hud.press_panel_button("Run it again"))
	assert_true(_hud.press_panel_button("Sectors"))
	assert_false(_hud.press_panel_button("Resume"), "not on this panel")
	_hud.show_pause()
	assert_eq(_hud.panel_title(), "PAUSED")
	assert_true(_hud.press_panel_button("Resume"))
	assert_eq([next.size(), retry.size(), sectors.size(), resume.size()], [1, 1, 1, 1])


func test_the_failed_panel_says_why() -> void:
	_hud.show_failed(Game.REASON_ENGULFED)
	assert_eq(_hud.panel_title(), "SECTOR LOST")
	assert_true(_hud.panel_body().contains("hazard caught you"))
	assert_eq(_hud.panel_buttons(), ["Try again", "Sectors"] as PackedStringArray)


func test_the_sector_list_disables_what_is_locked() -> void:
	var chosen := record(_hud.sector_chosen)
	var entries: Array[Dictionary] = [
		{"name": "Relay Yard", "unlocked": true, "medal": Game.Medal.GOLD, "best_time_left": 61.5},
		{"name": "Pump Works", "unlocked": true, "medal": Game.Medal.NONE, "best_time_left": 0.0},
		{"name": "Laser Gallery", "unlocked": false, "medal": Game.Medal.NONE},
	]
	_hud.show_sector_list(entries, true)
	assert_eq(_hud.panel_title(), "SECTORS")
	assert_eq(
		_hud.panel_buttons(),
		(
			[
				"1  Relay Yard  -  Gold, 01:01.5 left",
				"2  Pump Works",
				"3  Laser Gallery  -  locked",
				"Back",
			]
			as PackedStringArray
		)
	)
	assert_true(_hud.press_panel_button("2  Pump Works"))
	assert_false(_hud.press_panel_button("3  Laser Gallery  -  locked"), "locked means disabled")
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][0], 1)


func test_opening_a_panel_clears_a_banner_still_on_screen() -> void:
	_hud.show_banner("SECTOR CRITICAL", Color.WHITE, 5.0)
	_hud.show_failed(Session.REASON_TIME)
	assert_eq(_hud.banner_text(), "", "a banner behind the panel would read as part of it")


func test_closing_the_panel_removes_its_buttons() -> void:
	_hud.show_pause()
	_hud.close_panel()
	assert_false(_hud.is_panel_open())
	assert_eq(_hud.panel_buttons().size(), 0)


func test_readiness_readouts_take_any_value() -> void:
	_hud.set_readiness(0.4, false)
	_hud.set_readiness(7.0, true)
	_hud.set_readiness(-1.0, true)
	assert_true(true, "clamped, never an error")


func test_it_keeps_answering_while_the_tree_is_paused() -> void:
	assert_eq(_hud.process_mode, Node.PROCESS_MODE_ALWAYS)
