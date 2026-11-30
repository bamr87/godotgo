extends GodotGoTest
## What a room shows, as plain data: the keep's visibility rules with no scene
## and no engine. This is the layer a port to another engine reuses whole.

const Fixture := preload("res://tests/unit/shell_fixture.gd")

var _sh: Shell


func before_each() -> void:
	_sh = Fixture.build()


func after_each() -> void:
	_sh = null


func _scene(path: String = "") -> Dictionary:
	return RoomScene.snapshot(_sh.vfs, _sh.procs, _sh.cwd if path.is_empty() else path, _sh.user)


func _names(entries: Array) -> Array:
	return entries.map(func(entry: Dictionary) -> String: return entry["name"])


func _door(scene: Dictionary, door_name: String) -> Dictionary:
	for door: Dictionary in scene["doors"]:
		if door["name"] == door_name:
			return door
	return {}


func test_an_unlisted_room_has_doors_without_names_and_nothing_on_the_floor() -> void:
	var scene := _scene()
	assert_false(scene["lit"])
	assert_eq(scene["items"].size(), 0)
	assert_eq(_names(scene["doors"]), ["..", "armoury", "cellar", "crypt", "library", "yard"])
	assert_false(_door(scene, "cellar")["named"])
	assert_true(_door(scene, "..")["named"], "the way back is always known")
	assert_true(String(_door(scene, "cellar")["text"]).begins_with("A door. Its name is lost"))


func test_listing_lights_the_room_names_the_doors_and_shows_the_files() -> void:
	_sh.run("ls")
	var scene := _scene()
	assert_true(scene["lit"])
	assert_eq(_names(scene["items"]), ["scroll"])
	assert_true(_door(scene, "cellar")["named"])
	var scroll: Dictionary = scene["items"][0]
	assert_eq(scroll["label"], "scroll")
	assert_eq(scroll["slot"], 0)
	assert_false(scroll["runnable"])
	assert_eq(scroll["text"], "scroll: a text file. cat reads a file.")


func test_doors_are_dealt_slots_in_byte_order_and_keep_them() -> void:
	var scene := _scene()
	var cellar := _door(scene, "cellar")
	assert_eq(cellar["index"], 1)
	assert_eq(cellar["count"], 5)
	assert_eq(_door(scene, "..")["index"], -1)
	_sh.run("cd cellar")
	assert_eq(_names(_scene()["doors"]), [".."], "the alcove is hidden")
	_sh.run("ls -a")
	var alcove := _door(_scene(), ".alcove")
	assert_eq(alcove["index"], 0)
	assert_true(alcove["hidden"])
	assert_eq(Array(RoomScene.dir_names(_sh.vfs.lookup("/keep/cellar"))), [".alcove"])


func test_a_door_is_sealed_then_open_and_barred_without_permission() -> void:
	_sh.run("ls")
	assert_eq(_door(_scene(), "cellar")["state"], RoomScene.DOOR_SEALED)
	assert_eq(_door(_scene(), "crypt")["state"], RoomScene.DOOR_LOCKED)
	assert_eq(_door(_scene(), "crypt")["mode"], "d---------")
	assert_true(String(_door(_scene(), "crypt")["text"]).begins_with("crypt/: barred."))
	_sh.run("cd cellar")
	var from_above := _scene("/keep")
	assert_eq(_door(from_above, "cellar")["state"], RoomScene.DOOR_OPEN)
	assert_true(String(_door(from_above, "cellar")["text"]).contains("Walk through, or cd cellar"))


func test_a_hidden_room_already_entered_keeps_its_door() -> void:
	_sh.run("cd cellar/.alcove")
	_sh.run("cd ..")
	assert_eq(_names(_scene()["doors"]), ["..", ".alcove"], "you know it is there now")


func test_hidden_files_wait_for_ls_a_but_keep_their_slot() -> void:
	_sh.run("cd ~")
	_sh.run("touch first .second third")
	_sh.run("ls")
	var plain: Array = _scene()["items"]
	assert_eq(_names(plain), ["first", "third"])
	assert_eq(plain[1]["slot"], 2, "the slot between them is the hidden file's")
	_sh.run("ls -a")
	var all: Array = _scene()["items"]
	assert_eq(_names(all), ["first", ".second", "third"])
	assert_true(all[1]["hidden"])


func test_programs_are_marked_and_described_by_what_can_be_done_with_them() -> void:
	_sh.run("cd armoury")
	_sh.run("ls")
	var potion: Dictionary = _scene()["items"][0]
	assert_eq(potion["label"], "potion")
	assert_true(String(potion["text"]).contains("no x permission"))
	_sh.run("chmod +x potion")
	potion = _scene()["items"][0]
	assert_eq(potion["label"], "potion*")
	assert_true(potion["runnable"])
	assert_true(String(potion["text"]).begins_with("potion*: a program."))


func test_scripts_and_empty_files_have_their_own_words() -> void:
	_sh.run("cd ~")
	_sh.run("touch blank")
	_sh.run("echo pwd > spell")
	_sh.run("chmod +x spell")
	_sh.run("ls")
	var items: Array = _scene()["items"]
	assert_eq(items[0]["text"], "blank: an empty file.")
	assert_eq(items[1]["text"], "spell*: a script. Run it as ./spell")
	assert_eq(items[1]["kind"], "file")


func test_monsters_are_the_processes_in_the_room() -> void:
	assert_eq(_scene()["monsters"].size(), 0)
	_sh.run("cd cellar")
	var rat: Dictionary = _scene()["monsters"][0]
	assert_eq(rat["pid"], 1207)
	assert_eq(rat["name"], "rat")
	assert_false(rat["spotted"])
	assert_eq(rat["label"], "", "no PID until ps")
	assert_true(String(rat["text"]).contains("ps shows the PID"))
	_sh.run("ps")
	rat = _scene()["monsters"][0]
	assert_eq(rat["label"], "rat [1207]")
	assert_true(String(rat["text"]).contains("kill ends a process"))
	_sh.run("kill 1207")
	assert_eq(_scene()["monsters"].size(), 0)


func test_the_root_has_no_way_back_and_a_missing_room_is_empty() -> void:
	assert_eq(_names(_scene("/")["doors"]), ["home", "keep"])
	var nowhere := _scene("/nowhere")
	assert_eq(nowhere["doors"].size(), 0)
	assert_eq(nowhere["title"], "")
	assert_eq(_scene("/keep/scroll")["doors"].size(), 0, "a file is not a room")


func test_title_and_theme_come_from_the_manifest() -> void:
	var cellar := _sh.vfs.lookup("/keep/cellar")
	cellar.meta["title"] = "The Cellar"
	cellar.meta["theme"] = "cellar"
	var scene := _scene("/keep/cellar")
	assert_eq(scene["title"], "The Cellar")
	assert_eq(scene["theme"], "cellar")
	assert_eq(_scene("/keep/yard")["title"], "yard", "a room without a title is called by its name")


func test_only_as_many_doors_as_a_room_can_hold_are_shown() -> void:
	_sh.run("cd ~")
	for index in RoomLayout.MAX_DOORS + 3:
		_sh.run("mkdir room%02d" % index)
	assert_eq(_scene()["doors"].size(), RoomLayout.MAX_DOORS + 1, "nine and the way back")


func test_a_snapshot_is_plain_data() -> void:
	_sh.run("ls")
	var scene := _scene()
	var text := JSON.stringify(scene)
	assert_eq(JSON.parse_string(text)["doors"].size(), scene["doors"].size())
	assert_eq(JSON.parse_string(text)["items"][0]["name"], "scroll")
