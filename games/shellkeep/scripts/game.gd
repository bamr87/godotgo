extends Session
## Shellkeep's session, registered in project.godot as the autoload
## [code]Game[/code].
##
## The framework's [Session] owns the round: here the objective counter is
## quests completed and the score is gold. This class adds the keep itself - a
## [Vfs], a [ProcTable] and the [Shell] the player types into - and the rules
## that turn commands into progress: which command completes which quest, what
## the keep's four programs do, what a monster's bite costs, and the one way to
## lose (destroying something the keep cannot be finished without).
##
## Everything goes through [method run_line], so the whole game can be played
## from a test with nothing but strings.

## Emitted after every command and anything else that changes the dungeon, so
## views know to redraw.
signal world_changed
## Emitted when the hero ends up in a different directory.
signal room_changed(from: String, to: String)
## Emitted whenever [member hp] or [member max_hp] changes.
signal health_changed(hp: int, max_hp: int)
## Emitted as each quest is completed, with its entry from [constant QuestLog.QUESTS].
signal quest_completed(quest: Dictionary)
## A line for the terminal that no command printed: a bite, a fall.
signal narrated(text: String)
## Emitted when the hero's health runs out and they are carried back to the start.
signal hero_fell

## Blows the hero can take at the start.
const START_HP := 5
## Extra blows the armourer's potion grants.
const POTION_BONUS := 2
## Gold for completing a quest.
const QUEST_GOLD := 10
## Gold lost when the hero falls.
const FALL_PENALTY := 20
## Reason given to [method Session.lose] when something vital was destroyed.
const REASON_UNMADE := "unmade"

const CELLAR := "/keep/cellar"
const CRYPT := "/keep/crypt"
const STACKS := "/keep/library/stacks"
const ROSTER := "/keep/library/roster"

var vfs: Vfs
var procs: ProcTable
var shell: Shell
var quests: QuestLog
var hp := START_HP
var max_hp := START_HP
## Command lines typed so far. A password given to sudo is not one.
var commands_run := 0
## Where the hero starts and is carried back to on falling.
var start_path := "/"
## The kind of thing whose destruction lost the game, when it was lost that way.
var unmade_kind := ""

var _vital_kinds: PackedStringArray = []
var _used: Dictionary = {}
## The rooms the rules name, held as nodes: a room renamed or moved (root can)
## is still the same room, so its quest can still be completed.
var _rooms: Dictionary = {}


## Builds the keep and starts a round. An empty [param manifest] loads the
## shipped dungeon. Returns false when the manifest had errors (it is still
## loaded as far as it could be read).
func begin(manifest := "") -> bool:
	if manifest.is_empty():
		return begin_with(DungeonLoader.load_file())
	return begin_with(DungeonLoader.parse(manifest))


## Starts a round in a dungeon that is already built: the result of
## [method DungeonLoader.parse] or [method DungeonLoader.from_data]. Returns
## false when it carries errors.
func begin_with(dungeon: Dictionary) -> bool:
	var errors: PackedStringArray = dungeon["errors"]
	var meta: Dictionary = dungeon["meta"]
	vfs = dungeon["vfs"]
	procs = dungeon["procs"]
	var home := String(meta.get("home", "/home/hero"))
	start_path = String(meta.get("start", "/"))
	shell = Shell.new(vfs, procs)
	shell.set_identity(String(meta.get("user", "hero")), home)
	shell.sudo_password = String(meta.get("sudo", ""))
	shell.program_runner = _run_program
	shell.hint_provider = hint
	shell.protected = PackedStringArray(["/", Vfs.dirname(home), home, start_path])
	shell.teleport(start_path)
	quests = QuestLog.new()
	hp = START_HP
	max_hp = START_HP
	commands_run = 0
	unmade_kind = ""
	_used.clear()
	_rooms.clear()
	for room: String in [CELLAR, CRYPT, STACKS]:
		_rooms[room] = vfs.lookup(room)
	_vital_kinds = PackedStringArray()
	for path in vfs.walk("/"):
		var node := vfs.lookup(path)
		if node.meta.has("vital") and not node.kind() in _vital_kinds:
			_vital_kinds.append(node.kind())
	start(quests.size(), 0.0)
	health_changed.emit(hp, max_hp)
	world_changed.emit()
	return errors.is_empty()


