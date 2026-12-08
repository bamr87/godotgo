class_name Puzzle
extends RefCounted
## The complete rules of a Shift board: what the floor is made of, where things
## are, what a move does, and how to take one back. No nodes, no scenes, no input.
##
## Every rule in the game lives here, so every rule can be asserted in a headless
## test and searched by [Solver] without instantiating anything. [BoardView]
## draws a puzzle and [LevelBuilder] reads one out of text; neither owns a rule.
##
## A cell has exactly one floor [enum Kind]. On top of the floor sit the mover
## and any number of crates. What each kind does:
## [codeblock]
## FLOOR       nothing
## ICE         whatever enters keeps going the same way until something stops it
## PIT         swallows the first crate pushed in and becomes floor; stops the mover
## TARGET      wants a crate (of its colour, if it has one); the board is solved
##             when every target has one
## PLATE       held down by a crate or the mover standing on it
## GATE        lets things in only while a plate of its colour is held down
## ONE_WAY     can only be entered moving the way its arrow points
## TELEPORTER  moves whatever enters to its twin, if the twin is free
## [/codeblock]
##
## Two rules settle every awkward case. Gates are read once, at the start of a
## move, so a crate shoved off a plate still gets through the gate that plate
## was holding. And a move is all or nothing: [method move] refuses before it
## touches anything.
##
## [codeblock]
## var puzzle := LevelBuilder.parse_text("#####\n#@$*#\n#####")
## puzzle.move(Puzzle.RIGHT)   # pushes the crate home
## puzzle.undo()               # and takes it back, exactly
## [/codeblock]

## Emitted after a move that actually happened. [member last_report] says what
## it did, cell by cell, for whoever is animating it.
signal moved(direction: Vector2i, pushed: bool)
## Emitted after [method undo], [method redo] or [method reset] changed the
## board. The view redraws from scratch; there is nothing to animate.
signal rewound
## Emitted the first time every target is satisfied. Re-armed when an undo
## breaks the solution.
signal solved

## What a cell's floor is. See the class description for what each one does.
enum Kind { WALL, FLOOR, ICE, PIT, TARGET, PLATE, GATE, ONE_WAY, TELEPORTER }

## The four moves, as cell offsets. Y grows downwards, the way a text file reads.
const UP := Vector2i(0, -1)
const DOWN := Vector2i(0, 1)
const LEFT := Vector2i(-1, 0)
const RIGHT := Vector2i(1, 0)
## The only vectors [method move] accepts, in the order [method step] numbers
## them. The letters are how a solution is written down.
const DIRECTIONS: Array[Vector2i] = [UP, DOWN, LEFT, RIGHT]
const DIRECTION_LETTERS := "UDLR"
## Returned by queries that have no cell to name.
const NO_CELL := Vector2i(-1, -1)
## Colours a crate, target, plate or gate may have, numbered from 1. Colour 0
## is a plain crate or a target that accepts anything.
const MAX_COLOURS := 3
## What [method step] returns.
const REFUSED := 0
const WALKED := 1
const PUSHED := 2

const _CRATE_MASK := 7
const _FILLED := 8

## Board extent in cells. Everything outside it counts as wall.
var size := Vector2i.ZERO
## What the last accepted [method move] did. Keys: [code]direction[/code],
## [code]pushed[/code], [code]mover_from[/code], [code]mover_to[/code],
## [code]mover_warp[/code] (the teleporter it entered, or [constant NO_CELL]),
## and for a push [code]crate_from[/code], [code]crate_to[/code],
## [code]crate_warp[/code], [code]crate_fell[/code], [code]crate_colour[/code]
## and [code]crate_home[/code].
var last_report := {}

## The mover's cell.
var player: Vector2i:
	get:
		return _cell(_player)

