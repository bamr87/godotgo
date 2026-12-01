class_name VfsNode
extends RefCounted
## One entry in the keep's filesystem: a directory (a room) or a file (a thing
## standing in it).
##
## Nodes hold no parent pointer. [Vfs] finds a node by walking down from the
## root, which keeps the tree free of reference cycles and lets a whole subtree
## be moved or copied by handing one node around.

## Permission bit: the entry may be read (a file's text, a directory's listing).
const READ := 4
## Permission bit: the entry may be changed (a file's text, a directory's entries).
const WRITE := 2
## Permission bit: a file may be run, a directory may be entered.
const EXECUTE := 1

## rwxr-xr-x, the usual mode of a directory.
const MODE_DIR := 493
## rw-r--r--, the usual mode of a file.
const MODE_FILE := 420
## Bytes [code]ls -l[/code] reports for a directory, as a real filesystem does.
const DIR_SIZE := 4096

var name := ""
var is_dir := false
## A file's text: lines joined by newlines, with no trailing newline.
var content := ""
## Child entries by name, in creation order. Directories only.
var children: Dictionary = {}
## Nine permission bits, owner then group then other, as [code]chmod[/code] sets them.
var mode := MODE_FILE
var owner := "root"
## Game attributes from the dungeon manifest: kind, program, theme, title, vital.
var meta: Dictionary = {}
## The hero has stood in this directory.
var visited := false
## The hero has run [code]ls[/code] on this directory, so its contents are lit.
var listed := false
## The hero has run [code]ls -a[/code] on this directory, so dotfiles show too.
var listed_hidden := false


## A new directory node.
static func dir(dir_name: String, dir_owner := "root", dir_mode := MODE_DIR) -> VfsNode:
	var node := VfsNode.new()
	node.name = dir_name
	node.is_dir = true
	node.owner = dir_owner
	node.mode = dir_mode
	return node


## A new file node.
static func file(
	file_name: String, text := "", file_owner := "root", file_mode := MODE_FILE
) -> VfsNode:
	var node := VfsNode.new()
	node.name = file_name
	node.content = text
	node.owner = file_owner
	node.mode = file_mode
	return node


## Dotfiles are hidden: [code]ls[/code] skips them unless given [code]-a[/code].
func is_hidden() -> bool:
	return name.begins_with(".")


## The manifest's [code]kind[/code] for this entry, or a sensible default.
func kind() -> String:
	var fallback := "room" if is_dir else "file"
	return String(meta.get("kind", fallback))


## True when [param user] holds permission [param bit] on this entry. Root may
## read and write anything, and may run a file as long as somebody can.
func allows(user: String, bit: int) -> bool:
	if user == "root":
		return bit != EXECUTE or is_dir or (mode & 73) != 0
	var shift := 6 if user == owner else 0
	return ((mode >> shift) & bit) != 0


## True when anyone at all may run this file.
func is_executable() -> bool:
	return not is_dir and (mode & 73) != 0


## Size in bytes as [code]ls -l[/code] shows it. A file with any text ends in
## a newline, as files on disk do, so this agrees with [code]wc -c[/code].
func size() -> int:
	if is_dir:
		return DIR_SIZE
	return 0 if content.is_empty() else content.to_utf8_buffer().size() + 1


## The ten-character mode column of [code]ls -l[/code], e.g. [code]drwxr-xr-x[/code].
func mode_string() -> String:
	var text := "d" if is_dir else "-"
	for shift: int in [6, 3, 0]:
		var bits := (mode >> shift) & 7
		text += "r" if bits & READ else "-"
		text += "w" if bits & WRITE else "-"
		text += "x" if bits & EXECUTE else "-"
	return text


## The lines of a file's text. An empty file has no lines.
func lines() -> PackedStringArray:
	return PackedStringArray() if content.is_empty() else content.split("\n")


## Child names in byte order, the order [code]ls[/code] prints them in.
func child_names(include_hidden := true) -> PackedStringArray:
	var names := PackedStringArray()
	for child_name: String in children:
		if include_hidden or not child_name.begins_with("."):
			names.append(child_name)
	names.sort()
	return names


## The child called [param child_name], or null.
func child(child_name: String) -> VfsNode:
	return children.get(child_name) as VfsNode


## A deep copy owned by [param new_owner], as [code]cp -r[/code] makes. Game
## attributes travel with the copy; the exploration flags do not.
func duplicate_tree(new_owner: String) -> VfsNode:
	var copy := VfsNode.new()
	copy.name = name
	copy.is_dir = is_dir
	copy.content = content
	copy.mode = mode
	copy.owner = new_owner
	copy.meta = meta.duplicate(true)
	for child_name: String in children:
		copy.children[child_name] = child(child_name).duplicate_tree(new_owner)
	return copy
