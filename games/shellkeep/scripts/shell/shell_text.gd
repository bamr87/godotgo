class_name ShellText
extends RefCounted
## The commands that read and reshape text: cat, head, tail, grep, wc, sort,
## uniq and echo. Each reads the files it is given or, with none, whatever the
## previous command piped in, which is what makes pipelines work.

const _REGEX_SPECIALS := "\\.^$*+?()[]{}|"
const _BASIC_ESCAPED_OPERATORS := "+?|(){}"


## The texts a command should read: one entry per readable file in
## [param files], or the piped input when there are none. Each entry is
## [code]{"name": as typed, "path": absolute, "lines": [...]}[/code]. Files that
## cannot be read are reported on standard error under [param verb].
static func inputs(
	sh: Shell, verb: String, files: PackedStringArray, io: ShellIo
) -> Array[Dictionary]:
	var sources: Array[Dictionary] = []
	var paths: Array[String] = []
	if files.is_empty() and io.has_stdin:
		sources.append({"name": "", "path": "", "lines": io.stdin_lines()})
	elif files.is_empty():
		io.fail("%s: nothing to read. Name a file, or pipe something in." % verb, 2)
	for target in files:
		var found := sh.locate(target)
		var node: VfsNode = found["node"]
		if node == null:
			io.fail("%s: %s: %s" % [verb, target, found["error"]], 2)
		elif node.is_dir:
			io.fail("%s: %s: %s" % [verb, target, Shell.EISDIR], 2)
		elif not node.allows(sh.acting_user(), VfsNode.READ):
			io.fail("%s: %s: %s" % [verb, target, Shell.EACCES], 2)
		else:
			sources.append({"name": target, "path": found["path"], "lines": node.lines()})
			paths.append(found["path"])
	io.event["paths"] = paths
	return sources


## cat: prints files end to end. [code]-n[/code] numbers the lines.
static func cat(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "n")
	var numbered := String(parsed["flags"]).contains("n")
	var count := 0
	if Shell.reject_flags(parsed, "cat", io):
		return
	for source in inputs(sh, "cat", parsed["rest"], io):
		for line: String in source["lines"]:
			count += 1
			io.say("%6d  %s" % [count, line] if numbered else line)


## head ([param from_start] true) and tail (false): the first or last lines,
## ten unless [code]-n N[/code] or [code]-N[/code] says otherwise. As in the
## real tools, [code]head -n -N[/code] is all but the last N and
## [code]tail -n +N[/code] is everything from line N on.
static func head_tail(sh: Shell, args: PackedStringArray, io: ShellIo, from_start: bool) -> void:
	var verb := "head" if from_start else "tail"
	var count := "10"
	var files := PackedStringArray()
	var index := 0
	while index < args.size():
		var arg := args[index]
		if arg == "-n" and index + 1 < args.size():
			index += 1
			count = args[index]
		elif arg.begins_with("-n") and arg.substr(2).is_valid_int():
			count = arg.substr(2)
		elif arg.begins_with("-") and arg.substr(1).is_valid_int():
			count = arg.substr(1)
		else:
			files.append(arg)
		index += 1
	if not count.is_valid_int():
		io.fail("%s: invalid number of lines: '%s'" % [verb, count])
		return
	var sources := inputs(sh, verb, files, io)
	for source in sources:
		var lines: PackedStringArray = source["lines"]
		if sources.size() > 1:
			io.say("==> %s <==" % source["name"])
		var span := _line_span(lines.size(), count, from_start)
		for line in lines.slice(span[0], span[1]):
			io.say(line)


## The half-open range of lines head or tail prints from a file of
## [param total] lines for the count as typed (it may carry a sign).
static func _line_span(total: int, count: String, from_start: bool) -> Array[int]:
	var number := mini(absi(Shell.to_number(count)), total)
	var first := 0
	var last := total
	if from_start and count.begins_with("-"):
		last = total - number
	elif from_start:
		last = number
	elif count.begins_with("+"):
		first = clampi(Shell.to_number(count) - 1, 0, total)
	else:
		first = total - number
	return [first, last]