# The board is stored with a one-cell wall border, so stepping off an edge lands
# on a wall instead of wrapping onto the next row and no move needs a bounds
# check. _w is the padded width; a cell (x, y) lives at (y + 1) * _w + x + 1.
var _w := 2
var _kind := PackedByteArray()
var _arg := PackedByteArray()
var _partner := PackedInt32Array()
var _delta := PackedInt32Array()
var _targets := PackedInt32Array()
var _plates := PackedInt32Array()
var _has_gates := false
# Everything that changes. One byte per cell: the low three bits are a crate
# (0 none, 1 plain, 2.. coloured), bit 3 is a pit that has been filled.
var _state := PackedByteArray()
var _player := 0
# Snapshots, not inverse moves: _history[i] is the board after i moves, so undo
# and redo are a restore and cannot drift however strange the move was.
var _history: Array[PackedByteArray] = []
var _moves := PackedByteArray()
var _push_totals := PackedInt32Array([0])
var _cursor := 0
var _solved_announced := false
var _r_crate_from := -1
var _r_crate_to := -1
var _r_crate_warp := -1
var _r_crate_fell := false
var _r_crate_code := 0
var _r_mover_warp := -1


## An empty walled-in board of [param board_size] cells, every one plain floor.
## Shape it with [method set_floor], [method add_crate] and [method set_mover],
## then call [method seal] before the first move.
static func blank(board_size: Vector2i) -> Puzzle:
	var puzzle := Puzzle.new()
	puzzle.size = Vector2i(maxi(board_size.x, 0), maxi(board_size.y, 0))
	puzzle._w = puzzle.size.x + 2
	var cells := puzzle._w * (puzzle.size.y + 2)
	puzzle._kind.resize(cells)
	puzzle._arg.resize(cells)
	puzzle._state.resize(cells)
	puzzle._partner.resize(cells)
	puzzle._partner.fill(-1)
	for y in puzzle.size.y:
		for x in puzzle.size.x:
			puzzle._kind[puzzle._index(Vector2i(x, y))] = Kind.FLOOR
	# Until set_mover() is called the mover is parked in the border wall, which
	# is what makes a level with no mover invalid instead of quietly playable.
	puzzle._player = 0
	puzzle._delta = PackedInt32Array([-puzzle._w, puzzle._w, -1, 1])
	return puzzle


## Sets what [param pos] is made of. [param arg] is the colour of a target,
## plate or gate, the direction index of a one-way tile (an index into
## [constant DIRECTIONS]) or the pair number of a teleporter.
func set_floor(pos: Vector2i, kind: Kind, arg: int = 0) -> void:
	if not in_bounds(pos):
		return
	var i := _index(pos)
	_kind[i] = kind
	_arg[i] = arg
	if kind == Kind.WALL:
		_state[i] = 0


## Puts a crate of [param colour] (0 for plain) on [param pos].
func add_crate(pos: Vector2i, colour: int = 0) -> void:
	if not in_bounds(pos) or is_wall(pos):
		return
	var i := _index(pos)
	_state[i] = (_state[i] & _FILLED) | (clampi(colour, 0, MAX_COLOURS) + 1)


## Marks the pit at [param pos] as already filled.
func fill_pit(pos: Vector2i) -> void:
	if kind_at(pos) == Kind.PIT:
		var i := _index(pos)
		_state[i] = _state[i] | _FILLED


func set_mover(pos: Vector2i) -> void:
	if in_bounds(pos):
		_player = _index(pos)


## Finishes building: pairs the teleporters, indexes the targets and plates and
## records this layout as the one [method reset] returns to.
func seal() -> void:
	_targets.clear()
	_plates.clear()
	_has_gates = false
	_partner.fill(-1)
	var first_of_pair := {}
	for i in _kind.size():
		match _kind[i]:
			Kind.TARGET:
				_targets.append(i)
			Kind.PLATE:
				_plates.append(i)
			Kind.GATE:
				_has_gates = true
			Kind.TELEPORTER:
				var pair := _arg[i]
				if first_of_pair.has(pair):
					var other: int = first_of_pair[pair]
					if _partner[other] < 0:
						_partner[other] = i
						_partner[i] = other
				else:
					first_of_pair[pair] = i
	_history = [snapshot()]
	_moves.clear()
	_push_totals = PackedInt32Array([0])
	_cursor = 0
	last_report = {}
	# A board authored already solved must not announce itself on the first
	# unrelated step, so the flag is seeded from the board, not assumed false.
	_solved_announced = is_solved()


