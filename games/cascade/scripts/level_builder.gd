class_name LevelBuilder
extends RefCounted
## Builds Cascade's boards, whether they were typed into a text file or grown
## from a seed, renders one back into the same characters, and holds the Journey
## level table: what each level asks for, in how many moves, for how many stars.
##
## Both kinds of level end up as the same [Board], which is the point: an
## authored board is a picture a person shaped, a generated one is a handful of
## numbers, and nothing downstream can tell the difference. Authored levels
## teach a rule; generated ones supply boards nobody has memorised.
##
## Map symbols:
## [codeblock]
## .        empty
## a to e   a plain tile of that colour
## A to E   the same tile frozen in ice
## 1 to 5   a bomb of colour a to e
## v to z   a line clearer of colour a to e
## *        a prism
## #        a stone
## [/codeblock]
## Anything else reads as empty, so a ragged file is padded rather than rejected.

## One character per colour; a colour's index is its position in this string.
const COLOUR_SYMBOLS := "abcde"
## The same colours frozen in ice.
const ICE_SYMBOLS := "ABCDE"
## A bomb of each colour.
const BOMB_SYMBOLS := "12345"
## A line clearer of each colour.
const LINE_SYMBOLS := "vwxyz"
## A prism.
const PRISM_SYMBOL := "*"
## A stone.
const STONE_SYMBOL := "#"
## The character for a cell with nothing in it.
const EMPTY_SYMBOL := "."
## Where the authored level files live.
const LEVEL_DIR := "res://levels"
## The largest board the view lays out without shrinking its tiles.
const MAX_SIZE := Vector2i(12, 10)
## Every Journey level in play order. A level either names a [code]file[/code]
## under [constant LEVEL_DIR] or carries the [code]width[/code],
## [code]height[/code], [code]colours[/code] and [code]seed[/code] (and
## optionally the [code]extras[/code]) that [method Board.generate] needs.
## Every level also has an [code]objective[/code] for
## [method Objective.from_dict], a [code]moves[/code] budget, the two score
## thresholds for its second and third [code]stars[/code], and a [code]tip[/code]
## shown when it opens.
##
## Adding a level means adding an entry here, running
## [code]tools/solve_levels.gd[/code] to record a solution and suggest the star
## thresholds, and the tests immediately hold it to the same standard as the
## rest: it loads, it opens with a legal pop, and its recorded solution earns
## three stars inside the move budget.
const LEVELS: Array[Dictionary] = [
	{
		"id": "first_drop",
		"name": "First Drop",
		"file": "first_drop",
		"objective": {"type": "clear", "ratio": 0.7},
		"moves": 12,
		"stars": [620, 1180],
		"tip": "Pop groups of two or more touching tiles. A bigger group pays far more.",
	},
	{
		"id": "fat_stacks",
		"name": "Fat Stacks",
		"file": "fat_stacks",
		"objective": {"type": "score", "target": 500},
		"moves": 10,
		"stars": [610, 1150],
		"tip": "A group of 5 leaves a BOMB behind. Pop it with its colour to blast around it.",
	},
	{
		"id": "short_fuse",
		"name": "Short Fuse",
		"file": "short_fuse",
		"objective": {"type": "score", "target": 400},
		"moves": 8,
		"stars": [830, 1570],
		"tip": "A blast sets off any special it catches. Every link in a chain pays more.",
	},
	{
		"id": "quarry",
		"name": "Quarry",
		"file": "quarry",
		"objective": {"type": "stones"},
		"moves": 12,
		"stars": [550, 1040],
		"tip": "Stone never matches. Pop a group beside it, or catch it in a blast.",
	},
	{
		"id": "crossfire",
		"name": "Crossfire",
		"file": "crossfire",
		"objective": {"type": "score", "target": 600},
		"moves": 10,
		"stars": [960, 1830],
		"tip": "A group of 7 leaves a LINE clearer: its whole row and column go.",
	},
	{
		"id": "gold_rush",
		"name": "Gold Rush",
		"file": "gold_rush",
		"objective": {"type": "collect", "colour": 3, "target": 16},
		"moves": 13,
		"stars": [210, 400],
		"tip": "Only gold counts here. Use the other colours to bring gold together.",
	},
	{
		"id": "thaw",
		"name": "Thaw",
		"file": "thaw",
		"objective": {"type": "clear", "ratio": 0.75},
		"moves": 14,
		"stars": [520, 990],
		"tip": "Ice locks a tile. A pop beside it, or a blast, frees it; then it plays as usual.",
	},
	{
		"id": "white_light",
		"name": "White Light",
		"file": "white_light",
		"objective": {"type": "score", "target": 350},
		"moves": 10,
		"stars": [620, 1180],
		"tip": "A group of 9 leaves a PRISM. It takes every tile of the commonest colour.",
	},
	{
		"id": "scatter",
		"name": "Scatter",
		"width": 10,
		"height": 8,
		"colours": 4,
		"seed": 20260911,
		"objective": {"type": "score", "target": 450},
		"moves": 16,
		"stars": [650, 1220],
		"tip": "No help this time. Grow a group before you spend it.",
	},
	{
		"id": "bedrock",
		"name": "Bedrock",
		"width": 10,
		"height": 8,
		"colours": 4,
		"seed": 20260913,
		"extras": {"stones": 10},
		"objective": {"type": "stones"},
		"moves": 16,
		"stars": [390, 730],
		"tip": "Ten stones, sixteen moves. Blasts reach the ones a pop cannot.",
	},
	{
		"id": "chain_gang",
		"name": "Chain Gang",
		"file": "chain_gang",
		"objective": {"type": "score", "target": 900},
		"moves": 6,
		"stars": [1040, 1370],
		"tip": "Six moves. Find the pop that sets everything else off.",
	},
	{
		"id": "cold_snap",
		"name": "Cold Snap",
		"width": 10,
		"height": 9,
		"colours": 4,
		"seed": 20260923,
		"extras": {"stones": 4, "iced": 12},
		"objective": {"type": "collect", "colour": 1, "target": 20},
		"moves": 16,
		"stars": [750, 1420],
		"tip": "Collect blue. Much of it is under ice.",
	},
	{
		"id": "tall_order",
		"name": "Tall Order",
		"width": 6,
		"height": 10,
		"colours": 4,
		"seed": 20260933,
		"objective": {"type": "clear", "ratio": 0.9},
		"moves": 14,
		"stars": [690, 1310],
		"tip": "Nine tenths of the board has to go. Leave yourself pairs for the end.",
	},
	{
		"id": "clean_sweep",
		"name": "Clean Sweep",
		"file": "clean_sweep",
		"objective": {"type": "clear_all"},
		"moves": 12,
		"stars": [440, 840],
		"tip": "Leave nothing. The order matters more than the size.",
	},
	{
		"id": "five_alive",
		"name": "Five Alive",
		"width": 12,
		"height": 9,
		"colours": 5,
		"seed": 20260912,
		"extras": {"bombs": 3, "lines": 2, "prisms": 1},
		"objective": {"type": "score", "target": 1100},
		"moves": 20,
		"stars": [1350, 2550],
		"tip": "Five colours make small groups. Specials are how you get paid.",
	},
	{
		"id": "gauntlet",
		"name": "Gauntlet",
		"width": 12,
		"height": 10,
		"colours": 5,
		"seed": 20260932,
		"extras": {"stones": 12, "iced": 10, "bombs": 4, "lines": 2},
		"objective": {"type": "stones"},
		"moves": 22,
		"stars": [1010, 1900],
		"tip": "Everything at once. Good luck.",
	},
]


