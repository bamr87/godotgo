class_name Shell
extends RefCounted
## A small bash for the keep: it reads a line, splits it into pipelines, and
## runs real commands against a [Vfs] and a [ProcTable].
##
## The commands behave like their namesakes, permissions included, so what a
## player learns here works in any terminal. The class is pure logic: a line
## goes in, a [ShellResult] comes out, and nothing needs a scene.
##
## The file commands live in [ShellFiles], the text commands in [ShellText] and
## the process commands in [ShellProcs]; this class owns the session (who you
## are, where you stand, your variables and history) and the plumbing between
## commands.

const ENOENT := "No such file or directory"
const EACCES := "Permission denied"
const ENOTDIR := "Not a directory"
const EISDIR := "Is a directory"

## How deeply one script may run another before the shell gives up.
const MAX_DEPTH := 8

var vfs: Vfs
var procs: ProcTable
## The directory the hero stands in, as an absolute path.
var cwd := "/"
var user := "hero"
var home := "/home/hero"
var hostname := "keep"
## Environment variables. [code]?[/code] holds the last exit code.
var env: Dictionary = {}
## Every line typed, oldest first.
var history: PackedStringArray = []
## The password [code]sudo[/code] asks for. Empty means sudo can never succeed.
var sudo_password := ""
## True once the password has been given; later sudo commands run unasked.
var sudo_authed := false
## Runs a file that carries a [code]program[/code] attribute. Called with
## [code](node: VfsNode, path: String, args: PackedStringArray, io: ShellIo)[/code].
var program_runner := Callable()
## Returns the text [code]hint[/code] prints.
var hint_provider := Callable()
## Paths [code]rm[/code] and [code]mv[/code] refuse to touch.
var protected: PackedStringArray = ["/"]

var _pending_line := ""
var _acting := ""
var _depth := 0


## Splits [param args] into single-letter flags and everything else. Returns
## [code]{"flags": "la", "rest": [...], "bad": "x"}[/code], where [code]bad[/code]
## is the first flag not listed in [param known]. [code]--[/code] ends the flags.
static func split_flags(args: PackedStringArray, known: String) -> Dictionary:
	var flags := ""
	var rest := PackedStringArray()
	var bad := ""
	var open := true
	for arg in args:
		if open and arg == "--":
			open = false
		elif open and arg.length() > 1 and arg.begins_with("-") and not arg.begins_with("--"):
			for ch in arg.substr(1):
				if ch in known:
					flags += ch
				elif bad.is_empty():
					bad = ch
		else:
			rest.append(arg)
	return {"flags": flags, "rest": rest, "bad": bad}


## [param text] as an integer, for text already known to be a valid one. A
## number too long for 64 bits is clamped rather than handed to the engine,
## which would print an error of its own for it.
static func to_number(text: String) -> int:
	var digits := text.trim_prefix("-").trim_prefix("+")
	if digits.length() > 18:
		return -999999999999999999 if text.begins_with("-") else 999999999999999999
	return text.to_int()


## Fails the command when [param parsed], a [method split_flags] result,
## holds a flag the command does not know. Returns true when it did. A flag
## silently ignored teaches the wrong thing: [code]rm -i[/code] must not delete
## without asking.
static func reject_flags(parsed: Dictionary, verb: String, io: ShellIo, code := 1) -> bool:
	var bad := String(parsed["bad"])
	if bad.is_empty():
		return false
	io.fail(
		(
			"%s: invalid option -- '%s'\nTry 'man %s' for what it understands here."
			% [verb, bad, verb]
		),
		code
	)
	return true


func _init(filesystem: Vfs = null, processes: ProcTable = null) -> void:
	vfs = filesystem if filesystem != null else Vfs.new()
	procs = processes if processes != null else ProcTable.new()
	set_identity(user, home)


## Sets who the hero is and where their home lies, and seeds the environment.
func set_identity(user_name: String, home_path: String) -> void:
	user = user_name
	home = home_path
	env["USER"] = user
	env["HOME"] = home
	env["SHELL"] = "/bin/bash"
	env["PWD"] = cwd
	env["?"] = "0"


## Runs one typed line and returns what it printed and did. While
## [method awaiting_password] is true the line is taken as the answer instead.
func run(line: String) -> ShellResult:
	var result := ShellResult.new()
	var typed := line.strip_edges()
	if awaiting_password():
		_answer_password(typed, result)
	elif not typed.is_empty():
		history.append(typed)
		_run_line(typed, result)
	env["?"] = str(result.code)
	return result


## True while the shell is waiting for the sudo password.
func awaiting_password() -> bool:
	return not _pending_line.is_empty()


