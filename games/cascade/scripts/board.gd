class_name Board
extends RefCounted
## The complete rules of a Cascade board: what sits in each cell, what a pop
## takes with it, which specials go off, and where the survivors land.
##
## Nodes, scenes and input are deliberately absent. [BoardView] draws a board and
## [LevelBuilder] builds one from a text file or from a seed; neither is allowed
## to own a rule, so every rule in this game can be asserted headlessly against a
## few lines of ASCII.
##
## [codeblock]
## var board := LevelBuilder.from_text("aab\naab")
## var result := board.pop(Vector2i(0, 0))   # the four a's go, b drops and slides
## result.score                              # 12
## [/codeblock]
##
## A cell holds one integer. The low four bits are a colour index and the next
## four a [enum Kind], which keeps a plain tile equal to its colour index, so a
## board of plain tiles is simply a grid of small numbers.
##
## A pop resolves completely before anything falls: the group goes, every
## special caught in it detonates in turn, anything those blasts catch detonates
## after that, and only then does the board settle. Nothing matches by itself
## after the fall, so a chain is always something the player set up.

## Emitted once per accepted pop, after the whole chain has resolved and the
## board has settled. The view replays [param result] link by link.
signal popped(result: PopResult)
## Emitted by [method push_row] after everything moved up one cell and
## [param row] was written along the bottom.
signal rose(row: PackedInt32Array)

## What a cell holds besides its colour.
enum Kind {
	## A plain coloured tile.
	TILE,
	## A coloured tile that clears the three-by-three around it when popped.
	BOMB,
	## A coloured tile that clears its whole row and column when popped.
	LINE,
	## A colourless tile that clears every tile of the commonest colour.
	PRISM,
	## A blocker that never matches. An adjacent pop or any blast breaks it.
	STONE,
	## A coloured tile frozen in ice. It cannot be popped until an adjacent pop
	## or a blast frees it, and that first hit only frees it.
	ICE,
}

## The value of a cell with nothing in it, what [method value_at] reports for
## anything off the board, and what [method colour_at] reports for a cell with no
## colour.
const EMPTY := -1
## The colour bits of a cell that has no colour (a stone, a prism).
const NO_COLOUR := 15
## How many tile colours the game has art, names and counters for.
const MAX_COLOURS := 5
## The value of a stone cell.
const STONE := 79
## The value of a prism cell.
const PRISM := 63
## Tiles that must share a colour and touch before the group may be popped.
const MIN_GROUP := 2
## A group this big leaves a bomb where it was popped.
const BOMB_AT := 5
## A group this big leaves a line clearer instead.
const LINE_AT := 7
## A group this big leaves a prism instead.
const PRISM_AT := 9
## What each tile caught in a blast pays, before the chain multiplier.
const BLAST_POINTS := 10
## What a broken stone pays, before the chain multiplier.
const STONE_POINTS := 20
## What a freed iced tile pays, before the chain multiplier.
const ICE_POINTS := 10
## How many times [method generate] re-rolls a board that opens with no legal pop
## before it seats a pair by hand.
const MAX_FILL_ATTEMPTS := 8
## The four cells a group may grow through. Diagonals never join a group.
const NEIGHBOURS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

## Board extent in cells. Y grows downwards, the way a text file reads, so tiles
## fall towards increasing Y.
var size := Vector2i.ZERO

# One value per cell, indexed y * size.x + x. A flat array rather than a
# dictionary of occupied cells: every cell always has an answer, and settling
# rewrites all of them at once.
var _cells := PackedInt32Array()


## Builds a board from [param cells] in reading order. Missing entries and any
## negative value are left [constant EMPTY], so a short array is a partial board
## rather than an error.
static func create(board_size: Vector2i, cells: PackedInt32Array) -> Board:
	var board := Board.new()
	board.size = Vector2i(maxi(board_size.x, 0), maxi(board_size.y, 0))
	var count := board.size.x * board.size.y
	board._cells.resize(count)
	board._cells.fill(EMPTY)
	for i in mini(count, cells.size()):
		board._cells[i] = cells[i] if cells[i] >= 0 else EMPTY
	return board


