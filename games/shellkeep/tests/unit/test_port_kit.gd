extends GodotGoTest
## The port kit: the dungeon and a replayable transcript as plain JSON, and the
## seam that keeps the game's logic free of this engine. Together they are what
## makes "this can be rebuilt elsewhere" a checked claim rather than a hope.

const REGENERATE := (
	"stale: run tools/godot.sh --headless --path games/shellkeep"
	+ " --script res://tools/export_port_kit.gd and commit the result"
)

## The files that hold rules and content and nothing else. A port translates
## these; everything outside this list is Godot presentation.
const ENGINE_FREE: PackedStringArray = [
	"res://scripts/shell/vfs_node.gd",
	"res://scripts/shell/vfs.gd",
	"res://scripts/shell/proc_table.gd",
	"res://scripts/shell/shell_io.gd",
	"res://scripts/shell/shell_result.gd",
	"res://scripts/shell/shell_lexer.gd",
	"res://scripts/shell/shell.gd",
	"res://scripts/shell/shell_files.gd",
	"res://scripts/shell/shell_text.gd",
	"res://scripts/shell/shell_procs.gd",
	"res://scripts/shell/man_pages.gd",
	"res://scripts/dungeon_loader.gd",
	"res://scripts/quest_log.gd",
	"res://scripts/room_layout.gd",
	"res://scripts/room_scene.gd",
]

## What an engine-free file may not use, as patterns matched against each line
## of code (comments are skipped): the scene tree, nodes, input, rendering, the
## Game autoload, or anything that needs a running frame loop.
const FORBIDDEN: PackedStringArray = [
	"^extends Node",
	"^signal\\s",
	"^@onready",
	"^@export",
	"\\bawait\\s",
	"\\bget_tree\\(",
	"\\bget_node",
	"\\bpreload\\(",
	"\\bGame\\.",
	"\\bInput\\.",
	"\\bInputEvent",
	"\\bEngine\\.",
	"\\bNode3D\\b",
	"\\bControl\\b",
	"\\bCanvasLayer\\b",
	"\\bMeshInstance",
]


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()


