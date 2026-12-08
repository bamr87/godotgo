class_name SectorDef
extends RefCounted
## One sector, parsed from text into plain data.
##
## A sector file is a short header followed by two grids of the same size, both
## read through the framework's [TextGrid]:
##
## [codeblock]
## name: Relay Yard
## time: 70
##
## [height]
## 11122
## 1..22
##
## [entities]
## S...o
## ....G
## [/codeblock]
##
## The [code][height][/code] grid is the ground: one character per cell, a
## height level from [code]0[/code] to [code]9[/code] then [code]a[/code] to
## [code]z[/code], or a dot for open void. The [code][entities][/code] grid is
## what stands on it. A sector is therefore a diffable picture, and everything a
## rule needs to know about it is here with no node in sight, which is what lets
## [SectorValidator] prove a sector can be finished without running it.

## Metres across one grid cell.
const CELL := 2.0
## Metres per height level.
const STEP := 1.0
## Height of a cell with no ground under it.
const VOID := -1
## Height characters in order: index is the level.
const HEIGHT_SYMBOLS := "0123456789abcdefghijklmnopqrstuvwxyz"

const SYMBOL_NONE := "."
const SYMBOL_SPAWN := "S"
const SYMBOL_GATE := "G"
const SYMBOL_ORB := "o"
const SYMBOL_CHECKPOINT := "C"
const SYMBOL_PAD := "J"
const SYMBOL_BIG_PAD := "K"
const SYMBOL_TURRET := "T"
const SYMBOL_SPINNER := "X"
const SYMBOL_SHOCK := "z"
## Boost strip symbols and the grid direction each one pushes. North is up the
## page, which is -Z in the world.
const BOOST_SYMBOLS: Dictionary[String, Vector2i] = {
	"^": Vector2i(0, -1),
	"v": Vector2i(0, 1),
	"<": Vector2i(-1, 0),
	">": Vector2i(1, 0),
}
## A moving platform is written as the same digit at both ends of its run.
const MOVER_SYMBOLS := "123456789"
## How much higher a big pad throws than [member pad_height].
const BIG_PAD_FACTOR := 1.6
## Compass words accepted by the [code]facing:[/code] header.
const FACINGS: Dictionary[String, Vector2i] = {
	"north": Vector2i(0, -1),
	"south": Vector2i(0, 1),
	"west": Vector2i(-1, 0),
	"east": Vector2i(1, 0),
}

## Shown on the HUD and in the sector list.
var name := "Sector"
## One line of briefing shown as the round opens.
var intro := ""
## Seconds on the clock.
var time_limit := 60.0
## Seconds that must be left at the gate for a gold medal.
var gold := 30.0
## Seconds that must be left at the gate for a silver medal.
var silver := 15.0
## Grid direction the player looks at the start.
var facing := Vector2i(0, -1)
## World height of the hazard before the escape begins.
var hazard_start := -6.0
## Metres per second the hazard climbs during the escape.
var hazard_speed := 0.5
## Seconds between the last orb and the hazard starting to climb.
var hazard_delay := 2.0
## Metres a jump pad throws the player above its own surface.
var pad_height := 5.0
## Cells across.
var width := 0
## Cells deep.
var depth := 0
## Height level of every cell, row by row, [constant VOID] where there is none.
var heights := PackedInt32Array()
## Where the player starts. (-1, -1) when the file has none.
var spawn := Vector2i(-1, -1)
## Where the exit gate stands.
var gate := Vector2i(-1, -1)
var orbs: Array[Vector2i] = []
var checkpoints: Array[Vector2i] = []
var pads: Array[Vector2i] = []
var big_pads: Array[Vector2i] = []
var turrets: Array[Vector2i] = []
var spinners: Array[Vector2i] = []
var shock_panels: Array[Vector2i] = []
## Boost strips: cell to the grid direction it pushes.
var boosts: Dictionary[Vector2i, Vector2i] = {}
## Moving platforms, each [code]{"id": String, "from": Vector2i, "to": Vector2i}[/code].
## The platform is the floor at both ends; neither cell has a column under it.
var movers: Array[Dictionary] = []
## Everything wrong with the file, in the order it was found. Empty means the
## sector is well formed; whether it can be [i]finished[/i] is the validator's job.
var errors := PackedStringArray()

