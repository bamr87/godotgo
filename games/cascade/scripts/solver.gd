class_name Solver
extends RefCounted
## Plays Cascade without a screen: the hint the game offers, the greedy bot the
## tests use to show a level can be beaten by following hints, and the beam
## search that records a three-star solution for every Journey level.
##
## Nothing here knows about nodes or the [code]Game[/code] session. A [Run] is
## the same arithmetic the session does for a Journey round (score, objective
## progress, moves left, the bonuses at the end), kept in a plain object so
## thousands of them can be played and thrown away; a test replays each recorded
## solution through the real session and checks the two agree.
##
## [codeblock]
## var cell := Solver.best_move(board, objective)       # the hint
## var run := Solver.play_greedy(board, objective, 12)  # follow hints to the end
## run.won()
## [/codeblock]

## What [method best_move] returns when the board has no legal pop.
const NO_MOVE := Vector2i(-1, -1)
## How much one whole objective is worth next to a point of score when moves
## are ranked: enough that progress always outranks score.
const OBJECTIVE_WEIGHT := 100000.0


## One headless Journey round.
class Run:
	extends RefCounted
	## The board being played. Owned by the run.
	var board: Board
	## What the round is trying to do.
	var objective: Objective
	## Pops allowed in total. 0 means no limit.
	var moves_limit := 0
	## Pops still allowed. Meaningless when [member moves_limit] is 0.
	var moves_left := 0
	## Points so far, bonuses not included.
	var score := 0
	## Progress towards [member objective].
	var progress := 0
	## Longest chain so far.
	var best_chain := 0
	## The cells popped, in order.
	var path: Array[Vector2i] = []

	func _init(start: Board, goal: Objective, moves: int) -> void:
		board = start
		objective = goal
		moves_limit = maxi(moves, 0)
		moves_left = moves_limit

	## An independent copy, board included.
	func copy() -> Run:
		var twin := Run.new(board.clone(), objective, moves_limit)
		twin.moves_left = moves_left
		twin.score = score
		twin.progress = progress
		twin.best_chain = best_chain
		twin.path = path.duplicate()
		return twin

	## Pops [param cell]. Returns false, changing nothing, when the round is
	## over or the pop is not legal.
	func pop(cell: Vector2i) -> bool:
		if over():
			return false
		var result := board.pop(cell)
		if result == null:
			return false
		score += result.score
		progress += objective.gain(result)
		best_chain = maxi(best_chain, result.chain())
		if moves_limit > 0:
			moves_left -= 1
		path.append(cell)
		return true

	## True once the objective has been met.
	func won() -> bool:
		return progress >= objective.target

	## True when no further pop is possible: out of moves, or the board jammed.
	func over() -> bool:
		return (moves_limit > 0 and moves_left <= 0) or board.is_stuck()

	## The score the round would bank if it ended now: the perfect-clear bonus
	## for an empty board and, for a win, the bonus for each unused move.
	func final_score() -> int:
		var total := score
		if won():
			if moves_limit > 0:
				total += moves_left * Objective.MOVE_BONUS
			if board.is_empty():
				total += Objective.PERFECT_BONUS
		return total

	## A single number for comparing runs: progress first, then banked score.
	func rank() -> float:
		var share := minf(float(progress) / float(objective.target), 1.0)
		return share * Solver.OBJECTIVE_WEIGHT + float(final_score())


## The cells worth trying on [param board]: one per legal pop, plus the far end
## of any group big enough to leave a special, because where a group is popped
## decides where its special lands.
static func candidate_moves(board: Board) -> Array[Vector2i]:
	var moves: Array[Vector2i] = []
	for cell: Vector2i in board.legal_pops():
		moves.append(cell)
		var group := board.group_at(cell)
		if group.size() >= Board.BOMB_AT:
			moves.append(group[group.size() - 1])
	return moves


## How good [param result] is for [param objective]: progress towards it
## outweighs everything, then the points it pays.
static func move_value(result: PopResult, objective: Objective, progress: int = 0) -> float:
	if result == null:
		return -1.0
	var still_needed := maxi(objective.target - progress, 0)
	var useful := mini(objective.gain(result), still_needed)
	var share := float(useful) / float(objective.target)
	return share * OBJECTIVE_WEIGHT + float(result.score)


## The pop worth the most right now, or [constant NO_MOVE] when none is legal.
## Ties go to the earlier cell in reading order, so the answer never wavers.
## This is the in-game hint.
static func best_move(board: Board, objective: Objective, progress: int = 0) -> Vector2i:
	var best := NO_MOVE
	var best_value := -1.0
	for cell: Vector2i in candidate_moves(board):
		var value := move_value(board.preview(cell), objective, progress)
		if value > best_value:
			best_value = value
			best = cell
	return best


## Plays a copy of [param board] by taking [method best_move] every time, until
## the round is over. A level this wins is a level the hints alone can beat.
static func play_greedy(board: Board, objective: Objective, moves: int) -> Run:
	var run := Run.new(board.clone(), objective, moves)
	# A board can never hold more pops than it has cells, so this cannot spin.
	for step in board.size.x * board.size.y + 1:
		if run.over():
			break
		var cell := best_move(run.board, objective, run.progress)
		if cell == NO_MOVE or not run.pop(cell):
			break
	return run


## Searches for a high-scoring winning line with a beam of [param width] runs,
## and returns the best one found. That run may stop before its moves are spent:
## banking early is a legal ending and often the better one. When nothing wins,
## the run that got furthest comes back instead, so a caller can see how close
## an unbeatable level was.
static func search(board: Board, objective: Objective, moves: int, width: int = 12) -> Run:
	var start := Run.new(board.clone(), objective, moves)
	var beam: Array[Run] = [start]
	var best := start
	for depth in board.size.x * board.size.y + 1:
		var next: Array[Run] = []
		for run: Run in beam:
			for cell: Vector2i in candidate_moves(run.board):
				var child := run.copy()
				if not child.pop(cell):
					continue
				if _better(child, best):
					best = child
				if not child.over():
					next.append(child)
		if next.is_empty():
			break
		next.sort_custom(func(a: Run, b: Run) -> bool: return a.rank() > b.rank())
		beam = next.slice(0, maxi(width, 1))
	return best


# A win beats a loss; among wins the banked score decides; among losses, how
# far the objective got.
static func _better(a: Run, b: Run) -> bool:
	if a.won() != b.won():
		return a.won()
	if a.won():
		return a.final_score() > b.final_score()
	return a.rank() > b.rank()