## A second puzzle on the same board in the same position, with no history.
## The floor is shared, not copied; only what moves is duplicated, which is
## what lets [Solver] hold one of these as a scratch board.
func clone() -> Puzzle:
	var copy := Puzzle.new()
	copy.size = size
	copy._w = _w
	copy._kind = _kind
	copy._arg = _arg
	copy._partner = _partner
	copy._delta = _delta
	copy._targets = _targets
	copy._plates = _plates
	copy._has_gates = _has_gates
	copy._state = _state.duplicate()
	copy._player = _player
	copy._history = [copy.snapshot()]
	copy._solved_announced = copy.is_solved()
	return copy


func in_bounds(pos: Vector2i) -> bool:
	return pos.x >= 0 and pos.y >= 0 and pos.x < size.x and pos.y < size.y


## The floor at [param pos]. Everything off the board is wall.
func kind_at(pos: Vector2i) -> Kind:
	if not in_bounds(pos):
		return Kind.WALL
	return _kind[_index(pos)] as Kind


## The colour, direction index or pair number that goes with [method kind_at].
func arg_at(pos: Vector2i) -> int:
	if not in_bounds(pos):
		return 0
	return _arg[_index(pos)]


func is_wall(pos: Vector2i) -> bool:
	return kind_at(pos) == Kind.WALL


func is_target(pos: Vector2i) -> bool:
	return kind_at(pos) == Kind.TARGET


func has_crate(pos: Vector2i) -> bool:
	return crate_colour(pos) >= 0


## The colour of the crate on [param pos]: 0 plain, 1 and up coloured, -1 when
## there is no crate there.
func crate_colour(pos: Vector2i) -> int:
	if not in_bounds(pos):
		return -1
	return (_state[_index(pos)] & _CRATE_MASK) - 1


## True for a pit nothing has been pushed into yet.
func is_open_pit(pos: Vector2i) -> bool:
	return kind_at(pos) == Kind.PIT and not _state[_index(pos)] & _FILLED


func is_filled_pit(pos: Vector2i) -> bool:
	return kind_at(pos) == Kind.PIT and _state[_index(pos)] & _FILLED != 0


## True while any plate of [param colour] has a crate or the mover on it.
func is_gate_open(colour: int) -> bool:
	return (_gate_mask() >> colour) & 1 == 1


## True when the plate at [param pos] is being held down.
func is_plate_pressed(pos: Vector2i) -> bool:
	if kind_at(pos) != Kind.PLATE:
		return false
	return has_crate(pos) or player == pos


## Where a teleporter sends things, or [constant NO_CELL] for a cell that is not
## one or has no twin.
func teleporter_exit(pos: Vector2i) -> Vector2i:
	if kind_at(pos) != Kind.TELEPORTER:
		return NO_CELL
	var exit := _partner[_index(pos)]
	return _cell(exit) if exit >= 0 else NO_CELL


## True when the target at [param pos] has a crate it accepts on it.
func is_target_satisfied(pos: Vector2i) -> bool:
	return is_target(pos) and _satisfied(_index(pos))


## Whether [method move] would succeed, without changing anything.
func can_move(direction: Vector2i) -> bool:
	var dir := DIRECTIONS.find(direction)
	if dir < 0:
		return false
	var before := snapshot()
	var result := step(dir)
	restore(before)
	return result != REFUSED