## Fills a board with [param colour_count] colours drawn from [param rng], so
## the same seed always produces the same board and a level can ship as a few
## numbers instead of a file. [param extras] turns some of the cells into
## something else, by how many of each: [code]stones[/code], [code]iced[/code],
## [code]bombs[/code], [code]lines[/code] and [code]prisms[/code].
##
## A uniform fill can in principle come out with no two like tiles touching, and
## that board would be lost before the first click. Rather than hand one back,
## the fill is re-rolled from the generator's next values and, if even that keeps
## failing, a pair is seated outright: a level is always playable.
static func generate(
	board_size: Vector2i, colour_count: int, rng: Rng, extras: Dictionary = {}
) -> Board:
	var colours := clampi(colour_count, 1, MAX_COLOURS)
	var board := create(board_size, PackedInt32Array())
	var count := board.size.x * board.size.y
	for attempt in MAX_FILL_ATTEMPTS:
		for i in count:
			board._cells[i] = rng.randi_range(0, colours - 1)
		board._scatter_extras(rng, extras)
		if not board.is_stuck():
			return board
	board._seat_a_pair()
	return board


## The cell value for a [enum Kind] and a colour index.
static func make(kind: int, colour: int = NO_COLOUR) -> int:
	return (kind << 4) | (colour & 0x0F)


## The [enum Kind] of a cell value, or -1 for [constant EMPTY].
static func kind_of(value: int) -> int:
	return -1 if value < 0 else value >> 4


## The colour index of a cell value, or [constant EMPTY] when it has none.
static func colour_of(value: int) -> int:
	if value < 0:
		return EMPTY
	var colour := value & 0x0F
	return EMPTY if colour == NO_COLOUR else colour


## True for a bomb, a line clearer or a prism: anything that goes off.
static func is_special(value: int) -> bool:
	var kind := kind_of(value)
	return kind == Kind.BOMB or kind == Kind.LINE or kind == Kind.PRISM


## True for the cells a group can grow through: plain tiles, bombs and line
## clearers. Stone, ice and the colourless prism never join one.
static func joins_groups(value: int) -> bool:
	var kind := kind_of(value)
	return kind == Kind.TILE or kind == Kind.BOMB or kind == Kind.LINE


## The [enum Kind] of special a group of [param count] tiles leaves behind, or
## -1 when it is too small to leave anything.
static func special_for(count: int) -> int:
	if count >= PRISM_AT:
		return Kind.PRISM
	if count >= LINE_AT:
		return Kind.LINE
	if count >= BOMB_AT:
		return Kind.BOMB
	return -1


## What a group of [param count] tiles pays: [code]count * (count - 1)[/code].
##
## Superlinear on purpose. Popping a group of six in one go is worth 30 while
## popping it as three pairs is worth 6, so the game is about growing a group and
## choosing when to spend it, not about clicking quickly. Groups under
## [constant MIN_GROUP] are worth nothing because they cannot be popped.
static func score_for(count: int) -> int:
	if count < MIN_GROUP:
		return 0
	return count * (count - 1)


func in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < size.x and cell.y < size.y


## The raw value in [param cell]. Blank cells and everything outside the board
## read as [constant EMPTY], so no caller needs a bounds check of its own.
func value_at(cell: Vector2i) -> int:
	if not in_bounds(cell):
		return EMPTY
	return _cells[cell.y * size.x + cell.x]


## The colour in [param cell], or [constant EMPTY] for a blank cell, a stone, a
## prism and anything off the board.
func colour_at(cell: Vector2i) -> int:
	return colour_of(value_at(cell))


## The [enum Kind] in [param cell], or -1 when it is empty.
func kind_at(cell: Vector2i) -> int:
	return kind_of(value_at(cell))


func is_filled(cell: Vector2i) -> bool:
	return value_at(cell) != EMPTY


## Every cell reachable from [param cell] through orthogonal neighbours of the
## same colour, in reading order. A lone tile comes back as a group of one, a
## prism as itself, and a blank cell, a stone or an iced tile as nothing.
func group_at(cell: Vector2i) -> Array[Vector2i]:
	var group: Array[Vector2i] = []
	var value := value_at(cell)
	if kind_of(value) == Kind.PRISM:
		group.append(cell)
		return group
	if not joins_groups(value):
		return group
	var colour := colour_of(value)
	var seen := {cell: true}
	var pending: Array[Vector2i] = [cell]
	while not pending.is_empty():
		var current: Vector2i = pending.pop_back()
		group.append(current)
		for step: Vector2i in NEIGHBOURS:
			var next := current + step
			if seen.has(next):
				continue
			var other := value_at(next)
			if not joins_groups(other) or colour_of(other) != colour:
				continue
			seen[next] = true
			pending.append(next)
	group.sort_custom(_before)
	return group


## Whether [method pop] would do anything, without changing the board. A group
## needs [constant MIN_GROUP] tiles; a special may always be set off alone, so
## one can never be stranded.
func can_pop(cell: Vector2i) -> bool:
	var count := group_at(cell).size()
	return count >= MIN_GROUP or (count == 1 and is_special(value_at(cell)))


