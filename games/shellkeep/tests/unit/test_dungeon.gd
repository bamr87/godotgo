extends GodotGoTest
## The manifest loader, and the shipped dungeon it loads: that it parses
## cleanly, that everything the rules rely on is where they expect it, and that
## nothing a quest asks for is unreachable.

const SMALL := """# a comment
@meta start=/hall home=/home/hero sudo=open

@dir /hall title="The Hall" theme=hall
@dir /home/hero owner=hero
@dir /vault mode=700 owner=hero
@file /hall/scroll kind=scroll
First line.
  # indented, and not a comment
@end
@file /hall/chest mode=755 program=coins gold=5
@end
@proc /hall name=bat pid=42 owner=hero stubborn=1 damage=2 death="It drops."
"""


func _load(text: String) -> Dictionary:
	return DungeonLoader.parse(text)


func test_directives_build_the_tree() -> void:
	var dungeon := _load(SMALL)
	var vfs: Vfs = dungeon["vfs"]
	assert_eq(dungeon["errors"].size(), 0, "\n".join(dungeon["errors"]))
	assert_eq(dungeon["meta"], {"start": "/hall", "home": "/home/hero", "sudo": "open"})
	assert_eq(vfs.lookup("/hall").meta, {"title": "The Hall", "theme": "hall"})
	assert_eq(vfs.lookup("/home/hero").owner, "hero")
	assert_eq(vfs.lookup("/home").owner, "root", "a parent made on the way belongs to root")
	assert_eq(vfs.lookup("/vault").mode_string(), "drwx------")


func test_a_file_body_is_kept_verbatim() -> void:
	var vfs: Vfs = _load(SMALL)["vfs"]
	var scroll := vfs.lookup("/hall/scroll")
	assert_eq(scroll.content, "First line.\n  # indented, and not a comment")
	assert_eq(scroll.kind(), "scroll")
	var chest := vfs.lookup("/hall/chest")
	assert_eq(chest.content, "")
	assert_true(chest.is_executable())
	assert_eq(chest.meta, {"program": "coins", "gold": "5"})


func test_a_process_carries_its_attributes() -> void:
	var procs: ProcTable = _load(SMALL)["procs"]
	var bat := procs.find(42)
	assert_eq(bat["name"], "bat")
	assert_eq(bat["cwd"], "/hall")
	assert_eq(bat["owner"], "hero")
	assert_true(bat["stubborn"])
	assert_eq(bat["meta"], {"damage": "2", "death": "It drops."})


func test_mistakes_are_reported_with_their_line() -> void:
	var broken := "@dir relative\n@teleport /x\nstray text\n@file /a"
	var errors: PackedStringArray = _load(broken)["errors"]
	assert_eq(errors.size(), 4)
	assert_true(errors[0].contains("line 1") and errors[0].contains("absolute path"))
	assert_true(errors[1].contains("unknown directive @teleport"))
	assert_true(errors[2].contains("text outside a file"))
	assert_true(errors[3].contains("@file without @end"))


func test_problems_that_need_the_whole_manifest_are_caught() -> void:
	var errors: PackedStringArray = _load("@meta start=/nowhere\n@proc /gone name=bat")["errors"]
	assert_eq(errors.size(), 2)
	assert_true(errors[0].contains("start=/nowhere is not a directory"))
	assert_true(errors[1].contains("bat stalks /gone"))
	assert_true(_load("@dir /a mode=rwx")["errors"][0].contains("bad mode rwx"))
	assert_true(_load("@file /a\n@end\n@dir /a/b")["errors"][0].contains("runs through a file"))


func test_a_missing_manifest_is_an_error_not_a_crash() -> void:
	var dungeon := DungeonLoader.load_file("res://dungeon/nothing.txt")
	assert_true(dungeon["errors"][0].contains("cannot read"))
	assert_not_null(dungeon["vfs"])


func test_filler_is_the_same_every_time_and_keeps_the_body_in_order() -> void:
	var body := PackedStringArray(["FIRST", "SECOND"])
	var lines := DungeonLoader.with_filler(body, 50, 7)
	assert_eq(lines.size(), 52)
	assert_eq(lines, DungeonLoader.with_filler(body, 50, 7))
	assert_ne(lines, DungeonLoader.with_filler(body, 50, 8))
	var first := lines.find("FIRST")
	var second := lines.find("SECOND")
	assert_true(first >= 10 and second > first and second <= 42, "buried, in order")
	assert_true(lines[0].begins_with("Entry 1. "))


func test_the_shipped_dungeon_loads_without_errors() -> void:
	var dungeon := DungeonLoader.load_file()
	assert_eq(dungeon["errors"].size(), 0, "\n".join(dungeon["errors"]))
	assert_eq(dungeon["meta"]["start"], "/keep")
	assert_eq(dungeon["meta"]["home"], "/home/hero")


func test_every_room_has_a_title_and_a_theme_the_view_knows() -> void:
	var vfs: Vfs = DungeonLoader.load_file()["vfs"]
	var rooms := 0
	for path in vfs.walk("/"):
		var node := vfs.lookup(path)
		if node.is_dir:
			rooms += 1
			assert_true(node.meta.has("title"), path)
			assert_true(RoomView.THEMES.has(node.meta.get("theme", "")), path)
	assert_eq(rooms, 23)