## Makes one move: a step, a slide across ice, a push. Returns false and leaves
## the board exactly as it was when the way is blocked. A move made after an
## undo discards whatever could have been redone.
func move(direction: Vector2i) -> bool:
	var dir := DIRECTIONS.find(direction)
	if dir < 0:
		return false
	var from := _player
	var result := step(dir)
	if result == REFUSED:
		return false
	var pushed := result == PUSHED
	_history.resize(_cursor + 1)
	_moves.resize(_cursor)
	_push_totals.resize(_cursor + 1)
	_history.append(snapshot())
	_moves.append(dir)
	_push_totals.append(_push_totals[_cursor] + (1 if pushed else 0))
	_cursor += 1
	last_report = _build_report(direction, pushed, from)
	moved.emit(direction, pushed)
	_announce_if_newly_solved()
	return true


## Takes the last move back, whatever it did. Returns false at the start.
func undo() -> bool:
	if _cursor <= 0:
		return false
	_cursor -= 1
	restore(_history[_cursor])
	rewound.emit()
	_announce_if_newly_solved()
	return true


## Replays a move that was undone. Returns false when there is none.
func redo() -> bool:
	if _cursor >= _history.size() - 1:
		return false
	_cursor += 1
	restore(_history[_cursor])
	rewound.emit()
	_announce_if_newly_solved()
	return true


func can_undo() -> bool:
	return _cursor > 0


func can_redo() -> bool:
	return _cursor < _history.size() - 1


## Rewinds to the starting layout. The moves are kept as redo, so a restart
## pressed by accident can be walked forward again until a new move is made.
func reset() -> void:
	_cursor = 0
	restore(_history[0])
	rewound.emit()
	_announce_if_newly_solved()


## True when every target has a crate it accepts. A board with no targets is
## never solved, so a malformed level cannot be won by accident.
func is_solved() -> bool:
	if _targets.is_empty():
		return false
	for i in _targets:
		if not _satisfied(i):
			return false
	return true


## How many targets have a crate they accept. This is the objective counter,
## and it goes down again as readily as up.
func targets_satisfied() -> int:
	var count := 0
	for i in _targets:
		if _satisfied(i):
			count += 1
	return count


func target_count() -> int:
	return _targets.size()


## Crates still on the board. One pushed into a pit is gone for good.
func crate_count() -> int:
	var count := 0
	for value in _state:
		if value & _CRATE_MASK:
			count += 1
	return count


## Moves made since the start, minus the ones undone.
func move_count() -> int:
	return _cursor


## How many of those moves pushed a crate.
func push_count() -> int:
	return _push_totals[_cursor]


## The moves made so far as letters, the way a level file stores a solution.
func moves_text() -> String:
	var text := ""
	for i in _cursor:
		text += DIRECTION_LETTERS[_moves[i]]
	return text


## Plays a string of [constant DIRECTION_LETTERS]. Stops at the first refused
## move or unknown letter and returns how many moves were made.
func play(letters: String) -> int:
	var made := 0
	for letter in letters.to_upper():
		var dir := DIRECTION_LETTERS.find(letter)
		if dir < 0 or not move(DIRECTIONS[dir]):
			break
		made += 1
	return made


## True when the level can be played: at least one target, enough crates of
## each colour to satisfy them, a mover on open floor, and teleporters in pairs.
func is_valid() -> bool:
	if _targets.is_empty() or _kind[_player] == Kind.WALL:
		return false
	if _state[_player] & _CRATE_MASK or is_open_pit(_cell(_player)):
		return false
	for i in _kind.size():
		if _kind[i] == Kind.TELEPORTER and _partner[i] < 0:
			return false
	return _crates_can_cover_targets(false)


## True when no sequence of moves can finish the level any more, for a reason
## cheap enough to check after every keypress: too few usable crates are left.
##
## A crate with a wall on one side in each axis can never be pushed again, and a
## crate in a pit is gone. This never calls a solvable board dead; it simply
## does not notice every dead board, which is what [Solver] is for.
func is_dead() -> bool:
	return not is_solved() and not _crates_can_cover_targets(true)


