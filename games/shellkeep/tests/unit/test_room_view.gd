extends GodotGoTest
## The room drawn from the filesystem: what can be seen depends on what the
## shell has done. Nothing stands on the floor before ls, dotfiles wait for
## ls -a, doors open once cd has been through them, and monsters come and go
## with their processes.

var _room: RoomView
var _hero: Node3D


func before_each() -> void:
	Game.reset()
	Game.begin()
	_hero = Node3D.new()
	add_node(_hero)
	_room = RoomView.new()
	add_node(_room)
	_room.hero = _hero
	_room.show_room(Game.cwd())


func after_each() -> void:
	await free_node(_room)
	await free_node(_hero)
	Game.reset()


## Runs a command and brings the room up to date, as the main scene does.
func _run(line: String) -> void:
	var from := Game.cwd()
	Game.run_line(line)
	if Game.cwd() != from:
		_room.show_room(Game.cwd())
	_room.refresh()


func test_an_unlisted_room_is_dark_and_bare_but_its_doors_stand() -> void:
	assert_false(_room.is_lit())
	assert_eq(_room.item_names().size(), 0)
	assert_eq(Array(_room.door_names()), ["..", "armoury", "cellar", "crypt", "library"])


func test_ls_lights_the_torches_once_and_puts_the_files_on_pedestals() -> void:
	var lit := record(_room.lit)
	_run("ls")
	assert_true(_room.is_lit())
	assert_eq(Array(_room.item_names()), ["scroll"])
	assert_eq(lit.size(), 1)
	_run("ls")
	assert_eq(lit.size(), 1, "already lit")


func test_a_room_listed_earlier_is_lit_on_arrival() -> void:
	_run("ls cellar")
	_run("cd cellar")
	assert_true(_room.is_lit())
	assert_eq(Array(_room.item_names()), ["scroll", "barrel"])


func test_hidden_things_wait_for_ls_a() -> void:
	_run("cd cellar")
	_run("ls")
	assert_false(_room.door_names().has(".alcove"))
	_run("ls -a")
	assert_true(_room.door_names().has(".alcove"))
	assert_eq(_room.door_state(".alcove"), RoomView.DOOR_SEALED)


func test_a_hidden_file_is_shown_only_after_ls_a() -> void:
	_run("cd ~")
	_run("touch .secret plain")
	_run("ls")
	assert_eq(Array(_room.item_names()), ["journal", "plain"])
	_run("ls -a")
	assert_eq(Array(_room.item_names()), ["journal", ".secret", "plain"])


func test_doors_are_sealed_until_entered_and_barred_without_permission() -> void:
	assert_eq(_room.door_state("cellar"), RoomView.DOOR_SEALED)
	assert_eq(_room.door_state("crypt"), RoomView.DOOR_LOCKED)
	assert_eq(_room.door_state(".."), RoomView.DOOR_OPEN)
	assert_eq(_room.door_state("nowhere"), &"")
	_run("cd cellar")
	_run("cd ..")
	assert_eq(_room.door_state("cellar"), RoomView.DOOR_OPEN)


func test_chmod_turns_a_barred_door_into_a_sealed_one() -> void:
	_run("sudo chmod 755 crypt")
	_run("emberglass")
	assert_eq(_room.door_state("crypt"), RoomView.DOOR_SEALED)


func test_the_root_has_no_way_back() -> void:
	_run("cd /")
	assert_eq(Array(_room.door_names()), ["home", "keep"])


func test_a_door_has_the_same_slot_whether_or_not_it_can_be_seen() -> void:
	_run("cd cellar")
	var hidden := _room.door_slot(".alcove")
	assert_false(hidden.is_empty())
	_run("ls -a")
	assert_eq(_room.door_slot(".alcove"), hidden)
	assert_eq(_room.door_slot(".."), RoomLayout.exit_slot())
	assert_true(_room.door_slot("nowhere").is_empty())


func test_walking_into_a_door_touches_it_once() -> void:
	var touched := record(_room.door_touched)
	var slot := _room.door_slot("cellar")
	var sill: Vector3 = slot["position"] + slot["inward"] * 0.5
	_room.check_doors(Vector3.ZERO)
	assert_eq(touched.size(), 0)
	_room.check_doors(sill)
	_room.check_doors(sill)
	assert_eq(touched.size(), 1, "standing in a doorway is one touch, not one per frame")
	assert_eq(touched[0], ["cellar", RoomView.DOOR_SEALED, null])
	_room.check_doors(Vector3.ZERO)
	_room.check_doors(sill)
	assert_eq(touched.size(), 2, "stepping away and back is a second touch")


func test_redrawing_the_room_does_not_touch_the_door_again() -> void:
	var touched := record(_room.door_touched)
	var slot := _room.door_slot("cellar")
	_hero.global_position = slot["position"] + slot["inward"] * 0.5
	_room.check_doors(_hero.global_position)
	_run("ls")
	_room.check_doors(_hero.global_position)
	assert_eq(touched.size(), 1)