## Clears the keep along with the round. The keep goes first, so anything
## listening for the state change already sees it gone.
func reset() -> void:
	vfs = null
	procs = null
	shell = null
	quests = null
	hp = START_HP
	max_hp = START_HP
	commands_run = 0
	unmade_kind = ""
	_used.clear()
	_rooms.clear()
	super()


## Adds what a save file or a summary screen wants to know about the run.
func summary() -> Dictionary:
	var result := super()
	result["commands"] = commands_run
	result["hp"] = hp
	return result


## Runs one line as if typed at the prompt, then applies the rules: bounties,
## quests, and the check that nothing vital was destroyed. Quest news is added
## to the result's notes so the terminal prints it under the command.
func run_line(line: String) -> ShellResult:
	if shell == null:
		return ShellResult.new()
	var from := shell.cwd
	if not (line.strip_edges().is_empty() or shell.awaiting_password()):
		commands_run += 1
	var result := shell.run(line)
	if is_playing():
		_pay_bounties(result)
		_check_quests(result)
		_check_vitals(result)
	if shell.cwd != from:
		room_changed.emit(from, shell.cwd)
	world_changed.emit()
	return result


## The directory the hero stands in.
func cwd() -> String:
	return "/" if shell == null else shell.cwd


## The node of the directory the hero stands in, or null before [method begin].
func here() -> VfsNode:
	return null if vfs == null else vfs.lookup(cwd())


## The quest the HUD should show: see [method QuestLog.current]. Empty when all are done.
func current_quest() -> Dictionary:
	return {} if quests == null else quests.current()


## What the [code]hint[/code] command says.
func hint() -> String:
	var quest := current_quest()
	if quest.is_empty():
		return "Every quest is done. The keep has nothing left to teach you."
	return "%s. %s" % [quest["title"], quest["hint"]]


## Takes [param amount] health from the hero. At zero they fall: see
## [signal hero_fell]. Returns false when no round is running.
func hurt(amount: int, source := "something") -> bool:
	if not is_playing() or amount <= 0:
		return false
	hp = maxi(hp - amount, 0)
	health_changed.emit(hp, max_hp)
	if hp == 0:
		_fall(source)
	return true


## Restores up to [param amount] health, never past [member max_hp].
func heal(amount: int) -> void:
	hp = mini(hp + amount, max_hp)
	health_changed.emit(hp, max_hp)


## True when a file of kind [code]sigil[/code] lies in the hero's home.
func sigil_in_home() -> bool:
	for path in vfs.walk(shell.home):
		var node := vfs.lookup(path)
		if not node.is_dir and node.kind() == "sigil":
			return true
	return false


## The number the lectern wants: how many different names the roster holds.
func lectern_answer() -> int:
	var names := {}
	var roster := vfs.lookup(ROSTER)
	if roster != null:
		for line in roster.lines():
			if not line.strip_edges().is_empty():
				names[line.strip_edges()] = true
	return names.size()


## True once the hero has used the one-shot program called [param program].
func has_used(program: String) -> bool:
	return _used.has(program)


func _fall(source: String) -> void:
	var from := shell.cwd
	var penalty := mini(score, FALL_PENALTY)
	add_score(-penalty)
	hp = max_hp
	shell.teleport(start_path)
	narrated.emit(
		(
			"The %s gets the better of you. You wake where you began, %d gold lighter."
			% [source, penalty]
		)
	)
	hero_fell.emit()
	health_changed.emit(hp, max_hp)
	if shell.cwd != from:
		room_changed.emit(from, shell.cwd)
	world_changed.emit()


func _pay_bounties(result: ShellResult) -> void:
	for proc in procs.every():
		if not proc["alive"] and not proc.has("paid"):
			proc["paid"] = true
			var meta: Dictionary = proc["meta"]
			var gold := int(meta.get("gold", "0"))
			if gold > 0:
				add_score(gold)
				result.add_notes(["You find %d gold where the %s was." % [gold, proc["name"]]])


