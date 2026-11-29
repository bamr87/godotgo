extends GodotGoTest
## The HUD: every line on it is the session's state, redrawn on its signals.

const HUD_SCENE := preload("res://scenes/ui/hud.tscn")

var _hud: HUD


func before_each() -> void:
	Game.reset()
	Game.begin()
	_hud = add_scene(HUD_SCENE) as HUD


func after_each() -> void:
	await free_node(_hud)
	Game.reset()


func test_it_shows_the_round_as_it_starts() -> void:
	assert_eq(_hud.health_text(), "5/5")
	assert_eq(_hud.gold_text(), "Gold 0")
	assert_eq(_hud.quest_text(), "Find your bearings  (0 of 15 done)")
	assert_eq(_hud.goal_text(), "Ask the shell where you are standing.")
	assert_eq(_hud.room_text(), "The Gate Hall")
	assert_eq(_hud.path_text(), "/keep")
	assert_eq(_hud.message_text(), "")


func test_completing_a_quest_moves_on_to_the_next() -> void:
	Game.run_line("pwd")
	assert_eq(_hud.quest_text(), "Light the hall  (1 of 15 done)")
	assert_eq(_hud.gold_text(), "Gold 10")


func test_it_leads_on_from_the_quest_just_done_when_the_player_skips_ahead() -> void:
	Game.run_line("cd cellar")
	assert_eq(_hud.quest_text(), "See the unseen  (1 of 15 done)")
	assert_eq(_hud.room_text(), "The Cellar")
	assert_eq(_hud.path_text(), "/keep/cellar")


func test_health_is_drawn_as_pips() -> void:
	Game.hurt(2)
	assert_eq(_hud.health_text(), "3/5")
	Game.heal(1)
	assert_eq(_hud.health_text(), "4/5")
	for line: String in ["cd armoury", "chmod +x potion", "./potion"]:
		Game.run_line(line)
	assert_eq(_hud.health_text(), "7/7", "the potion adds pips")


func test_the_mode_line_and_crosshair_follow_the_keyboard() -> void:
	_hud.set_typing(true)
	assert_eq(_hud.mode_text(), HUD.TYPING_HINT)
	assert_false(_hud.get_node("%Crosshair").visible)
	_hud.set_typing(false)
	assert_eq(_hud.mode_text(), HUD.WALKING_HINT)
	assert_true(_hud.get_node("%Crosshair").visible)


func test_the_focus_line_is_whatever_it_is_given() -> void:
	_hud.set_focus_text("scroll: a text file.")
	assert_eq(_hud.focus_text(), "scroll: a text file.")


func test_winning_and_losing_put_up_a_banner() -> void:
	assert_eq(HUD.message_for(Session.State.PLAYING, "", 0), "")
	assert_true(HUD.message_for(Session.State.WON, "", 590).contains("590 gold"))
	assert_true(HUD.message_for(Session.State.LOST, "sigil", 0).contains("The sigil is gone"))
	Game.add_score(40)
	Game.win()
	assert_true(_hud.message_text().begins_with("The keep is yours.  40 gold."))


func test_losing_names_what_was_unmade() -> void:
	for line: String in ["sudo rm -r crypt", "emberglass"]:
		Game.run_line(line)
	assert_true(_hud.message_text().begins_with("The crown is gone"))


func test_every_quest_done_is_said_plainly() -> void:
	for id in Game.quests.open_ids():
		Game.quests.complete(id)
	Game.advance(Game.goal)
	assert_eq(_hud.quest_text(), "Quests 15 of 15")
	assert_eq(_hud.goal_text(), "Every quest is done.")


func test_between_rounds_it_is_blank_rather_than_broken() -> void:
	Game.reset()
	assert_eq(_hud.room_text(), "")
	assert_eq(_hud.path_text(), "")
	assert_eq(_hud.message_text(), "")