## Pops the group containing [param cell], runs the chain it sets off, leaves a
## special behind when the group earned one and repacks the board. Returns what
## happened, or null when nothing could be popped there, in which case nothing
## changed and no signal fired.
func pop(cell: Vector2i) -> PopResult:
	if not can_pop(cell):
		return null
	var result := PopResult.new()
	result.cell = cell
	var colour := colour_at(cell)
	var group := group_at(cell)
	# Specials wait here until it is their turn. Each is recorded as it was
	# when it was caught, because by the time it goes off its cell is empty.
	var fuse: Array[Dictionary] = []
	if group.size() >= MIN_GROUP:
		result.group_size = group.size()
		_pop_group(group, colour, result, fuse)
	else:
		fuse.append({"cell": cell, "value": value_at(cell)})
	while not fuse.is_empty():
		_detonate(fuse.pop_front(), result, fuse)
	var special := special_for(result.group_size)
	if special != -1:
		result.created = make(special, NO_COLOUR if special == Kind.PRISM else colour)
		result.created_cell = cell
		_write(cell, result.created)
	result.moves = settle()
	popped.emit(result)
	return result


## What [method pop] would do at [param cell], worked out on a copy. The board
## itself is untouched, so this is what the hover preview and the solver read.
func preview(cell: Vector2i) -> PopResult:
	if not can_pop(cell):
		return null
	return clone().pop(cell)


## An independent copy, safe to play on. Signals are not carried across.
func clone() -> Board:
	var copy := Board.new()
	copy.size = size
	copy._cells = _cells.duplicate()
	return copy


## The cells a special sitting in [param cell] would blast if it went off now,
## in reading order, its own cell included. Empty for anything that is not a
## special. A prism's answer depends on [method dominant_colour] at that moment.
func blast_shape(cell: Vector2i) -> Array[Vector2i]:
	return _shape_for(cell, value_at(cell))


## The colour with the most tiles on the board, counting bombs, line clearers
## and iced tiles as their colour; ties go to the lowest index. [constant EMPTY]
## when no coloured tile is left. This is the colour a prism takes.
func dominant_colour() -> int:
	var counts := PackedInt32Array()
	counts.resize(MAX_COLOURS)
	counts.fill(0)
	for value: int in _cells:
		var colour := colour_of(value)
		if colour >= 0 and colour < MAX_COLOURS:
			counts[colour] += 1
	var best := EMPTY
	var most := 0
	for colour in MAX_COLOURS:
		if counts[colour] > most:
			most = counts[colour]
			best = colour
	return best


## Drops every tile to the bottom of its column and slides the surviving columns
## left over any that emptied, returning the cells that moved as
## [code]from -> to[/code]. On an already-packed board it returns nothing and
## changes nothing, which is what makes it safe to call when loading a level.
## Stones and iced tiles fall and slide like anything else.
##
## The fall and the column slide are one pass, not two. A tile only ever needs to
## be told its final cell; an intermediate one would be a frame of animation
## nobody asked for, and would put the same tile in the map twice.
func settle() -> Dictionary[Vector2i, Vector2i]:
	var columns: Array[PackedInt32Array] = []
	var sources: Array[Array] = []
	for x in size.x:
		var stack := PackedInt32Array()
		var from: Array[Vector2i] = []
		for y in range(size.y - 1, -1, -1):
			var cell := Vector2i(x, y)
			var value := value_at(cell)
			if value == EMPTY:
				continue
			stack.append(value)
			from.append(cell)
		# An emptied column is dropped rather than kept, and that is the whole
		# of the slide: the ones that follow simply take the next index.
		if stack.is_empty():
			continue
		columns.append(stack)
		sources.append(from)
	var moves: Dictionary[Vector2i, Vector2i] = {}
	_cells.fill(EMPTY)
	for new_x in columns.size():
		var column: PackedInt32Array = columns[new_x]
		var origins: Array = sources[new_x]
		for i in column.size():
			var target := Vector2i(new_x, size.y - 1 - i)
			_write(target, column[i])
			var origin: Vector2i = origins[i]
			if origin != target:
				moves[origin] = target
	return moves