func _check_quests(result: ShellResult) -> void:
	var finished := false
	for id in quests.open_ids():
		if _quest_met(id, result):
			finished = _complete_quest(id, result) or finished
	var next := current_quest()
	if finished and not next.is_empty() and is_playing():
		result.add_notes(["Next: %s" % next["goal"]])


## Marks a quest done, pays for it and announces it in [param result]'s notes.
func _complete_quest(id: StringName, result: ShellResult) -> bool:
	if not quests.complete(id):
		return false
	var quest := quests.quest(id)
	advance()
	add_score(QUEST_GOLD)
	result.add_notes(["Quest complete: %s (+%d gold)" % [quest["title"], QUEST_GOLD]])
	quest_completed.emit(quest)
	return true


## The rule that decides each quest. [param result] is the line just run.
func _quest_met(id: StringName, result: ShellResult) -> bool:
	var met := false
	match id:
		&"whereami":
			met = result.ran("pwd")
		&"look":
			met = result.ran("ls")
		&"read":
			met = _read_a_scroll(result)
		&"descend":
			met = _visited(CELLAR)
		&"unseen":
			met = _visited(CELLAR) and _room(CELLAR).listed_hidden
		&"loot":
			met = has_used("coins")
		&"vermin":
			met = not procs.is_alive("rat")
		&"brew":
			met = has_used("potion")
		&"word":
			met = shell.sudo_authed or _grep_showed_the_word(result)
		&"count":
			met = has_used("lectern")
		&"seek":
			met = _find_showed_the_sigil(result) or sigil_in_home()
		&"carry":
			met = sigil_in_home()
		&"unseal":
			met = _visited(CRYPT)
		&"unmake":
			met = not procs.is_alive("lich")
	return met


## The room the rules call [param path], wherever it is now; null if the
## dungeon never had one.
func _room(path: String) -> VfsNode:
	return _rooms.get(path) as VfsNode


func _visited(path: String) -> bool:
	var node := _room(path)
	return node != null and node.visited


## The lines [param result] printed to the terminal, as a set. A command's own
## output is only seen if it gets here: `grep Warden tome | wc -l` prints a
## count, and `cat scroll > copy` prints nothing at all.
func _screen(result: ShellResult) -> Dictionary:
	var lines := {}
	for line in result.out.split("\n", false):
		lines[line] = true
	return lines


func _read_a_scroll(result: ShellResult) -> bool:
	var screen := _screen(result)
	for event in result.events:
		var read: bool = event["code"] == 0 and event["cmd"] in ["cat", "head", "tail"]
		# Reading means text came out: `head -n 0 scroll` reads nothing.
		if not read or event.get("help", false) or not _any_on(screen, String(event["out"])):
			continue
		for path: String in event.get("paths", []):
			var node := vfs.lookup(path)
			if node != null and node.kind() == "scroll":
				return true
	return false


func _grep_showed_the_word(result: ShellResult) -> bool:
	if shell.sudo_password.is_empty():
		return false
	var screen := _screen(result)
	for event in result.events:
		if event["cmd"] != "grep":
			continue
		for line in String(event["out"]).split("\n", false):
			if line.contains(shell.sudo_password) and screen.has(line):
				return true
	return false


func _find_showed_the_sigil(result: ShellResult) -> bool:
	var screen := _screen(result)
	for event in result.events:
		if event["cmd"] != "find":
			continue
		for line in String(event["out"]).split("\n", false):
			if not screen.has(line):
				continue
			var node := vfs.lookup(Vfs.normalize(line, event["cwd"]))
			if node != null and node.kind() == "sigil":
				return true
	return false


## True when any non-empty line of [param text] reached the [param screen].
func _any_on(screen: Dictionary, text: String) -> bool:
	for line in text.split("\n", false):
		if screen.has(line):
			return true
	return false


## Losing something the keep cannot be finished without ends the round: the
## shell has no undo, and that is the lesson.
func _check_vitals(result: ShellResult) -> void:
	for kind in _vital_kinds:
		var path := vfs.find_path(func(node: VfsNode) -> bool: return node.kind() == kind)
		if path.is_empty() and is_playing():
			unmade_kind = kind
			result.add_notes(
				[
					(
						(
							"The %s is gone, and the shell has no undo. Without it the keep"
							+ " cannot be finished."
						)
						% kind
					)
				]
			)
			lose(REASON_UNMADE)