func test_every_room_fits_the_doors_and_pedestals_a_room_can_hold() -> void:
	var vfs: Vfs = DungeonLoader.load_file()["vfs"]
	for path in vfs.walk("/"):
		var node := vfs.lookup(path)
		if not node.is_dir:
			continue
		var doors := 0
		for child_name in node.child_names():
			doors += 1 if node.child(child_name).is_dir else 0
		assert_true(doors <= RoomLayout.MAX_DOORS, "%s has %d doors" % [path, doors])
		assert_true(node.children.size() - doors <= RoomLayout.ITEM_SLOTS, path)


func test_every_scroll_fits_the_terminal() -> void:
	var vfs: Vfs = DungeonLoader.load_file()["vfs"]
	var scrolls := 0
	for path in vfs.walk("/"):
		var node := vfs.lookup(path)
		if node.is_dir or node.kind() != "scroll":
			continue
		scrolls += 1
		var lines := node.lines()
		assert_true(
			lines.size() <= 15, "%s is %d lines: the top would scroll away" % [path, lines.size()]
		)
		for line in lines:
			assert_true(line.length() <= 76, "%s has a %d-character line" % [path, line.length()])
	assert_eq(scrolls, 7, "one lesson per taught room")


func test_the_places_the_rules_name_exist() -> void:
	var vfs: Vfs = DungeonLoader.load_file()["vfs"]
	for path: String in [Game.CELLAR, Game.CRYPT, Game.STACKS]:
		assert_true(vfs.lookup(path) != null and vfs.lookup(path).is_dir, path)
	assert_false(vfs.lookup(Game.ROSTER).is_dir)
	assert_eq(vfs.lookup(Game.CRYPT).mode, 0, "the crypt starts sealed")
	assert_eq(vfs.lookup(Game.STACKS).mode, 0, "so do the stacks")


func test_every_program_is_one_the_game_runs() -> void:
	var vfs: Vfs = DungeonLoader.load_file()["vfs"]
	var programs := {}
	for path in vfs.walk("/"):
		var node := vfs.lookup(path)
		if node.meta.has("program"):
			programs[node.meta["program"]] = path
	var names := programs.keys()
	names.sort()
	assert_eq(names, ["coins", "crown", "lectern", "potion"])
	assert_false(vfs.lookup(programs["potion"]).is_executable(), "the potion needs chmod first")
	assert_eq(vfs.lookup(programs["potion"]).owner, "hero", "and only its owner can chmod it")
	assert_true(vfs.lookup(programs["coins"]).is_hidden() == false)
	assert_true(
		Vfs.dirname(programs["coins"]).ends_with("/.alcove"), "the chest is in a hidden room"
	)


func test_the_monsters_are_where_the_quests_say() -> void:
	var procs: ProcTable = DungeonLoader.load_file()["procs"]
	var rat := procs.find(1207)
	var lich := procs.find(666)
	assert_eq(rat["cwd"], Game.CELLAR)
	assert_eq(rat["owner"], "hero", "the hero may kill it without sudo")
	assert_eq(lich["cwd"], Game.CRYPT)
	assert_eq(lich["owner"], "root")
	assert_true(lich["stubborn"])
	for proc in procs.living():
		assert_true(Monster.KINDS.has(proc["meta"].get("kind", "")), proc["name"])


func test_the_word_is_written_once_in_the_tome_and_nowhere_else() -> void:
	var dungeon := DungeonLoader.load_file()
	var vfs: Vfs = dungeon["vfs"]
	var word: String = dungeon["meta"]["sudo"]
	assert_false(word.is_empty())
	var holders := PackedStringArray()
	for path in vfs.walk("/"):
		var node := vfs.lookup(path)
		if not node.is_dir and node.content.contains(word):
			holders.append(path)
	assert_eq(Array(holders), ["/keep/library/tome"])
	var mentions := 0
	for line in vfs.lookup("/keep/library/tome").lines():
		mentions += 1 if line.contains(word) else 0
	assert_eq(mentions, 1)


func test_the_sigil_is_hidden_from_walkers_but_can_be_carried() -> void:
	var vfs: Vfs = DungeonLoader.load_file()["vfs"]
	var path := vfs.find_path(func(node: VfsNode) -> bool: return node.kind() == "sigil")
	assert_true(path.begins_with(Game.STACKS + "/"))
	assert_true(path.contains("/."), "it sits in a hidden room, so only find or ls -a turns it up")
	assert_true(vfs.lookup(Vfs.dirname(path)).allows("hero", VfsNode.WRITE), "so mv can lift it")
	assert_true(vfs.lookup(path).meta.has("vital"))


func test_every_quest_has_text_and_a_unique_id() -> void:
	var seen := {}
	for quest in QuestLog.QUESTS:
		assert_false(seen.has(quest["id"]), String(quest["id"]))
		seen[quest["id"]] = true
		for key: String in ["title", "goal", "hint"]:
			assert_false(String(quest[key]).is_empty(), "%s %s" % [quest["id"], key])


func test_quest_log_tracks_what_is_done() -> void:
	var log := QuestLog.new()
	assert_eq(log.current()["id"], &"whereami")
	assert_true(log.complete(&"look"))
	assert_false(log.complete(&"look"), "only once")
	assert_false(log.complete(&"no-such-quest"))
	assert_eq(log.done_count(), 1)
	assert_eq(log.current()["id"], &"read", "the first open quest after the one just done")
	assert_eq(log.open_ids().size(), log.size() - 1)
	assert_eq(log.open_ids()[0], &"whereami", "open_ids keeps the keep's own order")
	log.complete(&"crown")
	assert_eq(log.current()["id"], &"whereami", "after the last quest it wraps to what was skipped")
	for id in log.open_ids():
		log.complete(id)
	assert_true(log.current().is_empty())
