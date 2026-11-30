extends GodotGoTest
## The whole game in its scene: the round starts, typing freezes the world,
## changing directory moves the hero to the right door, and walking into a door
## types the command it stands for.

const MAIN_SCENE := preload("res://scenes/main.tscn")

var _main: Main


func before_each() -> void:
	Game.reset()
	_main = add_scene(MAIN_SCENE) as Main
	await tree.process_frame


func after_each() -> void:
	await free_node(_main)
	Game.reset()


## Walks the hero onto the sill of a door and lets the room notice.
func _walk_into(door_name: String) -> void:
	var slot := _main.room.door_slot(door_name)
	_main.room.check_doors(Vector3.ZERO)
	_main.room.check_doors(slot["position"] + slot["inward"] * 0.5)


## Sends a key press and release through the window, as a keyboard would.
func _press(keycode: Key, unicode := 0, ctrl := false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.physical_keycode = keycode
		event.unicode = unicode if pressed else 0
		event.ctrl_pressed = ctrl
		event.pressed = pressed
		tree.root.push_input(event)


## Types [param text] one key at a time.
func _type(text: String) -> void:
	for character in text:
		_press(character.to_upper().unicode_at(0) as Key, character.unicode_at(0))


func test_the_scene_starts_a_round_in_the_gate_hall() -> void:
	assert_true(Game.is_playing())
	assert_eq(Game.goal, QuestLog.QUESTS.size())
	assert_eq(_main.room.path, "/keep")
	assert_eq(_main.hud.room_text(), "The Gate Hall")
	assert_true(_main.terminal.output_text().contains("You wake on cold flagstones"))
	assert_eq(_main.room.hero, _main.player)


func test_the_main_scene_is_the_projects_main_scene() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), MAIN_SCENE.resource_path)
	assert_true(Game is Session)


func test_it_opens_at_the_prompt_with_the_world_held_still() -> void:
	assert_true(_main.terminal.is_focused())
	assert_false(_main.player.controls_enabled)
	assert_true(_main.room.frozen)
	assert_eq(_main.hud.mode_text(), HUD.TYPING_HINT)


func test_leaving_the_prompt_hands_the_keys_to_the_hero() -> void:
	_main.terminal.blur()
	assert_true(_main.player.controls_enabled)
	assert_false(_main.room.frozen)
	assert_eq(_main.hud.mode_text(), HUD.WALKING_HINT)
	_main.terminal.focus()
	assert_false(_main.player.controls_enabled)


func test_the_view_sits_in_the_middle_of_the_screen_the_terminal_leaves() -> void:
	assert_almost_eq(Main.view_shift_for(false), 0.5 - TerminalPanel.COMPACT_TOP * 0.5)
	assert_true(Main.view_shift_for(true) > Main.view_shift_for(false))
	var crosshair: Control = _main.hud.get_node("%Crosshair")
	assert_almost_eq(crosshair.anchor_top, 0.5 - Main.view_shift_for(false), 0.001)


func test_going_deeper_sets_the_hero_down_inside_the_way_back() -> void:
	_main.terminal.submit("cd cellar")
	assert_eq(_main.room.path, "/keep/cellar")
	var expected := RoomLayout.arrival(RoomLayout.exit_slot())
	assert_eq(_main.player.global_position, expected["position"])
	assert_almost_eq(_main.player.look_direction().z, -1.0)


func test_going_up_sets_the_hero_down_at_the_door_they_came_out_of() -> void:
	_main.terminal.submit("cd cellar")
	_main.terminal.submit("cd ..")
	var expected := RoomLayout.arrival(_main.room.door_slot("cellar"))
	assert_eq(_main.player.global_position, expected["position"])
	assert_almost_eq(_main.player.look_direction().dot(expected["facing"]), 1.0)


func test_a_jump_across_the_keep_sets_the_hero_down_in_the_middle() -> void:
	_main.terminal.submit("cd /keep/library")
	var by_door: Vector3 = RoomLayout.arrival(RoomLayout.exit_slot())["position"]
	assert_eq(_main.player.global_position, by_door, "a full path to a child is still a door")
	_main.terminal.submit("cd ../cellar/.alcove")
	assert_eq(_main.room.path, "/keep/cellar/.alcove")
	assert_eq(_main.player.global_position, RoomLayout.centre_arrival()["position"])


func test_the_room_follows_the_filesystem() -> void:
	assert_false(_main.room.is_lit())
	_main.terminal.submit("ls")
	assert_true(_main.room.is_lit())
	assert_eq(Array(_main.room.item_names()), ["scroll"])