## Crate cells in reading order, so a test can compare the whole set at once.
func crates() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for i in _state.size():
		if _state[i] & _CRATE_MASK:
			cells.append(_cell(i))
	return cells


## Target cells in reading order.
func targets() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for i in _targets:
		cells.append(_cell(i))
	return cells


## Everything that can change, as bytes: the search key [Solver] hashes and the
## thing [method restore] puts back. Two puzzles on the same board are in the
## same position exactly when their snapshots are equal.
func snapshot() -> PackedByteArray:
	var bytes := _state.duplicate()
	bytes.append(_player & 0xFF)
	bytes.append(_player >> 8)
	return bytes


## Puts the board in the position [param bytes] recorded. History is untouched;
## this is the raw operation [method undo] and [Solver] are built on.
func restore(bytes: PackedByteArray) -> void:
	var cells := _state.size()
	if bytes.size() != cells + 2:
		return
	_player = bytes[cells] | (bytes[cells + 1] << 8)
	_state = bytes.slice(0, cells)


## The move itself, with no history, signals or report: direction
## [param dir] is an index into [constant DIRECTIONS]. Returns
## [constant REFUSED], [constant WALKED] or [constant PUSHED]. [method move] is
## this plus bookkeeping; [Solver] calls it directly, hundreds of thousands of
## times, which is why it allocates nothing.
func step(dir: int) -> int:
	_r_crate_from = -1
	_r_mover_warp = -1
	# A mover parked in the wall belongs to a board that was never given one.
	if _kind[_player] == Kind.WALL:
		return REFUSED
	var d := _delta[dir]
	var gates := _gate_mask() if _has_gates else 0
	var next := _player + d
	if not _can_enter(next, dir, gates):
		return REFUSED
	var result := WALKED
	if _state[next] & _CRATE_MASK:
		if not _push(next, dir, d, gates):
			return REFUSED
		result = PUSHED
	elif _kind[next] == Kind.PIT and not _state[next] & _FILLED:
		return REFUSED
	_player = _settle_mover(next, dir, d, gates)
	return result


# Whether anything may move into `cell` going `dir`, as far as the floor is
# concerned. Crates in the way and pits are the caller's business, because the
# mover and a crate disagree about them.
func _can_enter(cell: int, dir: int, gates: int) -> bool:
	var kind := _kind[cell]
	if kind == Kind.WALL:
		return false
	if kind == Kind.GATE:
		return (gates >> _arg[cell]) & 1 == 1
	if kind == Kind.ONE_WAY:
		return _arg[cell] == dir
	return true


# Shoves the crate on `from` one cell and lets the floor carry it on. The mover
# is about to stand on `from`, so a teleporter whose twin is that cell is busy.
func _push(from: int, dir: int, d: int, gates: int) -> bool:
	var at := from + d
	if not _can_enter(at, dir, gates) or _state[at] & _CRATE_MASK:
		return false
	var code := _state[from] & _CRATE_MASK
	_state[from] = _state[from] & _FILLED
	_r_crate_from = from
	_r_crate_code = code
	_r_crate_warp = -1
	_r_crate_fell = false
	while true:
		var kind := _kind[at]
		if kind == Kind.PIT and not _state[at] & _FILLED:
			_state[at] = _state[at] | _FILLED
			_r_crate_fell = true
			break
		if kind == Kind.TELEPORTER:
			var exit := _partner[at]
			if exit >= 0 and exit != from and not _state[exit] & _CRATE_MASK:
				_r_crate_warp = at
				at = exit
			break
		if kind != Kind.ICE:
			break
		var beyond := at + d
		if not _can_enter(beyond, dir, gates) or _state[beyond] & _CRATE_MASK:
			break
		at = beyond
	if not _r_crate_fell:
		_state[at] = _state[at] | code
	_r_crate_to = at
	return true


