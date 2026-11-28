class_name DungeonLoader
extends RefCounted
## Builds the keep from its manifest: a text file of [code]@dir[/code],
## [code]@file[/code] and [code]@proc[/code] directives, documented at the top
## of [code]dungeon/keep.txt[/code].
##
## The dungeon is data, so it diffs cleanly, can be edited anywhere, and a test
## can assert on it (and play it to the end) without opening a scene.

## The shipped dungeon.
const DEFAULT_PATH := "res://dungeon/keep.txt"

## Attributes that shape the node itself rather than being kept as game data.
const _STRUCTURAL: PackedStringArray = ["mode", "owner", "filler", "seed"]

const _WHO: PackedStringArray = [
	"the miller of Low Fen",
	"a company of tinkers",
	"the abbot's cook",
	"three brothers from Harrow",
	"the ferryman",
	"a pedlar of salt",
	"the reeve",
	"the chandler's widow",
	"a troupe of players",
	"the night watch",
	"the cooper and his apprentice",
	"a shepherd from the high pasture",
]
const _DID: PackedStringArray = [
	"delivered",
	"counted",
	"mislaid",
	"mended",
	"bartered away",
	"set aside",
	"inspected",
	"carried up",
	"sent back",
	"weighed",
]
const _WHAT: PackedStringArray = [
	"nine sacks of barley",
	"a cart of roof slates",
	"two casks of lamp oil",
	"the east well's rope",
	"forty tallow candles",
	"a brace of geese",
	"the bell without its clapper",
	"six bolts of grey wool",
	"a measure of seed barley",
	"the lesser gate's hinge",
	"a barrel of salted eels",
	"eleven loaves, one of them stale",
]
const _HOW: PackedStringArray = [
	"and was paid in copper.",
	"and nothing more was said of it.",
	"before the first frost.",
	"to the steward's displeasure.",
	"as custom required.",
	"though the roads were poor.",
	"and the matter was closed.",
	"by order of the chamberlain.",
	"and the barley was none the worse.",
	"which surprised everyone.",
]