var _mover_cells: Dictionary[Vector2i, bool] = {}


## Parses sector text. Always returns a def; check [method is_valid].
static func parse(text: String) -> SectorDef:
	var def := SectorDef.new()
	var sections := _split_sections(text)
	def._read_header(sections.get("", ""))
	if not sections.has("height"):
		def.errors.append("no [height] section")
		return def
	if not sections.has("entities"):
		def.errors.append("no [entities] section")
		return def
	var ground := TextGrid.parse(sections["height"])
	var things := TextGrid.parse(sections["entities"])
	if ground.width == 0 or ground.height == 0:
		def.errors.append("the [height] grid is empty")
		return def
	if things.width > ground.width or things.height > ground.height:
		def.errors.append(
			(
				"[entities] is %dx%d but [height] is only %dx%d"
				% [things.width, things.height, ground.width, ground.height]
			)
		)
		return def
	def._read_heights(ground)
	def._read_entities(things)
	def._check_structure()
	return def


## Parses a [code]res://[/code] sector file. A missing file gives a def whose
## [member errors] say so.
static func from_file(path: String) -> SectorDef:
	if not FileAccess.file_exists(path):
		var missing := SectorDef.new()
		missing.errors.append("no such sector file %s" % path)
		return missing
	return parse(FileAccess.get_file_as_string(path))


## The character for a height level, for writing a sector back out.
static func height_symbol(level: int) -> String:
	if level < 0 or level >= HEIGHT_SYMBOLS.length():
		return SYMBOL_NONE
	return HEIGHT_SYMBOLS[level]


## True when the file parsed with nothing wrong.
func is_valid() -> bool:
	return errors.is_empty()


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < width and cell.y < depth


## Height level at [param cell], or [constant VOID] outside the grid.
func level_at(cell: Vector2i) -> int:
	if not in_bounds(cell):
		return VOID
	return heights[cell.y * width + cell.x]


## True where a solid column stands: ground that is not a platform's end.
func is_ground(cell: Vector2i) -> bool:
	return level_at(cell) != VOID and not _mover_cells.has(cell)


## True where a moving platform starts or ends its run.
func is_mover_end(cell: Vector2i) -> bool:
	return _mover_cells.has(cell)


## True where a player can stand: ground, or a platform's end.
func is_standable(cell: Vector2i) -> bool:
	return level_at(cell) != VOID


## World height of the surface at [param cell].
func top_y(cell: Vector2i) -> float:
	return float(level_at(cell)) * STEP


## World position of the middle of [param cell]'s surface.
func cell_center(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL, top_y(cell), (cell.y + 0.5) * CELL)


## The grid cell under a world position.
func cell_at(world: Vector3) -> Vector2i:
	return Vector2i(floori(world.x / CELL), floori(world.z / CELL))


## World size of the whole grid on X and Z.
func world_size() -> Vector2:
	return Vector2(width * CELL, depth * CELL)


## Metres a pad at [param cell] throws: [member pad_height], or more for a big one.
func pad_height_at(cell: Vector2i) -> float:
	if big_pads.has(cell):
		return pad_height * BIG_PAD_FACTOR
	if pads.has(cell):
		return pad_height
	return 0.0


## The ground merged into as few boxes as possible: each entry is
## [code]{"rect": Rect2i, "level": int}[/code], a rectangle of cells that share
## a height. A sector of four hundred cells becomes a few dozen bodies, and a
## flat area gets one outlined top instead of a grid of seams.
func slabs() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var taken: Dictionary[Vector2i, bool] = {}
	for z in depth:
		for x in width:
			var origin := Vector2i(x, z)
			if taken.has(origin) or not is_ground(origin):
				continue
			var level := level_at(origin)
			var span := 1
			while _joins(Vector2i(x + span, z), level, taken):
				span += 1
			var rows := 1
			while _row_joins(x, z + rows, span, level, taken):
				rows += 1
			for dz in rows:
				for dx in span:
					taken[Vector2i(x + dx, z + dz)] = true
			result.append({"rect": Rect2i(x, z, span, rows), "level": level})
	return result