func test_a_point_beside_a_door_or_far_in_front_of_it_does_not_touch() -> void:
	var touched := record(_room.door_touched)
	var slot := _room.door_slot("cellar")
	var position: Vector3 = slot["position"]
	var inward: Vector3 = slot["inward"]
	_room.check_doors(position + inward * (RoomView.DOOR_REACH + 0.3))
	_room.check_doors(position + inward * 0.5 + inward.cross(Vector3.UP) * RoomLayout.DOOR_WIDTH)
	assert_eq(touched.size(), 0)


func test_a_monster_stands_for_each_process_in_the_room() -> void:
	assert_eq(_room.monster_pids().size(), 0)
	_run("cd cellar")
	assert_eq(_room.monster_pids(), [1207])
	var rat := _room.monster(1207)
	assert_eq(rat.proc_name, "rat")
	assert_eq(rat.target, _hero)
	assert_eq(rat.label_text(), "", "its PID is not known until ps")
	_run("ps")
	assert_eq(rat.label_text(), "rat [1207]")


func test_killing_the_process_removes_the_monster() -> void:
	_run("cd cellar")
	var rat := _room.monster(1207)
	_run("kill 1207")
	assert_eq(_room.monster_pids().size(), 0)
	assert_true(rat.frozen, "it is shrinking away, not hunting")
	await tree.create_timer(0.5).timeout
	assert_false(is_instance_valid(rat))


func test_freezing_the_room_freezes_its_monsters_and_newcomers() -> void:
	_run("cd cellar")
	_room.frozen = true
	assert_true(_room.monster(1207).frozen)
	_run("cd /keep/library")
	assert_true(_room.monster(2311).frozen)
	_room.frozen = false
	assert_false(_room.monster(2311).frozen)


func test_an_unchanged_room_is_not_rebuilt() -> void:
	_run("ls")
	var before := _room.get_children()
	_run("pwd")
	_run("cat scroll")
	assert_eq(_room.get_children(), before)
	_run("cd cellar")
	_run("cd ..")
	assert_ne(_room.get_children(), before)


func test_looking_at_something_describes_it() -> void:
	_run("ls")
	var eye := Vector3(0, 1.45, 1.2)
	var at_scroll := (RoomLayout.item_slot(0) + Vector3(0, 1.1, 0) - eye).normalized()
	assert_true(_room.describe_focus(eye, at_scroll).begins_with("scroll: a text file."))
	assert_eq(_room.describe_focus(eye, Vector3.UP), "", "nothing overhead")
	var slot := _room.door_slot("crypt")
	var at_crypt: Vector3 = (slot["position"] + Vector3(0, 1.7, 0) - eye).normalized()
	assert_eq(_room.describe_focus(Vector3(0, 1.45, 0), at_crypt), "", "too far away")
	var near: Vector3 = slot["position"] + slot["inward"] * 3.0 + Vector3(0, 1.45, 0)
	assert_true(_room.describe_focus(near, -slot["inward"]).begins_with("crypt/: barred."))


func test_descriptions_follow_what_the_shell_knows() -> void:
	var eye := Vector3(0, 1.45, 1.2)
	var slot := _room.door_slot("cellar")
	var near: Vector3 = slot["position"] + slot["inward"] * 3.0 + Vector3(0, 1.45, 0)
	assert_true(_room.describe_focus(near, -slot["inward"]).begins_with("A door. Its name is lost"))
	_run("ls")
	assert_true(_room.describe_focus(near, -slot["inward"]).contains("still sealed"))
	_run("cd armoury")
	_run("ls")
	var potion := RoomLayout.item_slot(1) + Vector3(0, 1.1, 0)
	var text := _room.describe_focus(eye, (potion - eye).normalized())
	assert_true(text.contains("no x permission"), text)
	_run("chmod +x potion")
	text = _room.describe_focus(eye, (potion - eye).normalized())
	assert_true(text.begins_with("potion*: a program."), text)


func test_a_room_with_more_files_than_pedestals_still_shows_them_all() -> void:
	_run("cd ~")
	for index in RoomLayout.ITEM_SLOTS + 4:
		Game.run_line("touch file%02d" % index)
	_run("ls")
	assert_eq(_room.item_names().size(), RoomLayout.ITEM_SLOTS + 5)


func test_a_new_directory_becomes_a_door() -> void:
	_run("cd ~")
	_run("mkdir pack")
	assert_eq(Array(_room.door_names()), ["..", "pack"])
	assert_eq(_room.door_state("pack"), RoomView.DOOR_SEALED)


func test_every_theme_names_a_wall_a_floor_and_a_torch() -> void:
	assert_true(RoomView.THEMES.has(RoomView.DEFAULT_THEME))
	for theme: String in RoomView.THEMES:
		for key: String in ["wall", "floor", "torch"]:
			assert_true(RoomView.THEMES[theme].has(key), "%s.%s" % [theme, key])


func test_the_room_is_solid_on_the_world_layer() -> void:
	var slabs := 0
	for child in _room.get_children():
		if child is StaticBody3D:
			slabs += 1
			assert_eq((child as StaticBody3D).collision_layer, 1, "layer 1 = world")
	assert_eq(slabs, 6, "a floor, a ceiling and four walls")


func test_nothing_is_shown_between_rounds() -> void:
	Game.reset()
	_room.refresh()
	_room.show_room("/keep")
	assert_eq(_room.door_names().size(), 0)
	assert_eq(_room.describe_focus(Vector3.ZERO, Vector3.FORWARD), "")
