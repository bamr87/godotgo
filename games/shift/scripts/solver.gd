class_name Solver
extends RefCounted
## Finds the shortest way to finish a [Puzzle], or proves there is none.
##
## A breadth-first search over whole positions, so the first solution it meets
## is a shortest one in moves. That one fact carries three features: par for a
## level is the length of its answer, a hint is the first move of it, and a
## search that runs out of positions without meeting a solved board has proved
## the player is stuck.
##
## It always terminates. [member budget] caps how many positions it will hold,
## and a search that hits the cap reports [constant Status.OUT_OF_BUDGET], which
## is an honest "I do not know", never a guess.
##
## The search can be run in slices, so a scene can spend a few milliseconds a
## frame on it and never freeze:
## [codeblock]
## var solver := Solver.new()
## solver.begin(puzzle, 60000)
## # each frame:
## if solver.advance_for(3000) == Solver.Status.SOLVED:
##     show(solver.first_move())
## [/codeblock]
##
## It does not copy the rules. Positions are expanded by calling
## [method Puzzle.step] on a scratch clone, so the solver cannot disagree with
## the game about what a move does.

## Where a search stands.
enum Status {
	## [method begin] has not been called.
	IDLE,
	## More positions are waiting to be looked at.
	SEARCHING,
	## A shortest solution was found; see [method moves].
	SOLVED,
	## Every reachable position was examined and none is solved.
	UNSOLVABLE,
	## The search grew past [member budget] before it could decide.
	OUT_OF_BUDGET,
}

## Positions a search holds by default. Enough to settle every shipped level
## from its start, and small enough to stay within a few tens of megabytes.
const DEFAULT_BUDGET := 400000

## How far the search has got.
var status := Status.IDLE
## The most positions this search may hold before giving up.
var budget := DEFAULT_BUDGET

var _scratch: Puzzle
var _states: Array[PackedByteArray] = []
var _parents := PackedInt32Array()
var _via := PackedByteArray()
var _seen := {}
var _head := 0
var _goal := -1


## Runs a whole search in one call and returns the solver holding the answer.
## For tools and tests; a scene should slice it with [method advance].
static func solve(puzzle: Puzzle, node_budget: int = DEFAULT_BUDGET) -> Solver:
	var solver := Solver.new()
	solver.begin(puzzle, node_budget)
	while solver.status == Status.SEARCHING:
		solver.advance(4096)
	return solver


## Starts a search from [param puzzle]'s current position. The puzzle itself is
## never touched: the search works on a clone.
func begin(puzzle: Puzzle, node_budget: int = DEFAULT_BUDGET) -> void:
	budget = maxi(node_budget, 1)
	_scratch = puzzle.clone()
	var start := _scratch.snapshot()
	_states = [start]
	_parents = PackedInt32Array([-1])
	_via = PackedByteArray([0])
	_seen = {start: true}
	_head = 0
	_goal = -1
	status = Status.SEARCHING
	if _scratch.is_solved():
		_goal = 0
		status = Status.SOLVED


## Examines up to [param max_positions] more positions and returns the status.
func advance(max_positions: int) -> Status:
	var left := max_positions
	while status == Status.SEARCHING and left > 0:
		left -= 1
		_expand_next()
	return status


## Like [method advance], but bounded by time: works until about
## [param microseconds] have passed. This is the one a scene calls per frame.
func advance_for(microseconds: int) -> Status:
	var deadline := Time.get_ticks_usec() + microseconds
	while status == Status.SEARCHING and Time.get_ticks_usec() < deadline:
		advance(64)
	return status


## True once the search has an answer of any kind and need not be advanced.
func is_finished() -> bool:
	return status != Status.SEARCHING and status != Status.IDLE


## Positions the search is holding. Never more than [member budget] plus the
## few a single expansion adds.
func positions() -> int:
	return _states.size()


## The moves of a shortest solution, in order. Empty unless
## [member status] is [constant Status.SOLVED] (and empty then too, for a
## position that was already solved).
func moves() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for dir in _path():
		out.append(Puzzle.DIRECTIONS[dir])
	return out


## The same solution as letters, the way a level file stores it.
func moves_text() -> String:
	var text := ""
	for dir in _path():
		text += Puzzle.DIRECTION_LETTERS[dir]
	return text


## How many moves the shortest solution takes, or -1 when none is known.
func length() -> int:
	if status != Status.SOLVED:
		return -1
	return _path().size()


## The first move of a shortest solution: the hint. [constant Vector2i.ZERO]
## when there is no solution to take a move from.
func first_move() -> Vector2i:
	var path := _path()
	if path.is_empty():
		return Vector2i.ZERO
	return Puzzle.DIRECTIONS[path[0]]


func _expand_next() -> void:
	if _head >= _states.size():
		status = Status.UNSOLVABLE
		return
	var index := _head
	var from := _states[index]
	_head += 1
	for dir in 4:
		_scratch.restore(from)
		var result := _scratch.step(dir)
		if result == Puzzle.REFUSED:
			continue
		var key := _scratch.snapshot()
		if _seen.has(key):
			continue
		# Only a push can strand a crate, so only a push is worth the test. A
		# position that is provably dead is remembered but never expanded.
		if result == Puzzle.PUSHED and _scratch.is_dead():
			_seen[key] = true
			continue
		_seen[key] = true
		_states.append(key)
		_parents.append(index)
		_via.append(dir)
		if result == Puzzle.PUSHED and _scratch.is_solved():
			_goal = _states.size() - 1
			status = Status.SOLVED
			return
	if _states.size() > budget:
		status = Status.OUT_OF_BUDGET


func _path() -> PackedByteArray:
	var path := PackedByteArray()
	if status != Status.SOLVED:
		return path
	var index := _goal
	while _parents[index] >= 0:
		path.append(_via[index])
		index = _parents[index]
	path.reverse()
	return path