## The sector as text again: the two grids, without the header. Tests use it to
## assert on a whole sector as a picture.
func to_text() -> String:
	var ground := PackedStringArray()
	var things := PackedStringArray()
	for z in depth:
		var ground_row := ""
		var thing_row := ""
		for x in width:
			var cell := Vector2i(x, z)
			ground_row += height_symbol(level_at(cell))
			thing_row += symbol_at(cell)
		ground.append(ground_row)
		things.append(thing_row)
	return "[height]\n%s\n\n[entities]\n%s" % ["\n".join(ground), "\n".join(things)]


## The entity character standing on [param cell], [constant SYMBOL_NONE] if none.
func symbol_at(cell: Vector2i) -> String:
	var symbol := SYMBOL_NONE
	if cell == spawn:
		symbol = SYMBOL_SPAWN
	elif cell == gate:
		symbol = SYMBOL_GATE
	elif boosts.has(cell):
		symbol = BOOST_SYMBOLS.find_key(boosts[cell])
	elif _mover_cells.has(cell):
		symbol = _mover_id_at(cell)
	else:
		for entry: Array in _symbol_lists():
			if (entry[1] as Array).has(cell):
				symbol = entry[0]
				break
	return symbol


func _symbol_lists() -> Array:
	return [
		[SYMBOL_ORB, orbs],
		[SYMBOL_CHECKPOINT, checkpoints],
		[SYMBOL_PAD, pads],
		[SYMBOL_BIG_PAD, big_pads],
		[SYMBOL_TURRET, turrets],
		[SYMBOL_SPINNER, spinners],
		[SYMBOL_SHOCK, shock_panels],
	]


func _mover_id_at(cell: Vector2i) -> String:
	for mover in movers:
		if mover["from"] == cell or mover["to"] == cell:
			return mover["id"]
	return SYMBOL_NONE


func _joins(cell: Vector2i, level: int, taken: Dictionary[Vector2i, bool]) -> bool:
	return not taken.has(cell) and is_ground(cell) and level_at(cell) == level


func _row_joins(x: int, z: int, span: int, level: int, taken: Dictionary[Vector2i, bool]) -> bool:
	for dx in span:
		if not _joins(Vector2i(x + dx, z), level, taken):
			return false
	return true


static func _split_sections(text: String) -> Dictionary[String, String]:
	var sections: Dictionary[String, String] = {"": ""}
	var current := ""
	for line in text.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.begins_with("[") and trimmed.ends_with("]") and trimmed.length() > 2:
			current = trimmed.substr(1, trimmed.length() - 2).to_lower()
			sections[current] = ""
			continue
		sections[current] += line + "\n"
	return sections


func _read_header(text: String) -> void:
	for line in text.split("\n"):
		var trimmed := line.strip_edges()
		if trimmed.is_empty() or trimmed.begins_with("#"):
			continue
		var colon := trimmed.find(":")
		if colon < 1:
			errors.append("header line is not 'key: value': %s" % trimmed)
			continue
		var key := trimmed.substr(0, colon).strip_edges().to_lower()
		var value := trimmed.substr(colon + 1).strip_edges()
		_apply_header(key, value)


func _apply_header(key: String, value: String) -> void:
	match key:
		"name":
			name = value
		"intro":
			intro = value
		"facing":
			if FACINGS.has(value.to_lower()):
				facing = FACINGS[value.to_lower()]
			else:
				errors.append("facing must be north, south, east or west, not %s" % value)
		"time", "gold", "silver", "hazard_start", "hazard_speed", "hazard_delay", "pad_height":
			if not value.is_valid_float():
				errors.append("%s must be a number, not %s" % [key, value])
				return
			_apply_number(key, value.to_float())
		_:
			errors.append("unknown header key %s" % key)