## grep: prints the lines matching a pattern. Exit code 1 means nothing matched.
static func grep(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "invcrRlE")
	var flags: String = parsed["flags"]
	var rest: PackedStringArray = parsed["rest"]
	var recursive := flags.contains("r") or flags.contains("R")
	var matched := 0
	if not String(parsed["bad"]).is_empty():
		io.fail("grep: invalid option -- '%s'" % parsed["bad"], 2)
	elif rest.is_empty():
		io.fail("Usage: grep [OPTION]... PATTERN [FILE]...", 2)
	else:
		var files := rest.slice(1)
		if recursive:
			files = _files_below(sh, files, io)
		var sources: Array[Dictionary] = []
		if not (recursive and files.is_empty()):
			sources = inputs(sh, "grep", files, io)
		var regex := _compile(rest[0], flags.contains("i"), flags.contains("E"))
		for source: Dictionary in sources:
			matched += _grep_source(source, regex, flags, sources.size() > 1 or recursive, io)
		if matched == 0 and io.code == 0:
			io.code = 1
		io.event["pattern"] = rest[0]
	io.event["matched"] = matched


## wc: counts lines, words and characters.
static func wc(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "lwcm")
	var flags: String = parsed["flags"]
	if Shell.reject_flags(parsed, "wc", io):
		return
	if flags.is_empty():
		flags = "lwc"
	var sources := inputs(sh, "wc", parsed["rest"], io)
	var totals := [0, 0, 0]
	for source in sources:
		var counts := _count(source["lines"])
		for index in 3:
			totals[index] += counts[index]
		io.say(_wc_line(counts, flags, source["name"]))
	if sources.size() > 1:
		io.say(_wc_line(totals, flags, "total"))


## sort: sorts lines; [code]-r[/code] reverses, [code]-n[/code] compares as
## numbers, [code]-u[/code] keeps each line once.
static func sort(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "rnu")
	var flags: String = parsed["flags"]
	if Shell.reject_flags(parsed, "sort", io):
		return
	var lines: Array[String] = []
	for source in inputs(sh, "sort", parsed["rest"], io):
		lines.append_array(Array(source["lines"] as PackedStringArray))
	if flags.contains("n"):
		lines.sort_custom(func(a: String, b: String) -> bool: return a.to_float() < b.to_float())
	else:
		lines.sort()
	if flags.contains("r"):
		lines.reverse()
	var previous := ""
	for index in lines.size():
		if not flags.contains("u") or index == 0 or lines[index] != previous:
			io.say(lines[index])
		previous = lines[index]


## uniq: collapses runs of identical adjacent lines; [code]-c[/code] counts them.
static func uniq(sh: Shell, args: PackedStringArray, io: ShellIo) -> void:
	var parsed := Shell.split_flags(args, "cdu")
	var flags: String = parsed["flags"]
	if Shell.reject_flags(parsed, "uniq", io):
		return
	var lines := PackedStringArray()
	for source in inputs(sh, "uniq", parsed["rest"], io):
		lines.append_array(source["lines"])
	var index := 0
	while index < lines.size():
		var run := 1
		while index + run < lines.size() and lines[index + run] == lines[index]:
			run += 1
		var keep := true
		if flags.contains("d"):
			keep = run > 1
		elif flags.contains("u"):
			keep = run == 1
		if keep:
			io.say("%7d %s" % [run, lines[index]] if flags.contains("c") else lines[index])
		index += run


## echo: prints its arguments separated by spaces.
static func echo(args: PackedStringArray, io: ShellIo) -> void:
	var words := args.slice(1) if not args.is_empty() and args[0] == "-n" else args
	io.say(" ".join(words))


