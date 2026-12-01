extends GodotGoTest
## The filesystem model: path arithmetic, the tree, and permission bits.


func test_normalize_resolves_dots_against_the_working_directory() -> void:
	assert_eq(Vfs.normalize("cellar", "/keep"), "/keep/cellar")
	assert_eq(Vfs.normalize("..", "/keep/cellar"), "/keep")
	assert_eq(Vfs.normalize("../armoury/./potion", "/keep/cellar"), "/keep/armoury/potion")
	assert_eq(Vfs.normalize("/keep//cellar/", "/elsewhere"), "/keep/cellar")
	assert_eq(Vfs.normalize("../../../..", "/keep"), "/", "the root is its own parent")
	assert_eq(Vfs.normalize(".", "/"), "/")


func test_dirname_basename_and_within() -> void:
	assert_eq(Vfs.dirname("/keep/cellar"), "/keep")
	assert_eq(Vfs.dirname("/keep"), "/")
	assert_eq(Vfs.basename("/keep/cellar"), "cellar")
	assert_eq(Vfs.join("/", "keep"), "/keep")
	assert_true(Vfs.is_within("/keep/cellar", "/keep"))
	assert_true(Vfs.is_within("/keep", "/keep"))
	assert_true(Vfs.is_within("/keep", "/"))
	assert_false(Vfs.is_within("/keeper", "/keep"), "a name prefix is not an ancestor")


func test_write_creates_parents_and_lookup_finds_them() -> void:
	var vfs := Vfs.new()
	var node := vfs.write("/keep/cellar/scroll", "hello")
	assert_not_null(node)
	assert_true(vfs.lookup("/keep/cellar").is_dir)
	assert_eq(vfs.lookup("/keep/cellar/scroll").content, "hello")
	assert_null(vfs.lookup("/keep/nowhere"))
	assert_null(vfs.lookup("/keep/cellar/scroll/deeper"), "a file has no children")


func test_write_replaces_text_but_keeps_the_owner_and_mode() -> void:
	var vfs := Vfs.new()
	vfs.write("/note", "one", "hero", 448)
	vfs.write("/note", "two", "root")
	var node := vfs.lookup("/note")
	assert_eq(node.content, "two")
	assert_eq(node.owner, "hero")
	assert_eq(node.mode, 448)


func test_a_file_in_the_way_stops_a_directory_being_made() -> void:
	var vfs := Vfs.new()
	vfs.write("/keep/scroll", "text")
	assert_null(vfs.make_dir("/keep/scroll/inner"))
	assert_null(vfs.write("/keep", "not a file"))


func test_detach_and_attach_move_a_whole_subtree() -> void:
	var vfs := Vfs.new()
	vfs.write("/a/b/c", "deep")
	vfs.make_dir("/z")
	var moved := vfs.detach("/a/b")
	assert_null(vfs.lookup("/a/b"))
	assert_true(vfs.attach("/z", moved))
	assert_eq(vfs.lookup("/z/b/c").content, "deep")
	assert_null(vfs.detach("/"), "the root stays put")
	assert_null(vfs.detach("/nowhere"))


func test_every_change_bumps_the_revision() -> void:
	var vfs := Vfs.new()
	var before := vfs.revision
	vfs.write("/note", "x")
	assert_true(vfs.revision > before)
	before = vfs.revision
	vfs.detach("/note")
	assert_true(vfs.revision > before)


func test_walk_lists_parents_before_children_in_byte_order() -> void:
	var vfs := Vfs.new()
	vfs.write("/keep/scroll", "")
	vfs.write("/keep/cellar/barrel", "")
	vfs.write("/keep/.hidden", "")
	assert_eq(
		Array(vfs.walk("/keep")),
		["/keep", "/keep/.hidden", "/keep/cellar", "/keep/cellar/barrel", "/keep/scroll"]
	)
	assert_eq(vfs.walk("/nowhere").size(), 0)


func test_find_path_returns_the_first_match() -> void:
	var vfs := Vfs.new()
	vfs.write("/keep/a/sigil", "").meta["kind"] = "sigil"
	var path := vfs.find_path(func(node: VfsNode) -> bool: return node.kind() == "sigil")
	assert_eq(path, "/keep/a/sigil")
	assert_eq(vfs.find_path(func(_node: VfsNode) -> bool: return false), "")


func test_mode_string_reads_like_ls() -> void:
	assert_eq(VfsNode.dir("d").mode_string(), "drwxr-xr-x")
	assert_eq(VfsNode.file("f").mode_string(), "-rw-r--r--")
	assert_eq(VfsNode.file("f", "", "root", 0).mode_string(), "----------")
	assert_eq(VfsNode.file("f", "", "root", 511).mode_string(), "-rwxrwxrwx")


func test_owner_bits_apply_to_the_owner_and_other_bits_to_everyone_else() -> void:
	var node := VfsNode.file("f", "", "hero", 448)
	assert_true(node.allows("hero", VfsNode.READ))
	assert_true(node.allows("hero", VfsNode.EXECUTE))
	assert_false(node.allows("stranger", VfsNode.READ))


func test_root_reads_and_writes_anything_but_runs_only_what_someone_can() -> void:
	var locked := VfsNode.file("f", "", "hero", 0)
	assert_true(locked.allows("root", VfsNode.READ))
	assert_true(locked.allows("root", VfsNode.WRITE))
	assert_false(locked.allows("root", VfsNode.EXECUTE))
	locked.mode = 64
	assert_true(locked.allows("root", VfsNode.EXECUTE))
	assert_true(VfsNode.dir("d", "hero", 0).allows("root", VfsNode.EXECUTE))


func test_hidden_names_and_child_order() -> void:
	var vfs := Vfs.new()
	vfs.write("/room/zeta", "")
	vfs.write("/room/.alcove", "")
	vfs.write("/room/alpha", "")
	var room := vfs.lookup("/room")
	assert_eq(Array(room.child_names(false)), ["alpha", "zeta"])
	assert_eq(Array(room.child_names()), [".alcove", "alpha", "zeta"])
	assert_true(room.child(".alcove").is_hidden())


func test_lines_and_size() -> void:
	assert_eq(VfsNode.file("f", "").lines().size(), 0, "an empty file has no lines")
	assert_eq(VfsNode.file("f", "a\nb").lines().size(), 2)
	assert_eq(VfsNode.file("f", "abc").size(), 4, "three letters and the closing newline")
	assert_eq(VfsNode.file("f", "").size(), 0)
	assert_eq(VfsNode.dir("d").size(), VfsNode.DIR_SIZE)


func test_a_copy_carries_game_attributes_but_not_exploration() -> void:
	var vfs := Vfs.new()
	vfs.write("/box/gem", "shiny").meta["kind"] = "sigil"
	var box := vfs.lookup("/box")
	box.listed = true
	var copy := box.duplicate_tree("hero")
	assert_eq(copy.owner, "hero")
	assert_eq(copy.child("gem").owner, "hero")
	assert_eq(copy.child("gem").kind(), "sigil")
	assert_false(copy.listed)
	copy.child("gem").content = "changed"
	assert_eq(vfs.lookup("/box/gem").content, "shiny", "the copy is independent")
