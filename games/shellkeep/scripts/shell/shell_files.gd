class_name ShellFiles
extends RefCounted
## The commands that look at and rearrange the filesystem: ls, tree, find,
## file, mkdir, touch, rm, rmdir, mv, cp and chmod.
##
## Each is a static function taking the [Shell] it runs in, its arguments and a
## [ShellIo] to write to. Error messages are the ones the real tools print.

## The permission bits a bare [code]chmod +...[/code] does not grant: write for
## group and other, as the usual umask of 022 has it.
const UMASK := 18


## ls: lists directories. Listing a room is also what lights it: the node's
## [member VfsNode.listed] flag is set, and [code]-a[/code] sets
## [member VfsNode.listed_hidden] too.
static func ls(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "alAF1h")
	var flags: String = parsed["flags"]
	var targets: PackedStringArray = parsed["rest"]
	var all := flags.contains("a") or flags.contains("A")
	var listed: Array[String] = []
	if not String(parsed["bad"]).is_empty():
		io.fail("ls: invalid option -- '%s'" % parsed["bad"], 2)
		targets = PackedStringArray()
	elif targets.is_empty():
		targets.append(".")
	for target in targets:
		var found := sh.locate(target)
		var node: VfsNode = found["node"]
		if node == null:
			io.fail("ls: cannot access '%s': %s" % [target, found["error"]], 2)
		elif not node.is_dir:
			io.say(_long_line(node, target) if flags.contains("l") else target)
		elif not node.allows(sh.acting_user(), VfsNode.READ):
			io.fail("ls: cannot open directory '%s': %s" % [target, Shell.EACCES], 2)
		else:
			if targets.size() > 1:
				io.say("%s:" % target)
			_list_dir(node, flags, io)
			node.listed = true
			node.listed_hidden = node.listed_hidden or all
			listed.append(found["path"])
	if not listed.is_empty():
		sh.vfs.touch()
	io.event["all"] = all
	io.event["dirs"] = listed


## tree: draws a directory and everything beneath it.
static func tree(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "a")
	var rest: PackedStringArray = parsed["rest"]
	var target := "." if rest.is_empty() else rest[0]
	var found := sh.locate(target)
	var node: VfsNode = found["node"]
	if Shell.reject_flags(parsed, "tree", io):
		pass
	elif node == null:
		io.fail("tree: %s: %s" % [target, found["error"]], 2)
	elif not node.is_dir:
		io.say(target)
	else:
		var counts := [0, 0]
		io.say(target)
		_tree_into(sh, node, "", String(parsed["flags"]).contains("a"), counts, io)
		io.say("")
		io.say("%d directories, %d files" % counts)