## Abandons a pending password question, as Ctrl+C would.
func cancel_prompt() -> void:
	_pending_line = ""


## The prompt bash would show: [code]hero@keep:~$ [/code].
func prompt() -> String:
	var shown := cwd
	if Vfs.is_within(cwd, home):
		shown = "~" + cwd.substr(home.length())
	return "%s@%s:%s$ " % [user, hostname, shown]


## The user commands run as right now: root inside a sudo, the hero otherwise.
func acting_user() -> String:
	return user if _acting.is_empty() else _acting


## [param path] as an absolute path, resolved against where the hero stands.
func absolute(path: String) -> String:
	return Vfs.normalize(path, cwd)


## Walks to [param path] the way the kernel does, refusing to pass through a
## directory the acting user may not enter. Returns
## [code]{"path": absolute, "node": VfsNode or null, "error": ""}[/code].
func locate(path: String) -> Dictionary:
	var target := absolute(path)
	var node := vfs.root
	var error := ""
	var acting := acting_user()
	for part in target.split("/", false):
		if not node.is_dir:
			error = ENOTDIR
		elif not node.allows(acting, VfsNode.EXECUTE):
			error = EACCES
		elif not node.children.has(part):
			error = ENOENT
		if not error.is_empty():
			node = null
			break
		node = node.child(part)
	return {"path": target, "node": node, "error": error}


## True when the acting user may add, remove or rename entries in [param dir_node].
func can_write_dir(dir_node: VfsNode) -> bool:
	var acting := acting_user()
	return (
		dir_node != null
		and dir_node.is_dir
		and dir_node.allows(acting, VfsNode.WRITE)
		and dir_node.allows(acting, VfsNode.EXECUTE)
	)


## True when [param path] must not be removed or moved: it is protected, or
## the hero is standing in it or beneath it.
func is_busy(path: String) -> bool:
	return path in protected or Vfs.is_within(cwd, path)


## Moves the hero to [param path] without any checks. The game uses it to place
## the hero; players go through [code]cd[/code].
func teleport(path: String) -> void:
	var node := vfs.lookup(path)
	if node != null and node.is_dir:
		env["OLDPWD"] = cwd
		cwd = path
		env["PWD"] = cwd
		node.visited = true
		vfs.touch()


## Expands a wildcard [param pattern] against the filesystem, in byte order.
## [code]*[/code] and [code]?[/code] may appear in any path component and never
## match a leading dot. No match gives an empty list.
func glob(pattern: String) -> PackedStringArray:
	var rooted := pattern.begins_with("/")
	var prefixes := PackedStringArray(["/" if rooted else ""])
	var parts := pattern.trim_prefix("/").split("/")
	for index in parts.size():
		var part := parts[index]
		var tail := "" if index == parts.size() - 1 else "/"
		var next := PackedStringArray()
		for prefix in prefixes:
			if not (part.contains("*") or part.contains("?")):
				next.append(prefix + part + tail)
			else:
				next.append_array(_glob_dir(prefix, part, tail))
		prefixes = next
	var matches := PackedStringArray()
	for candidate in prefixes:
		if locate(candidate)["node"] != null:
			matches.append(candidate)
	return matches


## The entries of the directory [param prefix] matching [param part], each
## written as [param prefix] + name + [param tail]. A non-empty tail means more
## path follows, so only directories qualify.
func _glob_dir(prefix: String, part: String, tail: String) -> PackedStringArray:
	var matches := PackedStringArray()
	var node: VfsNode = locate("." if prefix.is_empty() else prefix)["node"]
	if node != null and node.is_dir and node.allows(acting_user(), VfsNode.READ):
		for child_name in node.child_names(part.begins_with(".")):
			if child_name.match(part) and (tail.is_empty() or node.child(child_name).is_dir):
				matches.append(prefix + child_name + tail)
	return matches


## Tab completion for [param line]. Returns [code]{"line": completed, "options": [...]}[/code]:
## a single match is filled in, several are completed as far as they agree and
## listed in [code]options[/code].
func complete(line: String) -> Dictionary:
	var cut := line.rfind(" ") + 1
	var head := line.substr(0, cut)
	var word := line.substr(cut)
	var before := head.strip_edges()
	var wants_command := before.is_empty() or before == "sudo" or before == "man"
	for ending: String in ["|", ";", "&&", " sudo", " man"]:
		wants_command = wants_command or before.ends_with(ending)
	var options := PackedStringArray()
	if wants_command and not word.contains("/"):
		for command in ManPages.commands():
			if command.begins_with(word):
				options.append(command)
	else:
		options = _complete_path(word)
	var completed := word
	if options.size() == 1:
		completed = options[0] if options[0].ends_with("/") else options[0] + " "
		options = PackedStringArray()
	elif options.size() > 1:
		completed = _common_prefix(options)
	return {"line": head + completed, "options": options}