## Moves everything up one cell and writes [param row] along the bottom: how
## Surge feeds the board. Returns false, changing nothing, when the top row is
## already occupied, which is the round's loss.
##
## A row shorter than the board, or one with gaps in it, would leave tiles
## standing on nothing, so the board is settled afterwards; a full row, which is
## all the planner ever sends, settles to itself.
func push_row(row: PackedInt32Array) -> bool:
	if not has_headroom():
		return false
	for y in size.y - 1:
		for x in size.x:
			_cells[y * size.x + x] = _cells[(y + 1) * size.x + x]
	for x in size.x:
		var value := row[x] if x < row.size() else EMPTY
		_cells[(size.y - 1) * size.x + x] = value if value >= 0 else EMPTY
	settle()
	rose.emit(row)
	return true


## True while the top row is empty, i.e. another row can still be pushed in.
func has_headroom() -> bool:
	for x in size.x:
		if _cells[x] != EMPTY:
			return false
	return size.y > 0


## How many cells of column [param x] are occupied.
func column_height(x: int) -> int:
	var height := 0
	for y in size.y:
		if value_at(Vector2i(x, y)) != EMPTY:
			height += 1
	return height


## The tallest column, in cells: how close Surge is to the top.
func tallest_column() -> int:
	var tallest := 0
	for x in size.x:
		tallest = maxi(tallest, column_height(x))
	return tallest


## Everything still on the board: tiles, specials, stones and iced tiles.
func remaining() -> int:
	var count := 0
	for value: int in _cells:
		if value != EMPTY:
			count += 1
	return count


## How many cells hold [param kind].
func count_kind(kind: int) -> int:
	var count := 0
	for value: int in _cells:
		if kind_of(value) == kind:
			count += 1
	return count


## How many cells are coloured [param colour], iced ones and specials included.
func count_colour(colour: int) -> int:
	var count := 0
	for value: int in _cells:
		if colour_of(value) == colour:
			count += 1
	return count


## True once nothing at all is left on the board, which is the perfect finish.
func is_empty() -> bool:
	return remaining() == 0


## True when no pop is legal any more, an emptied board included. This is what
## ends a round, so it has to be exact rather than merely cheap.
##
## With [constant MIN_GROUP] at 2 a legal pop exists precisely when a special is
## on the board or some two orthogonally adjacent cells that join groups share a
## colour, so one sweep answers it; a flood fill per cell would give the same
## answer for more work. Raising [constant MIN_GROUP] would invalidate that.
func is_stuck() -> bool:
	for y in size.y:
		for x in size.x:
			var value := value_at(Vector2i(x, y))
			if is_special(value):
				return false
			if not joins_groups(value):
				continue
			var colour := colour_of(value)
			# Only right and down: every adjacency is reached once that way.
			for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var other := value_at(Vector2i(x, y) + step)
				if joins_groups(other) and colour_of(other) == colour:
					return false
	return true


## One cell from every legal pop, in reading order: the first cell of each
## group, and each prism. What a solver iterates instead of every cell.
func legal_pops() -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	var seen := {}
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if seen.has(cell) or not can_pop(cell):
				continue
			for member: Vector2i in group_at(cell):
				seen[member] = true
			found.append(cell)
	return found


## Every cell's value in reading order, as a copy, so callers can compare a
## whole board in one assertion without being able to write to it.
func cells() -> PackedInt32Array:
	return _cells.duplicate()


func _write(cell: Vector2i, value: int) -> void:
	if in_bounds(cell):
		_cells[cell.y * size.x + cell.x] = value


## The first link: the group goes, and every stone or iced tile touching it
## takes a hit. Specials in the group are cleared with it and lit.
func _pop_group(group: Array[Vector2i], colour: int, result: PopResult, fuse: Array) -> void:
	var link := PopResult.Link.new()
	link.kind = PopResult.LINK_GROUP
	link.origin = result.cell
	link.colour = colour
	for member: Vector2i in group:
		var value := value_at(member)
		if is_special(value):
			fuse.append({"cell": member, "value": value})
		_take(member, link, result)
	for member: Vector2i in group:
		for step: Vector2i in NEIGHBOURS:
			_hit_blocker(member + step, link, result)
	_close_link(link, score_for(group.size()), result)


## One special going off. [param charge] is the special as it was when caught.
func _detonate(charge: Dictionary, result: PopResult, fuse: Array) -> void:
	var at: Vector2i = charge["cell"]
	var value: int = charge["value"]
	var link := PopResult.Link.new()
	link.origin = at
	match kind_of(value):
		Kind.BOMB:
			link.kind = PopResult.LINK_BOMB
		Kind.LINE:
			link.kind = PopResult.LINK_LINE
		_:
			link.kind = PopResult.LINK_PRISM
	link.colour = dominant_colour() if kind_of(value) == Kind.PRISM else colour_of(value)
	# A special set off by hand is still sitting in its cell; one caught in a
	# group or a blast has already been cleared and counted there.
	if value_at(at) == value:
		_take(at, link, result)
	for target: Vector2i in _shape_for(at, value):
		_blast(target, link, result, fuse)
	_close_link(link, link.cells.size() * BLAST_POINTS, result)