## find: walks a directory tree printing the names that match.
static func find(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var starts := PackedStringArray()
	var index := 0
	while index < args.size() and not args[index].begins_with("-"):
		starts.append(args[index])
		index += 1
	var filters := {"name": "", "iname": "", "type": ""}
	var bad := ""
	while index < args.size() and bad.is_empty():
		var key := args[index].trim_prefix("-")
		if not filters.has(key):
			bad = "find: unknown predicate `%s'" % args[index]
		elif index + 1 >= args.size():
			bad = "find: missing argument to `%s'" % args[index]
		else:
			filters[key] = args[index + 1]
		index += 2
	if starts.is_empty():
		starts.append(".")
	if not bad.is_empty():
		io.fail(bad)
		starts = PackedStringArray()
	for start in starts:
		var found := sh.locate(start)
		if found["node"] == null:
			io.fail("find: '%s': %s" % [start, found["error"]])
		else:
			_find_into(sh, found["node"], start, filters, io)


## file: says what kind of thing each name is.
static func file_type(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	if args.is_empty():
		io.fail("Usage: file NAME...")
	for target in args:
		var found := sh.locate(target)
		var node: VfsNode = found["node"]
		if node == null:
			io.say("%s: cannot open `%s' (%s)" % [target, target, found["error"]])
		else:
			io.say("%s: %s" % [target, describe(node)])


## What [code]file[/code] reports for [param node].
static func describe(node: VfsNode) -> String:
	var text := "ASCII text"
	if node.is_dir:
		text = "directory"
	elif node.meta.has("program"):
		text = "executable program" if node.is_executable() else "program, not executable"
	elif node.content.is_empty():
		text = "empty"
	elif node.is_executable():
		text = "ASCII text executable"
	return text


## mkdir: makes directories, and with [code]-p[/code] their parents too.
static func mkdir(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "p")
	var parents := String(parsed["flags"]).contains("p")
	var targets: PackedStringArray = parsed["rest"]
	if Shell.reject_flags(parsed, "mkdir", io):
		targets = PackedStringArray()
	elif targets.is_empty():
		io.fail("mkdir: missing operand")
	for target in targets:
		var path := sh.absolute(target)
		# Looked up the way the kernel would, so a room the hero may not enter
		# does not give away what is inside it.
		var probe := sh.locate(target)
		var existing: VfsNode = probe["node"]
		var anchor := Vfs.dirname(path)
		while parents and not sh.vfs.exists(anchor):
			anchor = Vfs.dirname(anchor)
		var found := sh.locate(anchor)
		var anchor_node: VfsNode = found["node"]
		var complaint := "mkdir: cannot create directory '%s': " % target
		if probe["error"] == Shell.EACCES:
			io.fail(complaint + Shell.EACCES)
		elif existing != null and not (parents and existing.is_dir):
			io.fail(complaint + "File exists")
		elif existing != null:
			pass
		elif anchor_node == null:
			io.fail(complaint + String(found["error"]))
		elif not anchor_node.is_dir:
			io.fail(complaint + Shell.ENOTDIR)
		elif not sh.can_write_dir(anchor_node):
			io.fail(complaint + Shell.EACCES)
		else:
			sh.vfs.make_dir(path, sh.acting_user())


## touch: creates empty files.
static func touch(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	if args.is_empty():
		io.fail("touch: missing file operand")
	for target in args:
		var path := sh.absolute(target)
		var node: VfsNode = sh.locate(target)["node"]
		var parent := sh.locate(Vfs.dirname(path))
		var complaint := "touch: cannot touch '%s': " % target
		if node != null and not node.allows(sh.acting_user(), VfsNode.WRITE):
			io.fail(complaint + Shell.EACCES)
		elif node != null:
			pass
		elif parent["node"] == null:
			io.fail(complaint + String(parent["error"]))
		elif not sh.can_write_dir(parent["node"]):
			io.fail(complaint + Shell.EACCES)
		else:
			sh.vfs.write(path, "", sh.acting_user())


## rm: removes files, and with [code]-r[/code] directories. The paths it
## removed are recorded in the event as [code]removed[/code].
static func rm(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "rRf")
	var flags: String = parsed["flags"]
	var targets: PackedStringArray = parsed["rest"]
	var recursive := flags.contains("r") or flags.contains("R")
	var force := flags.contains("f")
	var removed: Array[String] = []
	if Shell.reject_flags(parsed, "rm", io):
		targets = PackedStringArray()
	elif targets.has("--no-preserve-root"):
		io.fail("rm: the keep's wards hold. Even the Warden never dared.")
		targets = PackedStringArray()
	elif targets.is_empty() and not force:
		io.fail("rm: missing operand")
	for target in targets:
		var problem := _rm_problem(sh, target, recursive, force)
		if problem.is_empty():
			var path := sh.absolute(target)
			sh.vfs.detach(path)
			removed.append(path)
		elif problem != "-":
			io.fail(problem)
	io.event["removed"] = removed


## rmdir: removes directories that are already empty.
static func rmdir(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	if args.is_empty():
		io.fail("rmdir: missing operand")
	for target in args:
		var found := sh.locate(target)
		var node: VfsNode = found["node"]
		var path: String = found["path"]
		var complaint := "rmdir: failed to remove '%s': " % target
		if node == null:
			io.fail(complaint + String(found["error"]))
		elif not node.is_dir:
			io.fail(complaint + Shell.ENOTDIR)
		elif not node.children.is_empty():
			io.fail(complaint + "Directory not empty")
		elif sh.is_busy(path):
			io.fail(complaint + "Device or resource busy")
		elif not sh.can_write_dir(sh.vfs.lookup(Vfs.dirname(path))):
			io.fail(complaint + Shell.EACCES)
		else:
			sh.vfs.detach(path)


## mv ([param moving] true) and cp (false). The paths that now exist are
## recorded in the event as [code]placed[/code].
static func transfer(sh: Shell, args: PackedStringArray, io: ShellIo, moving: bool) -> void:
	var verb := "mv" if moving else "cp"
	var parsed := Shell.split_flags(args, "rRf")
	var flags: String = parsed["flags"]
	var rest: PackedStringArray = parsed["rest"]
	var recursive := moving or flags.contains("r") or flags.contains("R")
	var placed: Array[String] = []
	var dest := "" if rest.is_empty() else rest[rest.size() - 1]
	var dest_node: VfsNode = sh.locate(dest)["node"]
	var into_dir := dest_node != null and dest_node.is_dir
	if Shell.reject_flags(parsed, verb, io):
		pass
	elif rest.is_empty():
		io.fail("%s: missing file operand" % verb)
	elif rest.size() == 1:
		io.fail("%s: missing destination file operand after '%s'" % [verb, rest[0]])
	elif rest.size() > 2 and not into_dir:
		io.fail("%s: target '%s' is not a directory" % [verb, dest])
	else:
		for index in rest.size() - 1:
			var source := rest[index]
			var target_path := sh.absolute(dest)
			if into_dir:
				target_path = Vfs.join(target_path, Vfs.basename(sh.absolute(source)))
			var problem := _transfer_problem(sh, verb, source, target_path, recursive)
			if not problem.is_empty():
				io.fail(problem)
			elif _do_transfer(sh, source, target_path, moving, io):
				placed.append(target_path)
	io.event["placed"] = placed


## chmod: changes permission bits. The paths it changed are recorded in the
## event as [code]changed[/code].
static func chmod(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var changed: Array[String] = []
	if args.is_empty():
		io.fail("chmod: missing operand")
	elif args.size() == 1:
		io.fail("chmod: missing operand after '%s'" % args[0])
	for index in range(1, args.size()):
		var target := args[index]
		var found := sh.locate(target)
		var node: VfsNode = found["node"]
		var mode := -1 if node == null else parse_mode(args[0], node.mode)
		if node == null:
			io.fail("chmod: cannot access '%s': %s" % [target, found["error"]])
		elif mode < 0:
			io.fail("chmod: invalid mode: '%s'" % args[0])
		elif sh.acting_user() != "root" and node.owner != sh.acting_user():
			io.fail("chmod: changing permissions of '%s': Operation not permitted" % target)
		else:
			node.mode = mode
			changed.append(found["path"])
	if not changed.is_empty():
		sh.vfs.touch()
	io.event["changed"] = changed


## Applies a chmod mode, symbolic ([code]u+x,o-r[/code]) or octal
## ([code]755[/code]), to [param current]. Returns -1 when [param spec] is invalid.
static func parse_mode(spec: String, current: int) -> int:
	var mode := current
	if spec.is_valid_int() and not spec.begins_with("-") and not spec.begins_with("+"):
		mode = _parse_octal(spec)
	else:
		for clause in spec.split(","):
			if mode >= 0:
				mode = _apply_clause(clause, mode)
	return mode


static func _parse_octal(spec: String) -> int:
	var mode := 0
	var valid := spec.length() >= 1 and spec.length() <= 4
	for ch in spec:
		valid = valid and ch in "01234567"
		mode = mode * 8 + int(ch)
	return (mode & 511) if valid else -1


static func _apply_clause(clause: String, current: int) -> int:
	var at := -1
	for index in clause.length():
		if at < 0 and clause[index] in "+-=":
			at = index
	var valid := at >= 0
	var who := "a" if at <= 0 else clause.substr(0, at)
	var bits := 0
	for ch in clause.substr(at + 1) if valid else "":
		valid = valid and ch in "rwx"
		bits |= {"r": VfsNode.READ, "w": VfsNode.WRITE, "x": VfsNode.EXECUTE}.get(ch, 0)
	var mask := 0
	var value := 0
	for ch in who:
		valid = valid and ch in "ugoa"
		var shifts: Array = {"u": [6], "g": [3], "o": [0], "a": [6, 3, 0]}.get(ch, [])
		for shift: int in shifts:
			mask |= 7 << shift
			value |= bits << shift
	var mode := current
	if valid and at == 0 and clause[at] == "+":
		# With nobody named, + grants only what the umask (022) allows: a bare
		# +w makes a file writable by its owner, not by everyone.
		value &= ~UMASK
	if valid:
		match clause[at]:
			"+":
				mode = current | value
			"-":
				mode = current & ~value
			"=":
				mode = (current & ~mask) | value
	return mode if valid else -1


static func _list_dir(node: VfsNode, flags: String, io: ShellIo) -> void:
	var dots := flags.contains("a")
	var names := node.child_names(dots or flags.contains("A"))
	if flags.contains("l"):
		io.say("total %d" % names.size())
		if dots:
			io.say(_long_line(node, "./"))
			io.say(_long_line(node, "../"))
		for child_name in names:
			io.say(_long_line(node.child(child_name), _decorated(node.child(child_name))))
	else:
		var shown := PackedStringArray(["./", "../"]) if dots else PackedStringArray()
		for child_name in names:
			shown.append(_decorated(node.child(child_name)))
		if flags.contains("1"):
			for entry in shown:
				io.say(entry)
		elif not shown.is_empty():
			io.say("  ".join(shown))


## A name with the marker [code]ls -F[/code] adds: / for a directory, * for a program.
static func _decorated(node: VfsNode) -> String:
	var marker := ""
	if node.is_dir:
		marker = "/"
	elif node.is_executable():
		marker = "*"
	return node.name + marker


static func _long_line(node: VfsNode, shown: String) -> String:
	return (
		"%s 1 %s %s %s %s"
		% [
			node.mode_string(),
			node.owner.rpad(5),
			node.owner.rpad(5),
			str(node.size()).lpad(5),
			shown
		]
	)


static func _can_descend(sh: Shell, node: VfsNode) -> bool:
	var acting := sh.acting_user()
	return node.allows(acting, VfsNode.READ) and node.allows(acting, VfsNode.EXECUTE)


static func _tree_into(
	sh: Shell, node: VfsNode, indent: String, all: bool, counts: Array, io: ShellIo
) -> void:
	if not _can_descend(sh, node):
		io.say(indent + "`-- [error opening dir]")
		return
	var names := node.child_names(all)
	for index in names.size():
		var child := node.child(names[index])
		var last := index == names.size() - 1
		io.say(indent + ("`-- " if last else "|-- ") + names[index])
		if child.is_dir:
			counts[0] += 1
			_tree_into(sh, child, indent + ("    " if last else "|   "), all, counts, io)
		else:
			counts[1] += 1


static func _find_into(
	sh: Shell, node: VfsNode, shown: String, filters: Dictionary, io: ShellIo
) -> void:
	if _find_matches(node, shown, filters):
		io.say(shown)
	if not node.is_dir:
		return
	if not _can_descend(sh, node):
		io.fail("find: '%s': %s" % [shown, Shell.EACCES])
		return
	for child_name in node.child_names():
		_find_into(
			sh, node.child(child_name), shown.trim_suffix("/") + "/" + child_name, filters, io
		)


static func _find_matches(node: VfsNode, shown: String, filters: Dictionary) -> bool:
	var base := Vfs.basename(shown.trim_suffix("/"))
	if base.is_empty():
		base = shown
	var wanted: String = filters["type"]
	var matches := wanted.is_empty() or (wanted == "d") == node.is_dir
	if not String(filters["name"]).is_empty():
		matches = matches and base.match(filters["name"])
	if not String(filters["iname"]).is_empty():
		matches = matches and base.matchn(filters["iname"])
	return matches


## Why [param target] cannot be removed: an error message, [code]"-"[/code] to
## skip it silently, or an empty string when it can.
static func _rm_problem(sh: Shell, target: String, recursive: bool, force: bool) -> String:
	var found := sh.locate(target)
	var node: VfsNode = found["node"]
	var path: String = found["path"]
	var base := Vfs.basename(target.trim_suffix("/"))
	var complaint := "rm: cannot remove '%s': " % target
	var problem := ""
	if base == "." or base == "..":
		problem = "rm: refusing to remove '.' or '..' directory: skipping '%s'" % target
	elif path == "/":
		problem = (
			"rm: it is dangerous to operate recursively on '/'\n"
			+ "rm: use --no-preserve-root to override this failsafe"
		)
	elif node == null:
		problem = "-" if force else complaint + String(found["error"])
	elif node.is_dir and not recursive:
		problem = complaint + Shell.EISDIR
	elif sh.is_busy(path):
		problem = complaint + "Device or resource busy"
	elif not sh.can_write_dir(sh.vfs.lookup(Vfs.dirname(path))):
		problem = complaint + Shell.EACCES
	elif node.is_dir and not node.children.is_empty() and not sh.can_write_dir(node):
		problem = complaint + Shell.EACCES
	return problem


static func _transfer_problem(
	sh: Shell, verb: String, source: String, target_path: String, recursive: bool
) -> String:
	var moving := verb == "mv"
	var found := sh.locate(source)
	var node: VfsNode = found["node"]
	var source_path: String = found["path"]
	var target_parent := sh.locate(Vfs.dirname(target_path))
	var target_node := sh.vfs.lookup(target_path)
	var action := "move" if moving else "copy"
	var acting := sh.acting_user()
	var problem := ""
	if node == null:
		problem = "%s: cannot stat '%s': %s" % [verb, source, found["error"]]
	elif source_path == target_path:
		problem = "%s: '%s' and '%s' are the same file" % [verb, source, source]
	elif node.is_dir and not recursive:
		problem = "cp: -r not specified; omitting directory '%s'" % source
	elif node.is_dir and Vfs.is_within(target_path, source_path):
		problem = "%s: cannot %s '%s' to a subdirectory of itself" % [verb, action, source]
	elif target_parent["node"] == null:
		problem = "%s: cannot %s '%s': %s" % [verb, action, source, target_parent["error"]]
	elif target_node != null and target_node.is_dir != node.is_dir:
		problem = "%s: cannot overwrite '%s' with '%s'" % [verb, target_node.name, source]
	elif target_node != null and target_node.is_dir and not target_node.children.is_empty():
		problem = "%s: cannot overwrite '%s': Directory not empty" % [verb, target_node.name]
	elif _overwrites_file(moving, target_node) and not target_node.allows(acting, VfsNode.WRITE):
		# cp writes INTO a file that is already there, so it needs that file's
		# write bit, not the directory's.
		problem = "cp: cannot create regular file '%s': %s" % [target_node.name, Shell.EACCES]
	elif not _overwrites_file(moving, target_node) and not sh.can_write_dir(target_parent["node"]):
		problem = "%s: cannot %s '%s': %s" % [verb, action, source, Shell.EACCES]
	elif moving and sh.is_busy(source_path):
		problem = "mv: cannot move '%s': Device or resource busy" % source
	elif moving and not sh.can_write_dir(sh.vfs.lookup(Vfs.dirname(source_path))):
		problem = "mv: cannot move '%s': %s" % [source, Shell.EACCES]
	elif not moving and not node.is_dir and not node.allows(acting, VfsNode.READ):
		problem = "cp: cannot open '%s' for reading: %s" % [source, Shell.EACCES]
	return problem


## True when a copy would write into a file that already exists.
static func _overwrites_file(moving: bool, target_node: VfsNode) -> bool:
	return not moving and target_node != null and not target_node.is_dir


## Carries out a move or copy that [method _transfer_problem] allowed. Returns
## false when a copy brought nothing across (a directory the hero may not read).
static func _do_transfer(
	sh: Shell, source: String, target_path: String, moving: bool, io: ShellIo
) -> bool:
	var source_path := sh.absolute(source)
	var original := sh.vfs.lookup(source_path)
	var target_node := sh.vfs.lookup(target_path)
	var node: VfsNode
	if moving:
		node = sh.vfs.detach(source_path)
		if node.is_dir:
			sh.procs.rehome(source_path, target_path)
	elif _overwrites_file(moving, target_node):
		# The file already there keeps its owner and mode and takes the text
		# (and so the nature) of what was copied over it.
		target_node.content = original.content
		target_node.meta = original.meta.duplicate(true)
		sh.vfs.touch()
		return true
	else:
		node = _copy_tree(sh, original, source, io)
	if node == null:
		return false
	node.name = Vfs.basename(target_path)
	sh.vfs.attach(Vfs.dirname(target_path), node)
	return true


## A copy of [param node] and whatever beneath it the acting user may read,
## owned by them. What they may not read is reported and left behind, as
## [code]cp -r[/code] does; returns null when that is the node itself.
static func _copy_tree(sh: Shell, node: VfsNode, shown: String, io: ShellIo) -> VfsNode:
	var acting := sh.acting_user()
	if node.is_dir and not _can_descend(sh, node):
		io.fail("cp: cannot access '%s': %s" % [shown, Shell.EACCES])
		return null
	if not node.is_dir and not node.allows(acting, VfsNode.READ):
		io.fail("cp: cannot open '%s' for reading: %s" % [shown, Shell.EACCES])
		return null
	var copy := VfsNode.new()
	copy.name = node.name
	copy.is_dir = node.is_dir
	copy.content = node.content
	copy.mode = node.mode
	copy.owner = acting
	copy.meta = node.meta.duplicate(true)
	for child_name: String in node.children:
		var child := _copy_tree(
			sh, node.child(child_name), shown.trim_suffix("/") + "/" + child_name, io
		)
		if child != null:
			copy.children[child_name] = child
	return copy