func _complete_path(word: String) -> PackedStringArray:
	var cut := word.rfind("/") + 1
	var dir_text := word.substr(0, cut)
	var base := word.substr(cut)
	var lookup := home + dir_text.substr(1) if dir_text.begins_with("~") else dir_text
	var found := locate("." if lookup.is_empty() else lookup)
	var node: VfsNode = found["node"]
	var options := PackedStringArray()
	if node != null and node.is_dir and node.allows(acting_user(), VfsNode.READ):
		for child_name in node.child_names(base.begins_with(".")):
			if child_name.begins_with(base):
				var suffix := "/" if node.child(child_name).is_dir else ""
				options.append(dir_text + child_name + suffix)
	return options


func _common_prefix(options: PackedStringArray) -> String:
	var prefix := options[0]
	for option in options:
		while not option.begins_with(prefix):
			prefix = prefix.substr(0, prefix.length() - 1)
	return prefix


func _answer_password(answer: String, result: ShellResult) -> void:
	var pending := _pending_line
	_pending_line = ""
	if not sudo_password.is_empty() and answer == sudo_password:
		sudo_authed = true
		_run_line(pending, result)
	else:
		result.add_err(["Sorry, try again.", "sudo: 1 incorrect password attempt"])
		result.code = 1


func _run_line(line: String, result: ShellResult) -> void:
	var lexed := ShellLexer.tokenize(line, env, home)
	var error: String = lexed["error"]
	var commands: Array = []
	if error.is_empty():
		var parsed := ShellLexer.parse(lexed["tokens"])
		error = parsed["error"]
		commands = parsed["commands"]
	if not error.is_empty():
		result.add_err([error])
		result.code = 2
	elif _needs_password(commands) and _depth > 0:
		result.add_err(["sudo: a password is required"])
		result.code = 1
	elif _needs_password(commands):
		_pending_line = line
		result.prompt = "[sudo] password for %s: " % user
	else:
		# The whole line has been checked; now run it one command at a time,
		# expanding each just before it runs, as bash does: so that
		# `cd cellar && echo $PWD` and `ls nope ; echo $?` see what came before.
		for part: Dictionary in ShellLexer.split_commands(line):
			if part["connector"] == "&&" and result.code != 0:
				continue
			var lexed_part := ShellLexer.tokenize(part["source"], env, home)
			var parsed_part := ShellLexer.parse(lexed_part["tokens"])
			for command: Dictionary in parsed_part["commands"]:
				_run_pipeline(command["stages"], result)
			env["?"] = str(result.code)


func _needs_password(commands: Array) -> bool:
	if sudo_authed:
		return false
	for command: Dictionary in commands:
		for stage: Dictionary in command["stages"]:
			var words: Array = stage["words"]
			if words.size() > 1 and words[0]["text"] == "sudo" and words[1]["text"] != "-k":
				return true
	return false


func _run_pipeline(stages: Array, result: ShellResult) -> void:
	var piped := ""
	var has_pipe := false
	for stage: Dictionary in stages:
		var argv := _expand_words(stage["words"])
		var io := ShellIo.new()
		io.stdin = piped
		io.has_stdin = has_pipe
		var event := {"cmd": "" if argv.is_empty() else argv[0], "argv": argv, "cwd": cwd}
		# Bash opens a redirection before it runs the command: a file that
		# cannot be written means the command never runs, and `sort f > f`
		# empties f before sort reads it.
		var target := _open_redirect(stage["redirect"], stage["target"], io)
		if io.code == 0 and not argv.is_empty():
			_dispatch(argv, io)
		event["out"] = io.stdout()
		piped = event["out"]
		if not target.is_empty():
			_write_redirect(stage["redirect"], target, piped)
			io.event["wrote"] = target
		if stage["redirect"] != "":
			piped = ""
		has_pipe = true
		event["code"] = io.code
		event.merge(io.event, true)
		result.events.append(event)
		result.events.append_array(io.sub_events)
		result.add_err(io.err)
		result.add_notes(io.notes)
		result.code = io.code
		result.clear = result.clear or io.clear
	result.add_out(piped)


func _expand_words(words: Array) -> PackedStringArray:
	var argv := PackedStringArray()
	for word: Dictionary in words:
		var matches := glob(word["text"]) if word["glob"] else PackedStringArray()
		if matches.is_empty():
			argv.append(word["text"])
		else:
			argv.append_array(matches)
	return argv