func test_walking_into_a_sealed_door_explains_cd_and_goes_nowhere() -> void:
	_walk_into("cellar")
	assert_eq(Game.cwd(), "/keep")
	assert_true(_main.terminal.output_text().contains("The door is sealed."))
	assert_true(_main.terminal.output_text().contains("cd cellar"))
	assert_eq(Game.shell.history.size(), 0, "nothing was typed for the player")


func test_walking_into_an_open_door_types_the_cd_it_stands_for() -> void:
	_main.terminal.submit("cd cellar")
	_main.terminal.submit("cd ..")
	_walk_into("cellar")
	assert_eq(Game.cwd(), "/keep/cellar")
	var lines := _main.terminal.output_text().split("\n", false)
	assert_eq(lines[-1], "hero@keep:/keep$ cd cellar", "the command is shown as if typed")


func test_walking_out_through_the_way_back_is_cd_dot_dot() -> void:
	_main.terminal.submit("cd cellar")
	_walk_into("..")
	assert_eq(Game.cwd(), "/keep")
	assert_eq(Game.shell.history[-1], "cd ..")


func test_walking_into_a_barred_door_shows_what_bash_says() -> void:
	_walk_into("crypt")
	assert_eq(Game.cwd(), "/keep")
	assert_true(_main.terminal.output_text().contains("bash: cd: crypt: Permission denied"))


func test_door_names_that_need_quoting_are_quoted() -> void:
	assert_eq(Main.door_command("cellar"), "cd cellar")
	assert_eq(Main.door_command(".alcove"), "cd .alcove")
	assert_eq(Main.door_command(".."), "cd ..")
	assert_eq(Main.door_command("my pack"), "cd 'my pack'")
	_main.terminal.submit("cd ~")
	_main.terminal.submit("mkdir 'my pack'")
	_main.terminal.submit("cd 'my pack'")
	_main.terminal.submit("cd ..")
	_walk_into("my pack")
	assert_eq(Game.cwd(), "/home/hero/my pack")


func test_a_fall_carries_the_hero_back_to_the_gate_hall() -> void:
	_main.terminal.submit("cd cellar")
	Game.hurt(99, "rat")
	assert_eq(_main.room.path, "/keep")
	assert_eq(
		_main.player.global_position, RoomLayout.arrival(_main.room.door_slot("cellar"))["position"]
	)
	assert_true(_main.terminal.output_text().contains("The rat gets the better of you"))


func test_a_monster_in_the_room_hunts_the_hero_once_they_stop_typing() -> void:
	_main.terminal.submit("cd cellar")
	var rat := _main.room.monster(1207)
	assert_true(rat.frozen)
	_main.terminal.blur()
	assert_false(rat.frozen)
	await physics_frames(int(Monster.WAKE_TIME * 60.0) + 20)
	assert_eq(rat.state(), &"chase")
	assert_true(rat.position.distance_to(RoomLayout.monster_slot(0)) > 0.1)


func test_the_hero_stands_on_the_floor_and_is_stopped_by_a_wall() -> void:
	_main.terminal.blur()
	await physics_frames(20)
	assert_true(_main.player.is_on_floor())
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(240)
	Input.action_release(Player.ACTION_FORWARD)
	var north := -RoomLayout.DEPTH * 0.5
	assert_true(_main.player.global_position.z > north, "the wall is solid")
	assert_true(_main.player.global_position.z < north + 1.0, "and was reached")
	assert_eq(Game.cwd(), "/keep", "the bare wall between two doors is not a door")


func test_backing_out_through_the_way_back_changes_directory() -> void:
	var moved := record(Game.room_changed)
	_main.terminal.blur()
	Input.action_press(Player.ACTION_BACK)
	for frame in 200:
		if moved.is_empty():
			await physics_frames(1)
	Input.action_release(Player.ACTION_BACK)
	assert_eq(moved[0], ["/keep", "/", null], "walking into .. is cd ..")


func test_looking_at_something_fills_the_focus_line() -> void:
	_main.terminal.submit("ls")
	_main.terminal.blur()
	await physics_frames(3)
	assert_true(_main.hud.focus_text().begins_with("scroll: a text file."))


func test_playing_the_walkthrough_in_the_scene_wins() -> void:
	for line in PortKit.WALKTHROUGH:
		_main.terminal.submit(line)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(_main.room.path, "/keep/crypt")
	assert_true(_main.hud.message_text().begins_with("The keep is yours."))
	assert_eq(_main.room.monster_pids().size(), 0, "the lich is gone from the room")