func _apply_number(key: String, number: float) -> void:
	match key:
		"time":
			time_limit = number
		"gold":
			gold = number
		"silver":
			silver = number
		"hazard_start":
			hazard_start = number
		"hazard_speed":
			hazard_speed = number
		"hazard_delay":
			hazard_delay = number
		"pad_height":
			pad_height = number


func _read_heights(ground: TextGrid) -> void:
	width = ground.width
	depth = ground.height
	heights.resize(width * depth)
	for z in depth:
		for x in width:
			var symbol := ground.cell(x, z)
			var level := VOID
			if symbol != SYMBOL_NONE and symbol != TextGrid.EMPTY:
				level = HEIGHT_SYMBOLS.find(symbol)
				if level < 0:
					errors.append("unknown height %s at %d,%d" % [symbol, x, z])
					level = VOID
			heights[z * width + x] = level


func _read_entities(things: TextGrid) -> void:
	var mover_ends: Dictionary[String, Array] = {}
	for z in things.height:
		for x in things.width:
			var symbol := things.cell(x, z)
			var cell := Vector2i(x, z)
			if symbol == SYMBOL_NONE or symbol == TextGrid.EMPTY:
				continue
			if MOVER_SYMBOLS.contains(symbol):
				if not mover_ends.has(symbol):
					mover_ends[symbol] = []
				mover_ends[symbol].append(cell)
				if level_at(cell) == VOID:
					errors.append("platform %s at %d,%d needs a height under it" % [symbol, x, z])
				continue
			if not _place(symbol, cell):
				errors.append("unknown entity %s at %d,%d" % [symbol, x, z])
			elif level_at(cell) == VOID:
				errors.append("%s at %d,%d has no ground under it" % [symbol, x, z])
	_read_movers(mover_ends)


func _place(symbol: String, cell: Vector2i) -> bool:
	if BOOST_SYMBOLS.has(symbol):
		boosts[cell] = BOOST_SYMBOLS[symbol]
		return true
	match symbol:
		SYMBOL_SPAWN:
			if spawn != Vector2i(-1, -1):
				errors.append("more than one spawn")
			spawn = cell
		SYMBOL_GATE:
			if gate != Vector2i(-1, -1):
				errors.append("more than one gate")
			gate = cell
		SYMBOL_ORB:
			orbs.append(cell)
		SYMBOL_CHECKPOINT:
			checkpoints.append(cell)
		SYMBOL_PAD:
			pads.append(cell)
		SYMBOL_BIG_PAD:
			big_pads.append(cell)
		SYMBOL_TURRET:
			turrets.append(cell)
		SYMBOL_SPINNER:
			spinners.append(cell)
		SYMBOL_SHOCK:
			shock_panels.append(cell)
		_:
			return false
	return true


func _read_movers(mover_ends: Dictionary[String, Array]) -> void:
	var ids := mover_ends.keys()
	ids.sort()
	for id: String in ids:
		var ends: Array = mover_ends[id]
		if ends.size() != 2:
			errors.append("platform %s needs exactly two ends, found %d" % [id, ends.size()])
			continue
		movers.append({"id": id, "from": ends[0], "to": ends[1]})
		_mover_cells[ends[0]] = true
		_mover_cells[ends[1]] = true


func _check_structure() -> void:
	if spawn == Vector2i(-1, -1):
		errors.append("no spawn (%s)" % SYMBOL_SPAWN)
	if gate == Vector2i(-1, -1):
		errors.append("no gate (%s)" % SYMBOL_GATE)
	if orbs.is_empty():
		errors.append("no orbs (%s)" % SYMBOL_ORB)
	if time_limit <= 0.0:
		errors.append("time must be above zero")
	if not (silver > 0.0 and gold > silver and gold < time_limit):
		errors.append("medal times must satisfy 0 < silver < gold < time")
	if hazard_speed <= 0.0:
		errors.append("hazard_speed must be above zero")
	if pad_height <= 0.0:
		errors.append("pad_height must be above zero")