## How many levels ship with the game.
static func level_count() -> int:
	return LEVELS.size()


## The record for a 1-based level number. Out-of-range numbers clamp, so a
## corrupt save can never ask for a level that is not there.
static func level_at(number: int) -> Dictionary:
	return LEVELS[clampi(number - 1, 0, LEVELS.size() - 1)]


## The save-file key for a level.
static func level_id(number: int) -> String:
	return str(level_at(number)["id"])


static func level_name(number: int) -> String:
	return str(level_at(number)["name"])


## The line of advice shown when the level opens.
static func level_tip(number: int) -> String:
	return str(level_at(number).get("tip", ""))


## True when the level is grown from a seed rather than read from a file.
static func is_generated(number: int) -> bool:
	return not level_at(number).has("file")


## The file a level is read from, or an empty string for a generated one.
static func level_path(number: int) -> String:
	var level := level_at(number)
	if not level.has("file"):
		return ""
	return "%s/%s.txt" % [LEVEL_DIR, level["file"]]


## The board for a 1-based level number, from whichever source it declares.
static func load_level(number: int) -> Board:
	if not is_generated(number):
		return from_file(level_path(number))
	var level := level_at(number)
	var extent := Vector2i(int(level["width"]), int(level["height"]))
	var extras: Dictionary = level.get("extras", {})
	return Board.generate(extent, int(level["colours"]), Rng.new(int(level["seed"])), extras)