## What a blast does to one cell: tiles go, stones break, ice only cracks, and a
## special caught in it is cleared and lit to go off later.
func _blast(target: Vector2i, link: PopResult.Link, result: PopResult, fuse: Array) -> void:
	var value := value_at(target)
	if value == EMPTY:
		return
	var kind := kind_of(value)
	if kind == Kind.STONE or kind == Kind.ICE:
		_hit_blocker(target, link, result)
		return
	if is_special(value):
		fuse.append({"cell": target, "value": value})
	_take(target, link, result)


func _take(cell: Vector2i, link: PopResult.Link, result: PopResult) -> void:
	var value := value_at(cell)
	link.cells.append(cell)
	link.values.append(value)
	result.tiles += 1
	var colour := colour_of(value)
	if colour >= 0 and colour < MAX_COLOURS:
		result.by_colour[colour] += 1
	_write(cell, EMPTY)


func _hit_blocker(cell: Vector2i, link: PopResult.Link, result: PopResult) -> void:
	var value := value_at(cell)
	match kind_of(value):
		Kind.STONE:
			link.stones.append(cell)
			result.stones += 1
			_write(cell, EMPTY)
		Kind.ICE:
			link.cracked.append(cell)
			result.cracked += 1
			_write(cell, make(Kind.TILE, colour_of(value)))


func _close_link(link: PopResult.Link, base_points: int, result: PopResult) -> void:
	link.multiplier = result.links.size() + 1
	var earned := base_points
	earned += link.stones.size() * STONE_POINTS + link.cracked.size() * ICE_POINTS
	link.points = earned * link.multiplier
	result.score += link.points
	result.links.append(link)


func _shape_for(cell: Vector2i, value: int) -> Array[Vector2i]:
	var shape: Array[Vector2i] = []
	match kind_of(value):
		Kind.BOMB:
			for y in range(cell.y - 1, cell.y + 2):
				for x in range(cell.x - 1, cell.x + 2):
					if in_bounds(Vector2i(x, y)):
						shape.append(Vector2i(x, y))
		Kind.LINE:
			for y in size.y:
				for x in size.x:
					if x == cell.x or y == cell.y:
						shape.append(Vector2i(x, y))
		Kind.PRISM:
			var colour := dominant_colour()
			for y in size.y:
				for x in size.x:
					var here := Vector2i(x, y)
					if here == cell or (colour != EMPTY and colour_at(here) == colour):
						shape.append(here)
	return shape


## Turns random cells into the extras a generated level asks for, never the
## same cell twice. Stones first, then ice, bombs, line clearers and prisms, so
## the order of the draw is fixed and a seed stays a seed.
func _scatter_extras(rng: Rng, extras: Dictionary) -> void:
	var kinds: Array[int] = []
	for entry: Array in [
		["stones", Kind.STONE],
		["iced", Kind.ICE],
		["bombs", Kind.BOMB],
		["lines", Kind.LINE],
		["prisms", Kind.PRISM],
	]:
		for i in maxi(int(extras.get(entry[0], 0)), 0):
			kinds.append(entry[1])
	if kinds.is_empty():
		return
	var order := rng.shuffled(range(_cells.size()))
	for i in mini(kinds.size(), order.size()):
		var index: int = order[i]
		var colourless := kinds[i] == Kind.STONE or kinds[i] == Kind.PRISM
		_cells[index] = make(kinds[i], NO_COLOUR if colourless else colour_of(_cells[index]))


## Copies one tile's colour onto a neighbour so at least one pop is legal.
## Only reached from [method generate] when every re-roll came back stuck, which
## needs a board too small or too thinly spread to hold a pair by chance.
func _seat_a_pair() -> void:
	for y in size.y:
		for x in size.x:
			var cell := Vector2i(x, y)
			if kind_at(cell) != Kind.TILE:
				continue
			for neighbour: Vector2i in [cell + Vector2i.RIGHT, cell + Vector2i.DOWN]:
				if is_filled(neighbour):
					_write(neighbour, value_at(cell))
					return


func _before(a: Vector2i, b: Vector2i) -> bool:
	if a.y != b.y:
		return a.y < b.y
	return a.x < b.x