# Where the mover ends up after stepping onto `cell`: carried across ice until
# something stops it, or through a teleporter. A sliding mover does not push;
# it stops against a crate and at the lip of an open pit.
func _settle_mover(cell: int, dir: int, d: int, gates: int) -> int:
	var at := cell
	while true:
		var kind := _kind[at]
		if kind == Kind.TELEPORTER:
			var exit := _partner[at]
			if exit >= 0 and not _state[exit] & _CRATE_MASK:
				_r_mover_warp = at
				at = exit
			break
		if kind != Kind.ICE:
			break
		var beyond := at + d
		if not _can_enter(beyond, dir, gates) or _state[beyond] & _CRATE_MASK:
			break
		if _kind[beyond] == Kind.PIT and not _state[beyond] & _FILLED:
			break
		at = beyond
	return at


# One bit per colour whose gates are open: some plate of that colour has a crate
# or the mover on it.
func _gate_mask() -> int:
	var mask := 0
	for i in _plates:
		if _state[i] & _CRATE_MASK or i == _player:
			mask |= 1 << _arg[i]
	return mask


func _satisfied(target: int) -> bool:
	var code := _state[target] & _CRATE_MASK
	if code == 0:
		return false
	var wanted := _arg[target]
	return wanted == 0 or code == wanted + 1


# Whether the crates could still be dealt out to the targets, colour by colour.
# With `only_movable`, a crate that can never be pushed again counts only if it
# already sits on a target it satisfies, and one stuck on a target it does not
# satisfy has ruined that target for good.
func _crates_can_cover_targets(only_movable: bool) -> bool:
	var needed := PackedInt32Array([0, 0, 0, 0])
	var available := PackedInt32Array([0, 0, 0, 0])
	var settled := {}
	for target in _targets:
		var code := _state[target] & _CRATE_MASK
		if only_movable and code != 0 and _is_frozen(target):
			if not _satisfied(target):
				return false
			settled[target] = true
		else:
			needed[_arg[target]] += 1
	for i in _state.size():
		var code := _state[i] & _CRATE_MASK
		if code == 0 or settled.has(i) or (only_movable and _is_frozen(i)):
			continue
		available[code - 1] += 1
	var spare := available[0]
	for colour in range(1, MAX_COLOURS + 1):
		if available[colour] < needed[colour]:
			return false
		spare += available[colour] - needed[colour]
	return spare >= needed[0]


# A crate with a wall on at least one side in each axis: pushing it along an
# axis needs the cell behind it for the mover and the cell ahead for the crate,
# and a wall on either end rules that axis out. Only walls count; a gate can
# open and a pit takes a crate.
func _is_frozen(cell: int) -> bool:
	var across := _kind[cell - 1] == Kind.WALL or _kind[cell + 1] == Kind.WALL
	var along := _kind[cell - _w] == Kind.WALL or _kind[cell + _w] == Kind.WALL
	return across and along


func _build_report(direction: Vector2i, pushed: bool, from: int) -> Dictionary:
	var report := {
		"direction": direction,
		"pushed": pushed,
		"mover_from": _cell(from),
		"mover_to": _cell(_player),
		"mover_warp": _cell(_r_mover_warp) if _r_mover_warp >= 0 else NO_CELL,
	}
	if pushed:
		report["crate_from"] = _cell(_r_crate_from)
		report["crate_to"] = _cell(_r_crate_to)
		report["crate_warp"] = _cell(_r_crate_warp) if _r_crate_warp >= 0 else NO_CELL
		report["crate_fell"] = _r_crate_fell
		report["crate_colour"] = _r_crate_code - 1
		var home := not _r_crate_fell and _kind[_r_crate_to] == Kind.TARGET
		report["crate_home"] = home and _satisfied(_r_crate_to)
	return report


func _announce_if_newly_solved() -> void:
	var was_announced := _solved_announced
	_solved_announced = is_solved()
	if _solved_announced and not was_announced:
		solved.emit()


func _index(pos: Vector2i) -> int:
	return (pos.y + 1) * _w + pos.x + 1


func _cell(index: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(index % _w - 1, index / _w - 1)
