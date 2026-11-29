class_name RoomScene
extends RefCounted
## What one room shows, worked out from the filesystem and the process table
## as plain data: which doors stand and in what state, which files are on
## pedestals, which monsters stalk it, and what to say about each.
##
## This is where the keep's visibility rules live, in one place and with no
## engine in sight:
## [br]- nothing stands on the floor until the directory has been listed;
## [br]- a dotfile or hidden door waits for [code]ls -a[/code];
## [br]- a door is sealed until the hero has been through it, and barred while
## they lack permission to enter;
## [br]- a monster's PID is shown only once [code]ps[/code] has listed it.
##
## [RoomView] draws a snapshot with Godot nodes. A port to another engine draws
## the same snapshot its own way and gets the same game: see PORTING.md.

## The hero has been through: walk in.
const DOOR_OPEN := &"open"
## Not yet entered: [code]cd[/code] opens it.
const DOOR_SEALED := &"sealed"
## The hero lacks permission to enter.
const DOOR_LOCKED := &"locked"
## The name of the door back to the parent directory.
const PARENT := ".."


## The room for the directory at [param path], as [param user] sees it. Returns
## [code]{"path", "title", "theme", "lit", "doors", "items", "monsters"}[/code].
## [br]A door is [code]{"name", "state", "hidden", "named", "index", "count",
## "mode", "text"}[/code]: [code]index[/code] of [code]count[/code] is its
## [method RoomLayout.door_slot] (the parent door has index -1 and stands in
## [method RoomLayout.exit_slot]), [code]named[/code] says whether its name may
## be shown, and [code]mode[/code] is what [code]ls -l[/code] would print.
## [br]An item is [code]{"name", "kind", "runnable", "hidden", "slot", "label",
## "text"}[/code], with [code]slot[/code] its [method RoomLayout.item_slot].
## [br]A monster is [code]{"pid", "name", "kind", "spotted", "label", "text"}[/code].
## [br][code]text[/code] is the line shown when the hero looks at the thing.
static func snapshot(vfs: Vfs, procs: ProcTable, path: String, user: String) -> Dictionary:
	var doors: Array[Dictionary] = []
	var items: Array[Dictionary] = []
	var monsters: Array[Dictionary] = []
	var scene := {
		"path": path,
		"title": "",
		"theme": "",
		"lit": false,
		"doors": doors,
		"items": items,
		"monsters": monsters,
	}
	var node := vfs.lookup(path)
	if node == null or not node.is_dir:
		return scene
	scene["title"] = String(node.meta.get("title", node.name))
	scene["theme"] = String(node.meta.get("theme", ""))
	scene["lit"] = node.listed
	_add_doors(doors, node, path, user)
	_add_items(items, node)
	for proc in procs.living(path):
		var spotted: bool = proc["spotted"]
		var meta: Dictionary = proc["meta"]
		(
			monsters
			. append(
				{
					"pid": proc["pid"],
					"name": proc["name"],
					"kind": String(meta.get("kind", "")),
					"spotted": spotted,
					"label": "%s [%d]" % [proc["name"], proc["pid"]] if spotted else "",
					"text": monster_text(proc["name"], proc["pid"], spotted),
				}
			)
		)
	return scene


## The names of [param node]'s subdirectories in byte order: the order doors
## are dealt round the walls. Hidden ones are included, so a door keeps its
## place whether or not it can be seen yet.
static func dir_names(node: VfsNode) -> PackedStringArray:
	var names := PackedStringArray()
	for child_name in node.child_names():
		if node.child(child_name).is_dir:
			names.append(child_name)
	return names


## What to say about a door, given its snapshot entry.
static func door_text(door: Dictionary) -> String:
	var door_name: String = door["name"]
	var text := "%s/: a directory you have entered. Walk through, or cd %s" % [door_name, door_name]
	if door_name == PARENT:
		text = "..: the directory that holds this one. Walk through, or cd .."
	elif not door["named"]:
		text = "A door. Its name is lost in the dark: ls lists a directory."
	elif door["state"] == DOOR_SEALED:
		text = "%s/: a directory, still sealed. cd opens a door the first time." % door_name
	elif door["state"] == DOOR_LOCKED:
		text = "%s/: barred. You lack permission to enter; ls -l shows its mode." % door_name
	return text


## What to say about a file on a pedestal.
static func item_text(node: VfsNode) -> String:
	var text := "%s: a text file. cat reads a file." % node.name
	if node.meta.has("program") and node.is_executable():
		text = "%s*: a program. Run what is in this room as ./%s" % [node.name, node.name]
	elif node.meta.has("program"):
		text = (
			"%s: a program with no x permission. ls -l shows modes; chmod changes them." % node.name
		)
	elif node.is_executable():
		text = "%s*: a script. Run it as ./%s" % [node.name, node.name]
	elif node.content.is_empty():
		text = "%s: an empty file." % node.name
	return text


## What to say about a monster.
static func monster_text(proc_name: String, pid: int, spotted: bool) -> String:
	if spotted:
		return "%s [%d]: a process. kill ends a process by its PID." % [proc_name, pid]
	return "%s: a process. ps shows the PID of what stalks this room." % proc_name


static func _add_doors(doors: Array[Dictionary], node: VfsNode, path: String, user: String) -> void:
	if path != "/":
		var back := {
			"name": PARENT,
			"state": DOOR_OPEN,
			"hidden": false,
			"named": true,
			"index": -1,
			"count": 0,
			"mode": "",
		}
		back["text"] = door_text(back)
		doors.append(back)
	var dirs := dir_names(node)
	for index in mini(dirs.size(), RoomLayout.MAX_DOORS):
		var child := node.child(dirs[index])
		if child.is_hidden() and not (node.listed_hidden or child.visited):
			continue
		var state := DOOR_SEALED
		if child.visited:
			state = DOOR_OPEN
		elif not child.allows(user, VfsNode.EXECUTE):
			state = DOOR_LOCKED
		var door := {
			"name": dirs[index],
			"state": state,
			"hidden": child.is_hidden(),
			"named": node.listed,
			"index": index,
			"count": dirs.size(),
			"mode": child.mode_string(),
		}
		door["text"] = door_text(door)
		doors.append(door)


static func _add_items(items: Array[Dictionary], node: VfsNode) -> void:
	if not node.listed:
		return
	var slot := 0
	for child_name: String in node.children:
		var child := node.child(child_name)
		if child.is_dir:
			continue
		if not child.is_hidden() or node.listed_hidden:
			var runnable := child.is_executable()
			(
				items
				. append(
					{
						"name": child_name,
						"kind": child.kind(),
						"runnable": runnable,
						"hidden": child.is_hidden(),
						"slot": slot,
						"label": child_name + ("*" if runnable else ""),
						"text": item_text(child),
					}
				)
			)
		slot += 1