## Loads the manifest at [param path]. See [method parse] for the result.
static func load_file(path := DEFAULT_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		var dungeon := parse("")
		dungeon["errors"].append("cannot read %s" % path)
		return dungeon
	return parse(FileAccess.get_file_as_string(path))


## Builds a dungeon from manifest text. Returns
## [code]{"vfs": Vfs, "procs": ProcTable, "meta": Dictionary, "errors": PackedStringArray}[/code];
## a manifest with mistakes still loads as far as it can and lists them in
## [code]errors[/code].
static func parse(text: String) -> Dictionary:
	var errors := PackedStringArray()
	var dungeon := {"vfs": Vfs.new(), "procs": ProcTable.new(), "meta": {}, "errors": errors}
	var lines := text.replace("\r", "").split("\n")
	var index := 0
	while index < lines.size():
		var line := lines[index]
		index += 1
		if not line.begins_with("@"):
			if not (line.strip_edges().is_empty() or line.begins_with("#")):
				errors.append("line %d: text outside a file: %s" % [index, line])
			continue
		var words := _words(line)
		var problem := ""
		match words[0]:
			"@meta":
				dungeon["meta"].merge(_attributes(words, 1), true)
			"@dir":
				problem = _add_dir(dungeon["vfs"], words)
			"@proc":
				problem = _add_proc(dungeon["procs"], words)
			"@file":
				var body := PackedStringArray()
				while index < lines.size() and lines[index] != "@end":
					body.append(lines[index])
					index += 1
				problem = "@file without @end" if index >= lines.size() else ""
				index += 1
				if problem.is_empty():
					problem = _add_file(dungeon["vfs"], words, body)
			_:
				problem = "unknown directive %s" % words[0]
		if not problem.is_empty():
			errors.append("line %d: %s" % [index, problem])
	errors.append_array(_check(dungeon))
	return dungeon


## Rebuilds a dungeon from the engine-neutral data [PortKit] exports: the tree
## already expanded, with no manifest to parse and no generator to seed. The
## result has the same shape as [method parse]. This is the loader a port
## writes first, and the proof that the exported data is the whole dungeon.
static func from_data(data: Dictionary) -> Dictionary:
	var errors := PackedStringArray()
	var vfs := Vfs.new()
	var procs := ProcTable.new()
	var meta: Dictionary = data.get("meta", {})
	if data.has("root"):
		_fill_node(vfs.root, data["root"])
	else:
		errors.append("no root in the dungeon data")
	for entry: Dictionary in data.get("procs", []):
		procs.spawn(
			entry["name"],
			entry["cwd"],
			entry["owner"],
			int(entry["pid"]),
			bool(entry["stubborn"]),
			entry["meta"]
		)
	var dungeon := {"vfs": vfs, "procs": procs, "meta": meta, "errors": errors}
	errors.append_array(_check(dungeon))
	return dungeon


## [param count] lines of dull chronicle, the same for the same [param rng] seed.
static func chronicle(count: int, rng: Rng) -> PackedStringArray:
	var lines := PackedStringArray()
	for index in count:
		var who: String = rng.pick(Array(_WHO))
		(
			lines
			. append(
				(
					"Entry %d. %s %s %s %s"
					% [
						index + 1,
						who.substr(0, 1).to_upper() + who.substr(1),
						rng.pick(Array(_DID)),
						rng.pick(Array(_WHAT)),
						rng.pick(Array(_HOW)),
					]
				)
			)
		)
	return lines


## [param body] scattered, in order, through [param count] lines of chronicle.
## Nothing lands in the first or last fifth, where head and tail would show it.
static func with_filler(body: PackedStringArray, count: int, seed_value: int) -> PackedStringArray:
	var rng := Rng.new(seed_value)
	var filler := chronicle(count, rng)
	var positions: Array[int] = []
	@warning_ignore("integer_division")
	var margin := count / 5
	for index in body.size():
		positions.append(rng.randi_range(margin, maxi(count - margin - 1, margin)))
	positions.sort()
	var lines := PackedStringArray()
	var next := 0
	for index in filler.size():
		while next < body.size() and positions[next] == index:
			lines.append(body[next])
			next += 1
		lines.append(filler[index])
	while next < body.size():
		lines.append(body[next])
		next += 1
	return lines


static func _fill_node(node: VfsNode, data: Dictionary) -> void:
	node.mode = int(data["mode"])
	node.owner = data["owner"]
	node.meta = (data["meta"] as Dictionary).duplicate()
	node.content = String(data.get("content", ""))
	for entry: Dictionary in data.get("children", []):
		var child := VfsNode.new()
		child.name = entry["name"]
		child.is_dir = bool(entry["dir"])
		_fill_node(child, entry)
		node.children[child.name] = child


static func _words(line: String) -> PackedStringArray:
	var words := PackedStringArray()
	for token: Dictionary in ShellLexer.tokenize(line)["tokens"]:
		words.append(token["text"])
	return words


static func _attributes(words: PackedStringArray, from: int) -> Dictionary:
	var attributes := {}
	for index in range(from, words.size()):
		var cut := words[index].find("=")
		if cut > 0:
			attributes[words[index].substr(0, cut)] = words[index].substr(cut + 1)
		else:
			attributes[words[index]] = "1"
	return attributes


## Applies owner, mode and the game attributes to [param node]. Returns a
## complaint, or an empty string.
static func _apply(node: VfsNode, attributes: Dictionary) -> String:
	var problem := ""
	node.owner = String(attributes.get("owner", node.owner))
	if attributes.has("mode"):
		var mode := ShellFiles.parse_mode(String(attributes["mode"]), 0)
		if mode < 0 or not String(attributes["mode"]).is_valid_int():
			problem = "bad mode %s" % attributes["mode"]
		else:
			node.mode = mode
	for key: String in attributes:
		if not key in _STRUCTURAL:
			node.meta[key] = attributes[key]
	return problem


static func _add_dir(vfs: Vfs, words: PackedStringArray) -> String:
	if words.size() < 2 or not words[1].begins_with("/"):
		return "@dir needs an absolute path"
	var node := vfs.make_dir(words[1])
	if node == null:
		return "%s runs through a file" % words[1]
	return _apply(node, _attributes(words, 2))


static func _add_file(vfs: Vfs, words: PackedStringArray, body: PackedStringArray) -> String:
	if words.size() < 2 or not words[1].begins_with("/"):
		return "@file needs an absolute path"
	var attributes := _attributes(words, 2)
	var lines := body
	if attributes.has("filler"):
		lines = with_filler(body, int(attributes["filler"]), int(attributes.get("seed", "1")))
	var node := vfs.write(words[1], "\n".join(lines))
	if node == null:
		return "%s cannot be a file" % words[1]
	return _apply(node, attributes)


static func _add_proc(procs: ProcTable, words: PackedStringArray) -> String:
	var attributes := _attributes(words, 2)
	if words.size() < 2 or not attributes.has("name"):
		return "@proc needs a directory and name="
	var meta := {}
	for key: String in attributes:
		if not key in ["name", "pid", "owner", "stubborn"]:
			meta[key] = attributes[key]
	procs.spawn(
		attributes["name"],
		words[1],
		String(attributes.get("owner", "root")),
		int(attributes.get("pid", "0")),
		attributes.get("stubborn", "0") == "1",
		meta
	)
	return ""


## Problems only visible once everything is loaded.
static func _check(dungeon: Dictionary) -> PackedStringArray:
	var problems := PackedStringArray()
	var vfs: Vfs = dungeon["vfs"]
	var procs: ProcTable = dungeon["procs"]
	var meta: Dictionary = dungeon["meta"]
	for key: String in ["start", "home"]:
		var node := vfs.lookup(String(meta.get(key, "")))
		if meta.has(key) and (node == null or not node.is_dir):
			problems.append("@meta %s=%s is not a directory" % [key, meta[key]])
	for proc in procs.living():
		var room := vfs.lookup(proc["cwd"])
		if room == null or not room.is_dir:
			problems.append("@proc %s stalks %s, which is not a room" % [proc["name"], proc["cwd"]])
	return problems