## Checks that the stage's redirection can be written and creates (or, for
## [code]>[/code], empties) the file. Returns its absolute path, or an empty
## string when there is no redirection or it was refused (the stage has then
## failed and must not run).
func _open_redirect(operator: String, target: String, io: ShellIo) -> String:
	if operator.is_empty():
		return ""
	var found := locate(target)
	var node: VfsNode = found["node"]
	var parent := locate(Vfs.dirname(found["path"]))
	var parent_node: VfsNode = parent["node"]
	var opened := ""
	if found["error"] == EACCES or parent["error"] == EACCES:
		io.fail("bash: %s: %s" % [target, EACCES])
	elif node != null and node.is_dir:
		io.fail("bash: %s: %s" % [target, EISDIR])
	elif node != null and not node.allows(acting_user(), VfsNode.WRITE):
		io.fail("bash: %s: %s" % [target, EACCES])
	elif node == null and (parent_node == null or not parent_node.is_dir):
		io.fail("bash: %s: %s" % [target, ENOENT])
	elif node == null and not can_write_dir(parent_node):
		io.fail("bash: %s: %s" % [target, EACCES])
	else:
		opened = found["path"]
		if node == null or operator == ">":
			vfs.write(opened, "", acting_user())
	return opened


## Writes a stage's output to the file [method _open_redirect] opened.
func _write_redirect(operator: String, path: String, text: String) -> void:
	var node := vfs.lookup(path)
	var merged := text
	if operator == ">>" and node != null and not node.content.is_empty():
		merged = node.content if text.is_empty() else node.content + "\n" + text
	vfs.write(path, merged, acting_user())


func _dispatch(argv: PackedStringArray, io: ShellIo) -> void:
	var command := argv[0]
	var args := argv.slice(1)
	if args.has("--help") and ManPages.has(command):
		# Asking how a command works is not the same as using it.
		io.event["help"] = true
		io.say(ManPages.page(command))
		return
	match command:
		"pwd":
			io.say(cwd)
		"cd":
			_cd(args, io)
		"ls":
			ShellFiles.ls(self, args, io)
		"tree":
			ShellFiles.tree(self, args, io)
		"find":
			ShellFiles.find(self, args, io)
		"file":
			ShellFiles.file_type(self, args, io)
		"mkdir":
			ShellFiles.mkdir(self, args, io)
		"touch":
			ShellFiles.touch(self, args, io)
		"rm":
			ShellFiles.rm(self, args, io)
		"rmdir":
			ShellFiles.rmdir(self, args, io)
		"mv":
			ShellFiles.transfer(self, args, io, true)
		"cp":
			ShellFiles.transfer(self, args, io, false)
		"chmod":
			ShellFiles.chmod(self, args, io)
		"cat":
			ShellText.cat(self, args, io)
		"head":
			ShellText.head_tail(self, args, io, true)
		"tail":
			ShellText.head_tail(self, args, io, false)
		"grep":
			ShellText.grep(self, args, io)
		"wc":
			ShellText.wc(self, args, io)
		"sort":
			ShellText.sort(self, args, io)
		"uniq":
			ShellText.uniq(self, args, io)
		"echo":
			ShellText.echo(args, io)
		"ps":
			ShellProcs.ps(self, args, io)
		"kill":
			ShellProcs.kill(self, args, io)
		"sudo":
			_sudo(args, io)
		_:
			_dispatch_session(command, args, io)


## The commands that only read or change the session itself.
func _dispatch_session(command: String, args: PackedStringArray, io: ShellIo) -> void:
	match command:
		"whoami":
			io.say(acting_user())
		"env":
			_print_env(io)
		"export":
			for arg in args:
				_assign(arg)
		"unset":
			for arg in args:
				env.erase(arg)
		"history":
			for index in history.size():
				io.say("%5d  %s" % [index + 1, history[index]])
		"clear":
			io.clear = true
		"help":
			io.say(ManPages.overview())
		"man":
			_man(args, io)
		"hint":
			var text := String(hint_provider.call()) if hint_provider.is_valid() else ""
			io.note(text if not text.is_empty() else "No one answers.")
		"exit", "logout":
			io.note("There is no leaving the keep that way. The only way out is down.")
		_:
			_run_other(command, args, io)


