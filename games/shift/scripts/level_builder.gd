class_name LevelBuilder
extends RefCounted
## Reads Shift's levels out of plain text and writes boards back into it.
##
## Levels are text, not scenes, because that makes them diffable in a review,
## editable in any editor, and assertable in a test without opening Godot. The
## framework's [TextGrid] does the padding and lookup; this class only knows
## what the characters mean, and it is the single place that knowledge lives.
##
## A level file is a few [code]key: value[/code] lines, then a picture:
## [codeblock]
## title: Thin Ice
## par: 9
## solution: RRDLLURRD
##
## #######
## #@.~~*#
## #.$~~.#
## #######
## [/codeblock]
##
## Map symbols:
## [codeblock]
## #  wall                       .  floor
## @  the mover                  &  the mover on a plain target
## $  plain crate                +  plain crate on a plain target
## *  target for any crate
## a b c  coloured crates        A B C  the targets only they satisfy
## ~  ice                        o  pit        ,  pit already filled
## x y z  pressure plates        X Y Z  the gates they open
## ^ v < >  one-way tiles        1 2 3  teleporters, in pairs
## [/codeblock]
## Any other character (a space, most usefully) is solid, so a level may be an
## irregular room padded out to a rectangle.
##
## The picture shows whatever is on top. To start a crate or the mover on a
## special floor, add a second picture after a line reading [code]under:[/code]
## with the floor symbol in the same cell; everything else in it is ignored.

## The map characters. The table in the class description is the reference;
## these are what the code compares against.
const WALL := "#"
const FLOOR := "."
const ICE := "~"
const PIT := "o"
const FILLED_PIT := ","
const TARGET := "*"
const CRATE := "$"
const CRATE_ON_TARGET := "+"
const MOVER := "@"
const MOVER_ON_TARGET := "&"
## Indexed by colour minus one.
const COLOUR_CRATES := "abc"
const COLOUR_TARGETS := "ABC"
const PLATES := "xyz"
const GATES := "XYZ"
## In the order of [constant Puzzle.DIRECTIONS]: up, down, left, right.
const ONE_WAYS := "^v<>"
## Indexed by pair number minus one.
const TELEPORTERS := "123"
## The line that starts the optional second picture.
const UNDER_MARKER := "under:"


## Parses a whole level file: header and board.
static func read(text: String) -> LevelSpec:
	var spec := LevelSpec.new()
	var main: PackedStringArray = []
	var under: PackedStringArray = []
	var in_header := true
	var in_under := false
	for raw in text.replace("\r\n", "\n").split("\n"):
		var line := raw.rstrip(" \t")
		if in_header:
			if line.is_empty() or _read_header(spec, line):
				continue
			in_header = false
		if line.strip_edges() == UNDER_MARKER:
			in_under = true
		elif in_under:
			under.append(line)
		else:
			main.append(line)
	spec.puzzle = _build(TextGrid.parse("\n".join(main)), TextGrid.parse("\n".join(under)))
	return spec


## Reads a level file from disk. A missing file gives an empty, invalid board
## and a warning from [TextGrid], never a crash.
static func from_file(path: String) -> LevelSpec:
	if not FileAccess.file_exists(path):
		push_warning("LevelBuilder: no such level %s" % path)
		return read("")
	return read(FileAccess.get_file_as_string(path))


## Just the board from a picture, for tests and tools that have no header.
static func parse_text(text: String) -> Puzzle:
	return read(text).puzzle


## Draws a board as one picture of whatever is on top in each cell. This is the
## one for assertions: a test reads like the screen. It cannot say what a crate
## is standing on; [method to_level_text] can.
static func to_text(puzzle: Puzzle) -> String:
	var rows: PackedStringArray = []
	for y in puzzle.size.y:
		var row := ""
		for x in puzzle.size.x:
			row += _top_symbol(puzzle, Vector2i(x, y))
		rows.append(row)
	return "\n".join(rows)


## Draws a board so that [method parse_text] rebuilds it exactly: the picture
## from [method to_text], plus an [code]under:[/code] picture when something is
## standing on a floor the first one cannot show.
static func to_level_text(puzzle: Puzzle) -> String:
	var rows: PackedStringArray = []
	var hidden := false
	for y in puzzle.size.y:
		var row := ""
		for x in puzzle.size.x:
			var pos := Vector2i(x, y)
			var floor_symbol := _floor_symbol(puzzle, pos)
			if _top_symbol(puzzle, pos) == floor_symbol or not _hides_floor(puzzle, pos):
				row += FLOOR
			else:
				row += floor_symbol
				hidden = true
		rows.append(row)
	var text := to_text(puzzle)
	if hidden:
		text += "\n\n%s\n%s" % [UNDER_MARKER, "\n".join(rows)]
	return text


## A whole level file for [param spec], header included.
static func write(spec: LevelSpec) -> String:
	var header := "title: %s\npar: %d\nsolution: %s\n\n" % [spec.title, spec.par, spec.solution]
	return header + to_level_text(spec.puzzle) + "\n"


