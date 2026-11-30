class_name Vfs
extends RefCounted
## The keep's filesystem: a tree of [VfsNode] addressed by absolute paths.
##
## This class knows nothing about users or permissions beyond storing them; the
## [Shell] decides what the hero may do. Everything here is plain data, so the
## whole dungeon can be built, walked and asserted on without a scene.

var root := VfsNode.dir("")
## Bumped by every change to the tree, so a view can tell when to redraw.
var revision := 0


## Resolves [param path] against [param cwd] into an absolute path with no
## [code].[/code], [code]..[/code] or doubled slashes. Purely textual: the
## result need not exist.
static func normalize(path: String, cwd := "/") -> String:
	var joined := path if path.begins_with("/") else cwd + "/" + path
	var parts: PackedStringArray = []
	for part in joined.split("/", false):
		if part == "..":
			if not parts.is_empty():
				parts.remove_at(parts.size() - 1)
		elif part != ".":
			parts.append(part)
	return "/" + "/".join(parts)


## The directory part of an absolute path: [code]/keep/cellar[/code] gives [code]/keep[/code].
static func dirname(path: String) -> String:
	var cut := path.rfind("/")
	return "/" if cut <= 0 else path.substr(0, cut)


## The last component of a path: [code]/keep/cellar[/code] gives [code]cellar[/code].
static func basename(path: String) -> String:
	return path.substr(path.rfind("/") + 1)


## Joins a directory path and an entry name.
static func join(dir_path: String, entry: String) -> String:
	return dir_path + entry if dir_path.ends_with("/") else dir_path + "/" + entry


## True when [param path] is [param ancestor] or lies beneath it.
static func is_within(path: String, ancestor: String) -> bool:
	return path == ancestor or ancestor == "/" or path.begins_with(ancestor + "/")


## The node at absolute [param path], or null.
func lookup(path: String) -> VfsNode:
	var node := root
	for part in path.split("/", false):
		if node == null or not node.is_dir:
			return null
		node = node.child(part)
	return node


func exists(path: String) -> bool:
	return lookup(path) != null


## The directory at [param path], creating it and any missing parents the way
## [code]mkdir -p[/code] does. Returns null when a file is in the way.
func make_dir(path: String, owner := "root", mode := VfsNode.MODE_DIR) -> VfsNode:
	var node := root
	for part in path.split("/", false):
		var next := node.child(part)
		if next == null:
			next = VfsNode.dir(part, owner, mode)
			node.children[part] = next
			revision += 1
		elif not next.is_dir:
			return null
		node = next
	return node


## Creates the file at [param path], or replaces the text of the one already
## there. Missing parent directories are created. Returns null when the path
## names a directory or runs through a file.
func write(path: String, text: String, owner := "root", mode := VfsNode.MODE_FILE) -> VfsNode:
	var parent := make_dir(dirname(path), owner)
	if parent == null:
		return null
	var node := parent.child(basename(path))
	if node == null:
		node = VfsNode.file(basename(path), text, owner, mode)
		parent.children[node.name] = node
	elif node.is_dir:
		return null
	else:
		node.content = text
	revision += 1
	return node


## Detaches and returns the node at [param path]; null when there is none. The
## root cannot be detached.
func detach(path: String) -> VfsNode:
	var parent := lookup(dirname(path))
	var entry := basename(path)
	if path == "/" or parent == null or not parent.children.has(entry):
		return null
	var node := parent.child(entry)
	parent.children.erase(entry)
	revision += 1
	return node


## Places [param node] in the directory at [param dir_path] under its own name,
## replacing any entry already called that. False when the directory is missing.
func attach(dir_path: String, node: VfsNode) -> bool:
	var parent := lookup(dir_path)
	if parent == null or not parent.is_dir:
		return false
	parent.children[node.name] = node
	revision += 1
	return true


## Records a change made directly to a node (text, mode, flags).
func touch() -> void:
	revision += 1


## Every path at or below [param path], parents before children and siblings in
## byte order: the order [code]find[/code] prints.
func walk(path: String) -> PackedStringArray:
	var found := PackedStringArray()
	var node := lookup(path)
	if node != null:
		_walk_into(path, node, found)
	return found


## The absolute path of the first node for which [param matcher] returns true,
## searched in [method walk] order, or an empty string.
func find_path(matcher: Callable) -> String:
	for path in walk("/"):
		if matcher.call(lookup(path)):
			return path
	return ""


func _walk_into(path: String, node: VfsNode, found: PackedStringArray) -> void:
	found.append(path)
	if not node.is_dir:
		return
	for child_name in node.child_names():
		_walk_into(join(path, child_name), node.child(child_name), found)