## Every readable file at or below each of [param starts] (the current
## directory when there are none), named the way [code]grep -r[/code] prints them.
static func _files_below(sh: Shell, starts: PackedStringArray, io: ShellIo) -> PackedStringArray:
	var files := PackedStringArray()
	for start in starts if not starts.is_empty() else PackedStringArray(["."]):
		var found := sh.locate(start)
		if found["node"] == null:
			io.fail("grep: %s: %s" % [start, found["error"]], 2)
		else:
			_collect_files(sh, found["node"], start, files, io)
	return files


static func _collect_files(
	sh: Shell, node: VfsNode, shown: String, files: PackedStringArray, io: ShellIo
) -> void:
	var acting := sh.acting_user()
	if not node.is_dir:
		files.append(shown)
	elif not (node.allows(acting, VfsNode.READ) and node.allows(acting, VfsNode.EXECUTE)):
		io.fail("grep: %s: %s" % [shown, Shell.EACCES], 2)
	else:
		for child_name in node.child_names():
			var child_shown := shown.trim_suffix("/") + "/" + child_name
			_collect_files(sh, node.child(child_name), child_shown, files, io)


## Compiles [param pattern] the way grep reads it, falling back to a literal
## match when it is not a valid expression. Plain grep uses basic syntax, in
## which [code]+ ? | ( ) { }[/code] are ordinary characters unless escaped;
## [code]-E[/code] ([param extended]) gives them their special meaning.
static func _compile(pattern: String, ignore_case: bool, extended := false) -> RegEx:
	var prefix := "(?i)" if ignore_case else ""
	var regex := RegEx.new()
	var source := pattern if extended else basic_to_extended(pattern)
	if regex.compile(prefix + source, false) != OK:
		var literal := ""
		for ch in pattern:
			literal += "\\" + ch if ch in _REGEX_SPECIALS else ch
		regex.compile(prefix + literal, false)
	return regex


## Rewrites a basic regular expression as an extended one: an unescaped
## [code]+ ? | ( ) { }[/code] becomes a literal, and an escaped one an operator.
static func basic_to_extended(pattern: String) -> String:
	var converted := ""
	var index := 0
	while index < pattern.length():
		var ch := pattern[index]
		var next := pattern[index + 1] if index + 1 < pattern.length() else ""
		if ch == "\\" and next in _BASIC_ESCAPED_OPERATORS and not next.is_empty():
			converted += next
			index += 1
		elif ch == "\\" and not next.is_empty():
			converted += ch + next
			index += 1
		elif ch in _BASIC_ESCAPED_OPERATORS:
			converted += "\\" + ch
		else:
			converted += ch
		index += 1
	return converted


static func _grep_source(
	source: Dictionary, regex: RegEx, flags: String, named: bool, io: ShellIo
) -> int:
	var prefix := "%s:" % source["name"] if named else ""
	var lines: PackedStringArray = source["lines"]
	var quiet := flags.contains("c") or flags.contains("l")
	var count := 0
	for index in lines.size():
		if (regex.search(lines[index]) != null) != flags.contains("v"):
			count += 1
			if not quiet:
				var number := "%d:" % (index + 1) if flags.contains("n") else ""
				io.say(prefix + number + lines[index])
	if flags.contains("c"):
		io.say(prefix + str(count))
	elif flags.contains("l") and count > 0:
		io.say(source["name"])
	return count


static func _count(lines: PackedStringArray) -> Array[int]:
	var words := 0
	var chars := 0
	for line in lines:
		words += line.replace("\t", " ").split(" ", false).size()
		chars += line.length() + 1
	return [lines.size(), words, chars]


static func _wc_line(counts: Array, flags: String, shown: String) -> String:
	var parts := PackedStringArray()
	if flags.contains("l"):
		parts.append(str(counts[0]))
	if flags.contains("w"):
		parts.append(str(counts[1]))
	if flags.contains("c") or flags.contains("m"):
		parts.append(str(counts[2]))
	if not shown.is_empty():
		parts.append(shown)
	return " ".join(parts)