func _run_program(node: VfsNode, _path: String, args: PackedStringArray, io: ShellIo) -> void:
	match String(node.meta.get("program", "")):
		"coins":
			_open_chest(node, io)
		"potion":
			_drink_potion(io)
		"lectern":
			_ask_lectern(node, args, io)
		"crown":
			_lift_crown(node, io)
		_:
			io.note("Nothing happens.")


func _open_chest(node: VfsNode, io: ShellIo) -> void:
	if has_used("coins"):
		io.say("The chest is empty. You already took what was in it.")
		return
	var gold := int(node.meta.get("gold", "0"))
	_used["coins"] = true
	add_score(gold)
	io.say("The lid creaks open. Inside: %d gold pieces. They are yours now." % gold)


func _drink_potion(io: ShellIo) -> void:
	if has_used("potion"):
		io.say("The flask is empty.")
		return
	_used["potion"] = true
	var before := max_hp
	max_hp += POTION_BONUS
	hp = max_hp
	health_changed.emit(hp, max_hp)
	io.say(
		(
			(
				"You drink it in one go. It tastes of iron and thunder.\n"
				+ "Your wounds close, and where you could take %d blows you can now take %d."
			)
			% [before, max_hp]
		)
	)


func _ask_lectern(node: VfsNode, args: PackedStringArray, io: ShellIo) -> void:
	var stacks := _room(STACKS)
	if has_used("lectern"):
		io.say("The lectern is silent. The stacks stand open.")
	elif args.is_empty():
		io.say(
			(
				'The lectern speaks: "How many different wardens have held this keep?\n'
				+ 'The roster names them, though it repeats itself. Tell me the number."\n\n'
				+ "  ./lectern NUMBER\n\n"
				+ "Sorting brings equal lines together, uniq keeps one of each, and\n"
				+ "wc -l counts lines. A pipe | joins them:\n\n"
				+ "  sort roster | uniq | wc -l"
			)
		)
	elif not args[0].is_valid_int():
		io.fail("The lectern wants a number.")
	elif Shell.to_number(args[0]) != lectern_answer():
		io.fail('"%s?" The lectern stays cold.' % args[0])
		io.note("Count each name once: sort roster | uniq | wc -l")
	else:
		_used["lectern"] = true
		var gold := int(node.meta.get("gold", "0"))
		add_score(gold)
		if stacks != null:
			stacks.mode = VfsNode.MODE_DIR
			vfs.touch()
		io.say(
			(
				(
					'"%s." The lectern warms under your hand, and the bars across the\n'
					+ "stacks slide back. A drawer springs open: %d gold.\n\n"
					+ "  cd stacks"
				)
				% [args[0], gold]
			)
		)


func _lift_crown(node: VfsNode, io: ShellIo) -> void:
	if procs.is_alive("lich"):
		io.fail(
			(
				"The lich's hand closes over the crown before yours does."
				+ " It will not be taken while the Warden lives."
			)
		)
	elif not sigil_in_home():
		io.fail(
			(
				"The crown burns cold in your grip and will not lift. It answers only to"
				+ " one who keeps the Warden's sigil in their home."
			)
		)
	elif is_playing():
		var news := ShellResult.new()
		# Winning ends the round, and nothing is paid or counted after that: so
		# settle what the same line already earned (`kill -9 666 ; ./crown`).
		_pay_bounties(news)
		_check_quests(news)
		_complete_quest(&"crown", news)
		add_score(int(node.meta.get("gold", "0")))
		io.say(
			(
				"You lift the crown. It is lighter than it looks, and the keep, room by\n"
				+ "room, goes quiet around you. Every door here opens to you now.\n\n"
				+ "You came in knowing nothing and you leave knowing the shell."
			)
		)
		io.notes.append_array(news.notes.split("\n", false))
		win()
	else:
		io.say("The crown is already yours.")