## What the level asks for, sized for [param board], which should be the board
## [method load_level] returned for the same number.
static func objective_for(number: int, board: Board) -> Objective:
	var data: Dictionary = level_at(number).get("objective", {})
	return Objective.from_dict(data, board)


## How many pops the level allows. 0 means as many as the board will give.
static func moves_for(number: int) -> int:
	return maxi(int(level_at(number).get("moves", 0)), 0)


## The scores that earn the second and third star, in that order.
static func star_scores(number: int) -> PackedInt32Array:
	var stars: Array = level_at(number).get("stars", [0, 0])
	var two := int(stars[0]) if stars.size() > 0 else 0
	var three := int(stars[1]) if stars.size() > 1 else two
	return PackedInt32Array([two, maxi(three, two)])


static func from_file(path: String) -> Board:
	return parse(TextGrid.from_file(path))


## Parses a board out of inline text. The shortest way to write a board in a
## test, and the same code path the shipped files take.
static func from_text(text: String) -> Board:
	return parse(TextGrid.parse(text))


## Turns a parsed [TextGrid] into a [Board], then settles it.
##
## The settle is not cosmetic. A file may be typed with tiles floating over gaps,
## and the rules only ever describe a packed board; settling on load means the
## first frame already shows where everything rests, and a hand-written level
## cannot smuggle in a state [method Board.pop] would never produce.
static func parse(grid: TextGrid) -> Board:
	var cells := PackedInt32Array()
	for y in grid.height:
		for x in grid.width:
			cells.append(value_for(grid.cell(x, y)))
	var board := Board.create(Vector2i(grid.width, grid.height), cells)
	board.settle()
	return board


## The cell value a map character means, or [constant Board.EMPTY].
static func value_for(symbol: String) -> int:
	if symbol == STONE_SYMBOL:
		return Board.STONE
	if symbol == PRISM_SYMBOL:
		return Board.PRISM
	var index := COLOUR_SYMBOLS.find(symbol)
	if index >= 0:
		return index
	index = ICE_SYMBOLS.find(symbol)
	if index >= 0:
		return Board.make(Board.Kind.ICE, index)
	index = BOMB_SYMBOLS.find(symbol)
	if index >= 0:
		return Board.make(Board.Kind.BOMB, index)
	index = LINE_SYMBOLS.find(symbol)
	if index >= 0:
		return Board.make(Board.Kind.LINE, index)
	return Board.EMPTY


## The map character for a cell value, or [constant EMPTY_SYMBOL] for an empty
## cell and for anything this game has no tile for.
static func symbol_for(value: int) -> String:
	var colour := Board.colour_of(value)
	var symbols := ""
	match Board.kind_of(value):
		Board.Kind.STONE:
			return STONE_SYMBOL
		Board.Kind.PRISM:
			return PRISM_SYMBOL
		Board.Kind.TILE:
			symbols = COLOUR_SYMBOLS
		Board.Kind.ICE:
			symbols = ICE_SYMBOLS
		Board.Kind.BOMB:
			symbols = BOMB_SYMBOLS
		Board.Kind.LINE:
			symbols = LINE_SYMBOLS
	if colour < 0 or colour >= symbols.length():
		return EMPTY_SYMBOL
	return symbols[colour]


## Renders a board back into the same characters it was read from. Round-tripping
## a level file through [method parse] and this is the cheapest proof that the
## symbol table is complete, and it lets a test assert a whole board as a picture
## rather than as a list of cells.
static func to_text(board: Board) -> String:
	var rows: PackedStringArray = []
	for y in board.size.y:
		var row := ""
		for x in board.size.x:
			row += symbol_for(board.value_at(Vector2i(x, y)))
		rows.append(row)
	return "\n".join(rows)