func _stored(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func test_the_committed_dungeon_is_what_the_game_exports() -> void:
	assert_eq(
		FileAccess.get_file_as_string(PortKit.DUNGEON_PATH), PortKit.dungeon_json(), REGENERATE
	)


func test_the_committed_transcript_is_what_the_game_plays() -> void:
	var committed := FileAccess.get_file_as_string(PortKit.TRANSCRIPT_PATH)
	assert_eq(committed, PortKit.transcript_json(), REGENERATE)


func test_exporting_twice_gives_the_same_bytes() -> void:
	assert_eq(PortKit.dungeon_json(), PortKit.dungeon_json())
	assert_eq(PortKit.transcript_json(), PortKit.transcript_json())


func test_the_dungeon_file_holds_everything_a_port_needs() -> void:
	var data := _stored(PortKit.DUNGEON_PATH)
	assert_eq(data["format"], PortKit.DUNGEON_FORMAT)
	assert_eq(data["meta"]["start"], "/keep")
	assert_eq(data["quests"].size(), QuestLog.QUESTS.size())
	assert_eq(data["quests"][0]["id"], "whereami")
	assert_eq(data["procs"].size(), 3)
	assert_eq(data["rules"]["start_hp"], float(Game.START_HP))
	assert_eq(data["layout"]["max_doors"], float(RoomLayout.MAX_DOORS))
	assert_eq(data["themes"].keys(), RoomView.THEMES.keys())
	assert_true(String(data["themes"]["crypt"]["torch"]).begins_with("#"))
	assert_eq(data["manual"]["pages"].size(), ManPages.commands().size())
	assert_true(String(data["manual"]["pages"]["grep"]["text"]).contains("grep -r"))
	assert_eq(data["root"]["children"].size(), 2, "home and keep")


func test_the_tome_is_exported_already_filled() -> void:
	var loaded := DungeonLoader.from_data(_stored(PortKit.DUNGEON_PATH))
	var tome: VfsNode = loaded["vfs"].lookup("/keep/library/tome")
	assert_eq(tome.lines().size(), 262, "no generator needed on the other side")
	assert_false(tome.meta.has("filler"))


func test_the_dungeon_rebuilt_from_json_is_the_dungeon() -> void:
	var from_json := DungeonLoader.from_data(_stored(PortKit.DUNGEON_PATH))
	var from_manifest := DungeonLoader.load_file()
	assert_eq(from_json["errors"].size(), 0, "\n".join(from_json["errors"]))
	var a: Vfs = from_json["vfs"]
	var b: Vfs = from_manifest["vfs"]
	assert_eq(a.walk("/"), b.walk("/"))
	for path in b.walk("/"):
		var mine := a.lookup(path)
		var theirs := b.lookup(path)
		assert_eq(mine.is_dir, theirs.is_dir, path)
		assert_eq(mine.mode, theirs.mode, path)
		assert_eq(mine.owner, theirs.owner, path)
		assert_eq(mine.content, theirs.content, path)
		assert_eq(mine.meta, theirs.meta, path)
		assert_eq(mine.children.keys(), theirs.children.keys(), "%s: creation order" % path)
	assert_eq(from_json["procs"].living().size(), from_manifest["procs"].living().size())
	assert_eq(from_json["meta"], from_manifest["meta"])


func test_the_transcript_replays_exactly_from_the_json_alone() -> void:
	var mismatches := PortKit.replay(
		_stored(PortKit.TRANSCRIPT_PATH), _stored(PortKit.DUNGEON_PATH)
	)
	assert_eq(mismatches.size(), 0, "\n".join(mismatches))


func test_a_replay_notices_a_game_that_behaves_differently() -> void:
	var recorded := _stored(PortKit.TRANSCRIPT_PATH)
	recorded["sessions"][0]["steps"][0]["out"] = "/somewhere/else"
	recorded["sessions"][0]["steps"][3]["gold"] = 9999.0
	var mismatches := PortKit.replay(recorded, _stored(PortKit.DUNGEON_PATH))
	assert_eq(
		Array(mismatches),
		["walkthrough step 1 (pwd): out differs", "walkthrough step 4 (cd cellar): gold differs"]
	)


func test_the_recorded_walkthrough_ends_in_a_win_and_the_unmaking_in_a_loss() -> void:
	var recorded := _stored(PortKit.TRANSCRIPT_PATH)
	assert_eq(recorded["format"], PortKit.TRANSCRIPT_FORMAT)
	var by_name := {}
	for session: Dictionary in recorded["sessions"]:
		by_name[session["name"]] = session["steps"]
	assert_eq(by_name.keys(), ["walkthrough", "mistakes", "unmaking"])
	var last: Dictionary = by_name["walkthrough"][-1]
	assert_eq(last["state"], "WON")
	assert_eq(last["done"], float(QuestLog.QUESTS.size()))
	assert_eq(by_name["unmaking"][-2]["state"], "LOST")
	assert_eq(by_name["mistakes"][-1]["state"], "PLAYING", "mistakes cost nothing but time")


func test_the_transcript_records_the_room_as_well_as_the_shell() -> void:
	var steps: Array = _stored(PortKit.TRANSCRIPT_PATH)["sessions"][0]["steps"]
	assert_false(steps[0]["room"]["lit"], "pwd lights nothing")
	assert_true(steps[1]["room"]["lit"], "ls does")
	assert_eq(steps[1]["room"]["items"].size(), 1)
	assert_eq(steps[1]["room"]["items"][0]["label"], "scroll")
	assert_eq(steps[1]["room"]["items"][0]["text"], "scroll: a text file. cat reads a file.")
	var alcove: Dictionary = steps[4]["room"]["doors"][1]
	assert_eq([alcove["name"], alcove["state"], alcove["named"]], [".alcove", "sealed", true])
	assert_eq(steps[8]["room"]["monsters"][0]["label"], "rat [1207]")
	assert_eq(steps[23]["ask"], "[sudo] password for hero: ")
	assert_eq(steps[24]["prompt"], "[sudo] password for hero: ")


func test_the_logic_files_never_touch_the_engine() -> void:
	var patterns: Array[RegEx] = []
	for pattern in FORBIDDEN:
		patterns.append(RegEx.create_from_string(pattern))
	for path in ENGINE_FREE:
		var source := FileAccess.get_file_as_string(path)
		assert_true(source.contains("\nextends RefCounted\n"), "%s must be plain data" % path)
		for line in source.split("\n"):
			var code := line.strip_edges()
			if code.begins_with("#"):
				continue
			for pattern in patterns:
				var hit := pattern.search(code)
				assert_null(hit, "%s uses the engine: %s" % [path.get_file(), code])


func test_the_seam_check_would_catch_an_engine_call() -> void:
	var caught := 0
	for pattern in FORBIDDEN:
		var regex := RegEx.create_from_string(pattern)
		for code: String in ["extends Node3D", "signal changed", "Game.hurt(1)", "await tree.x"]:
			caught += 1 if regex.search(code) != null else 0
	assert_true(caught >= 4)
	var innocent := RegEx.create_from_string("\\bget_node")
	assert_null(innocent.search("var target_node := sh.vfs.lookup(path)"))


func test_every_logic_file_is_on_the_engine_free_list() -> void:
	var listed := Array(ENGINE_FREE)
	for file in DirAccess.get_files_at("res://scripts/shell"):
		if file.ends_with(".gd"):
			assert_true(listed.has("res://scripts/shell/" + file), file)