func _run_other(command: String, args: PackedStringArray, io: ShellIo) -> void:
	if command.contains("/"):
		_execute(command, args, io)
	elif _is_assignment(command) and args.is_empty():
		_assign(command)
	else:
		io.fail("bash: %s: command not found" % command, 127)
		var here := vfs.lookup(Vfs.join(cwd, command))
		if here != null and here.is_dir:
			io.note("%s is a directory. Enter it with: cd %s" % [command, command])
		elif here != null:
			io.note(
				(
					(
						"There is a file called %s here. To run a program in the room you"
						+ " stand in, give its path: ./%s"
					)
					% [command, command]
				)
			)


func _cd(args: PackedStringArray, io: ShellIo) -> void:
	var target := home if args.is_empty() else args[0]
	if target == "-":
		target = String(env.get("OLDPWD", cwd))
		io.say(target)
	var found := locate(target)
	var node: VfsNode = found["node"]
	if node == null:
		io.fail("bash: cd: %s: %s" % [target, found["error"]])
	elif not node.is_dir:
		io.fail("bash: cd: %s: %s" % [target, ENOTDIR])
	elif not node.allows(acting_user(), VfsNode.EXECUTE):
		io.fail("bash: cd: %s: %s" % [target, EACCES])
	else:
		io.event["from"] = cwd
		io.event["to"] = found["path"]
		teleport(found["path"])


func _sudo(args: PackedStringArray, io: ShellIo) -> void:
	if args.is_empty():
		io.fail("usage: sudo COMMAND")
	elif args[0] == "-k":
		sudo_authed = false
	elif args[0] == "cd":
		io.fail("sudo: cd: command not found")
		io.note(
			(
				"cd is part of the shell itself, so sudo cannot run it."
				+ " Change the door instead: sudo chmod +x DIR"
			)
		)
	elif args[0] in ["su", "-i", "-s", "bash", "sh"]:
		io.fail("sudo: the Warden lends power one command at a time")
	elif not sudo_authed:
		io.fail("sudo: a password is required")
	else:
		var before := _acting
		_acting = "root"
		_dispatch(args, io)
		_acting = before
		io.event["sudo"] = true
		io.event["cmd"] = args[0]


func _execute(command: String, args: PackedStringArray, io: ShellIo) -> void:
	var found := locate(command)
	var node: VfsNode = found["node"]
	if node == null:
		io.fail("bash: %s: %s" % [command, found["error"]], 127)
	elif node.is_dir:
		io.fail("bash: %s: %s" % [command, EISDIR], 126)
	elif not node.allows(acting_user(), VfsNode.EXECUTE):
		io.fail("bash: %s: %s" % [command, EACCES], 126)
		io.note("It is not marked as something you may run. chmod +x would change that.")
	else:
		io.event["exec"] = found["path"]
		if node.meta.has("program") and program_runner.is_valid():
			io.event["program"] = node.meta["program"]
			program_runner.call(node, found["path"], args, io)
		else:
			_run_script(node, io)


## Runs a plain text file as a script: each line is a command.
func _run_script(node: VfsNode, io: ShellIo) -> void:
	if _depth >= MAX_DEPTH:
		io.fail("bash: script nests too deeply")
		return
	# A script runs in a shell of its own: where it goes and what it sets do
	# not follow you back, which is exactly what surprises people about cd in
	# a script.
	var came_from := cwd
	var outer_env := env.duplicate()
	_depth += 1
	for line in node.lines():
		var sub := ShellResult.new()
		_run_line(line.strip_edges(), sub)
		if not sub.out.is_empty():
			io.say(sub.out)
		io.err.append_array(sub.err.split("\n", false))
		io.notes.append_array(sub.notes.split("\n", false))
		io.sub_events.append_array(sub.events)
		io.code = sub.code
		io.clear = io.clear or sub.clear
	_depth -= 1
	cwd = came_from
	env = outer_env


func _man(args: PackedStringArray, io: ShellIo) -> void:
	if args.is_empty():
		io.fail("What manual page do you want?\nFor example, try 'man ls'.")
	elif ManPages.has(args[0]):
		io.say(ManPages.page(args[0]))
	else:
		io.fail("No manual entry for %s" % args[0], 16)


func _print_env(io: ShellIo) -> void:
	var names := PackedStringArray()
	for key: String in env:
		if key != "?":
			names.append(key)
	names.sort()
	for key in names:
		io.say("%s=%s" % [key, env[key]])


func _is_assignment(word: String) -> bool:
	var cut := word.find("=")
	return cut > 0 and word.substr(0, cut).is_valid_ascii_identifier()


func _assign(word: String) -> void:
	if _is_assignment(word):
		var cut := word.find("=")
		env[word.substr(0, cut)] = word.substr(cut + 1)