func test_typing_at_the_prompt_and_pressing_enter_runs_the_command() -> void:
	_type("pwd")
	assert_eq(_main.terminal.input_text(), "pwd")
	_press(KEY_ENTER)
	assert_eq(Array(Game.shell.history), ["pwd"])
	assert_eq(_main.terminal.input_text(), "")
	assert_true(_main.terminal.is_focused(), "the prompt keeps the keyboard after Enter")
	_type("ls -a")
	_press(KEY_ENTER)
	assert_eq(Game.shell.history[-1], "ls -a")
	assert_true(_main.room.is_lit())


func test_the_keys_a_terminal_has_work_at_the_prompt() -> void:
	_type("pwd")
	_press(KEY_ENTER)
	_press(KEY_UP)
	assert_eq(_main.terminal.input_text(), "pwd", "Up recalls the last command")
	_press(KEY_DOWN)
	assert_eq(_main.terminal.input_text(), "")
	_type("cat sc")
	_press(KEY_TAB)
	assert_eq(_main.terminal.input_text(), "cat scroll ", "Tab completes")
	assert_true(_main.terminal.is_focused(), "and does not move the focus away")
	_press(KEY_C, 0, true)
	assert_eq(_main.terminal.input_text(), "", "Ctrl+C drops the line")
	_press(KEY_ESCAPE)
	assert_false(_main.terminal.is_focused(), "Esc leaves the prompt")
	assert_true(_main.player.controls_enabled)


func test_letters_are_steps_not_text_while_walking() -> void:
	_press(KEY_ESCAPE)
	_type("wasd")
	assert_eq(_main.terminal.input_text(), "")
	assert_eq(Game.shell.history.size(), 0)


func test_enter_escape_or_t_returns_to_the_prompt_without_typing_anything() -> void:
	for key: Key in [KEY_ENTER, KEY_ESCAPE, KEY_T]:
		_main.terminal.blur()
		_press(key, 116 if key == KEY_T else 0)
		assert_true(_main.terminal.is_focused(), OS.get_keycode_string(key))
		assert_eq(_main.terminal.input_text(), "", OS.get_keycode_string(key))
	assert_eq(Game.shell.history.size(), 0, "the Enter that opened the prompt ran nothing")


func test_r_restarts_only_once_the_round_is_over() -> void:
	_press(KEY_ESCAPE)
	_press(KEY_R, 114)
	assert_true(Game.is_playing(), "R mid-run would throw away the player's progress")
	Game.win()
	_press(KEY_R, 114)
	assert_eq(Game.state, Session.State.READY)


func test_the_mouse_wheel_does_not_leave_the_prompt_but_a_click_does() -> void:
	for button: MouseButton in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP]:
		var wheel := InputEventMouseButton.new()
		wheel.button_index = button
		wheel.pressed = true
		wheel.position = Vector2(640, 100)
		assert_false(Main.is_click(wheel))
		tree.root.push_input(wheel)
		assert_true(_main.terminal.is_focused(), "scrolling is not leaving")
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = Vector2(640, 100)
	assert_true(Main.is_click(click))
	tree.root.push_input(click)
	assert_false(_main.terminal.is_focused())


func test_leaving_a_password_question_abandons_it() -> void:
	_main.terminal.submit("sudo ls crypt")
	assert_true(Game.shell.awaiting_password())
	_press(KEY_ESCAPE)
	assert_false(Game.shell.awaiting_password())
	assert_eq(_main.terminal.prompt_text(), "hero@keep:/keep$ ")


func test_a_door_is_never_taken_for_a_password() -> void:
	_main.terminal.submit("sudo ls crypt")
	_walk_into("..")
	assert_eq(Game.cwd(), "/", "the door worked")
	assert_false(_main.terminal.output_text().contains("Sorry, try again"))


func test_restart_resets_the_round() -> void:
	_main.terminal.submit("pwd")
	_main.restart()
	assert_eq(Game.state, Session.State.READY)
	assert_null(Game.shell)


func test_every_sound_is_loaded_and_an_unknown_one_is_ignored() -> void:
	for sound: StringName in Main.SOUNDS:
		assert_not_null(Main.SOUNDS[sound], String(sound))
	assert_eq(Main.SOUNDS.size(), 8)
	_main.play_sound(&"door")
	_main.play_sound(&"no-such-sound")