static func _read_header(spec: LevelSpec, line: String) -> bool:
	var colon := line.find(":")
	if colon <= 0:
		return false
	var key := line.substr(0, colon)
	for letter in key:
		if not (letter >= "a" and letter <= "z") and letter != "_":
			return false
	if key + ":" == UNDER_MARKER:
		return false
	var value := line.substr(colon + 1).strip_edges()
	match key:
		"title":
			spec.title = value
		"par":
			spec.par = maxi(int(value), 0)
		"solution":
			spec.solution = value.to_upper()
	return true


static func _build(main: TextGrid, under: TextGrid) -> Puzzle:
	var puzzle := Puzzle.blank(Vector2i(main.width, main.height))
	var found_mover := false
	for y in main.height:
		for x in main.width:
			var pos := Vector2i(x, y)
			var symbol := main.at(pos)
			var colour := COLOUR_CRATES.find(symbol) + 1
			if symbol == MOVER or symbol == MOVER_ON_TARGET:
				_set_floor(puzzle, pos, TARGET if symbol == MOVER_ON_TARGET else under.at(pos))
				if not found_mover:
					puzzle.set_mover(pos)
					found_mover = true
			elif symbol == CRATE or symbol == CRATE_ON_TARGET or colour > 0:
				_set_floor(puzzle, pos, TARGET if symbol == CRATE_ON_TARGET else under.at(pos))
				puzzle.add_crate(pos, colour)
			elif not _set_floor(puzzle, pos, symbol) and symbol != FLOOR:
				puzzle.set_floor(pos, Puzzle.Kind.WALL)
	puzzle.seal()
	return puzzle


# Applies a floor symbol. Returns false, leaving plain floor, for anything that
# is not one; the caller decides whether that means floor or wall.
static func _set_floor(puzzle: Puzzle, pos: Vector2i, symbol: String) -> bool:
	var kind := Puzzle.Kind.FLOOR
	var arg := 0
	if symbol == ICE:
		kind = Puzzle.Kind.ICE
	elif symbol == PIT or symbol == FILLED_PIT:
		kind = Puzzle.Kind.PIT
	elif symbol == TARGET:
		kind = Puzzle.Kind.TARGET
	elif COLOUR_TARGETS.contains(symbol):
		kind = Puzzle.Kind.TARGET
		arg = COLOUR_TARGETS.find(symbol) + 1
	elif PLATES.contains(symbol):
		kind = Puzzle.Kind.PLATE
		arg = PLATES.find(symbol) + 1
	elif GATES.contains(symbol):
		kind = Puzzle.Kind.GATE
		arg = GATES.find(symbol) + 1
	elif ONE_WAYS.contains(symbol):
		kind = Puzzle.Kind.ONE_WAY
		arg = ONE_WAYS.find(symbol)
	elif TELEPORTERS.contains(symbol):
		kind = Puzzle.Kind.TELEPORTER
		arg = TELEPORTERS.find(symbol) + 1
	else:
		return false
	puzzle.set_floor(pos, kind, arg)
	if symbol == FILLED_PIT:
		puzzle.fill_pit(pos)
	return true


static func _top_symbol(puzzle: Puzzle, pos: Vector2i) -> String:
	var plain_target := puzzle.is_target(pos) and puzzle.arg_at(pos) == 0
	if puzzle.player == pos:
		return MOVER_ON_TARGET if plain_target else MOVER
	var colour := puzzle.crate_colour(pos)
	if colour == 0:
		return CRATE_ON_TARGET if plain_target else CRATE
	if colour > 0:
		return COLOUR_CRATES[colour - 1]
	return _floor_symbol(puzzle, pos)


static func _floor_symbol(puzzle: Puzzle, pos: Vector2i) -> String:
	var arg := puzzle.arg_at(pos)
	match puzzle.kind_at(pos):
		Puzzle.Kind.WALL:
			return WALL
		Puzzle.Kind.ICE:
			return ICE
		Puzzle.Kind.PIT:
			return FILLED_PIT if puzzle.is_filled_pit(pos) else PIT
		Puzzle.Kind.TARGET:
			return TARGET if arg == 0 else COLOUR_TARGETS[arg - 1]
		Puzzle.Kind.PLATE:
			return PLATES[arg - 1]
		Puzzle.Kind.GATE:
			return GATES[arg - 1]
		Puzzle.Kind.ONE_WAY:
			return ONE_WAYS[arg]
		Puzzle.Kind.TELEPORTER:
			return TELEPORTERS[arg - 1]
	return FLOOR


# True when the symbol to_text() draws for `pos` does not also say what the
# floor there is: something is standing on a floor that is not plain, other
# than the two cases the picture has a combined symbol for.
static func _hides_floor(puzzle: Puzzle, pos: Vector2i) -> bool:
	if puzzle.kind_at(pos) == Puzzle.Kind.FLOOR:
		return false
	var top := _top_symbol(puzzle, pos)
	return top != CRATE_ON_TARGET and top != MOVER_ON_TARGET
