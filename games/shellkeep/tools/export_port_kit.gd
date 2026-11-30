extends SceneTree
## Writes the port kit: port/keep.json and port/transcript.json. Run it after
## changing the dungeon, the shell or the rules, and commit the result:
##
##   tools/godot.sh --headless --path games/shellkeep --script res://tools/export_port_kit.gd
##
## tests/unit/test_port_kit.gd fails while the committed files are stale.

const KIT := "res://scripts/port_kit.gd"


func _initialize() -> void:
	# A script given to --script is compiled before the project's autoloads
	# exist, and the kit plays the game through the Game autoload. So wait for
	# the first frame and load the kit then, by path rather than by name.
	await process_frame
	var kit: GDScript = load(KIT)
	if kit == null or not kit.can_instantiate():
		push_error("export_port_kit: cannot load %s" % KIT)
		quit(1)
		return
	var written: PackedStringArray = kit.call(&"write_all")
	for path in written:
		print("wrote %s" % path)
	quit(0 if written.size() == 2 else 1)
