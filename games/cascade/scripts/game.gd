extends Session
## Cascade's session, registered in project.godot as the autoload
## [code]Game[/code].
##
## The framework's [Session] already owns the state machine, the score and the
## objective counter. Cascade adds the vocabulary of its two modes.
##
## In [b]Journey[/b] a level has an [Objective], a move budget and two score
## thresholds for its stars. The objective counter is a [i]threshold[/i] rather
## than an ending: reaching it does not stop the round, because a met objective
## is one star and the rest of the moves are how the other two are earned.
## [signal Session.objective_reached] still fires exactly once, as the target is
## crossed, and from then on the player may [method bank] the level or keep
## popping. The round ends when the moves or the legal pops run out, and the
## counter is what says whether that ending was a win.
##
## In [b]Surge[/b] there is no objective and no win. The board rises until it
## reaches the top; the score is the result.
##
## Nothing here touches a node. [Level] hands every [PopResult] to
## [method record_pop] and asks [method finish_board] when the board cannot go
## on, so the whole rulebook is asserted headlessly in test_game.gd.

## Emitted after every change to the move budget, including the start of a round.
signal moves_changed(moves_left: int, moves_limit: int)
## Emitted for each accepted pop, after its points and progress were counted.
signal popped(result: PopResult)
## Emitted when a Surge row has been pushed.
signal rows_changed(rows: int)

## The level-by-level mode.
const MODE_JOURNEY := &"journey"
## The endless mode.
const MODE_SURGE := &"surge"
## Why a lost round ended: the board jammed with the objective still short.
const REASON_STUCK := "stuck"
## Why a lost round ended: the move budget ran out first.
const REASON_MOVES := "moves"
## Why a Surge run ended: a column reached the top.
const REASON_TOP := "top"

## Which mode the round is in.
var mode := MODE_JOURNEY
## What the Journey level asks for. Null in Surge.
var objective: Objective
## Pops the level allows. 0 means no limit.
var moves_limit := 0
## Pops still allowed.
var moves_left := 0
## Groups and specials popped this round.
var pops := 0
## The largest single group popped this round, in tiles.
var best_pop := 0
## The longest chain set off this round, in links.
var best_chain := 0
## Rows pushed this round. Surge only.
var rows := 0
## The scores that earn the second and third star.
var star_scores := PackedInt32Array([0, 0])
## Bonus points paid when the round was won: unused moves and a perfect clear.
var bonus := 0


## Starts a Journey level. The objective's target becomes the session goal, so
## [signal Session.progress_changed] is the objective's own progress.
func start_journey(goal: Objective, moves: int, two_stars: int = 0, three_stars: int = 0) -> void:
	mode = MODE_JOURNEY
	objective = goal
	moves_limit = maxi(moves, 0)
	star_scores = PackedInt32Array([two_stars, maxi(three_stars, two_stars)])
	start(goal.target if goal != null else 0, 0.0)


## Starts a Surge run: no objective, no move budget, no clock of the session's
## own. The rising rows are the pressure, and [Surge] keeps their time.
func start_surge() -> void:
	mode = MODE_SURGE
	objective = null
	moves_limit = 0
	star_scores = PackedInt32Array([0, 0])
	start(0, 0.0)


## Begins a round with whatever mode, objective and budget are already set.
## Called by the two starters above; everything the round counts is cleared.
func start(goal_value: int = 0, limit: float = 0.0) -> void:
	_clear_counters()
	moves_left = moves_limit
	super(goal_value, limit)
	moves_changed.emit(moves_left, moves_limit)
	rows_changed.emit(rows)


## Clears Cascade's counters and its level settings along with the rest of the
## round. Without this they would survive back into
## [constant Session.State.READY], and a HUD built before the next start would
## open showing the last board's totals.
func reset() -> void:
	_clear_counters()
	mode = MODE_JOURNEY
	objective = null
	moves_limit = 0
	moves_left = 0
	star_scores = PackedInt32Array([0, 0])
	super()
	moves_changed.emit(moves_left, moves_limit)
	rows_changed.emit(rows)


## Counts a pop the board has already resolved: its points, its progress towards
## the objective and one move off the budget. Returns the points awarded, or 0
## when the round is not running or there was no pop.
func record_pop(result: PopResult) -> int:
	if not is_playing() or result == null:
		return 0
	pops += 1
	best_pop = maxi(best_pop, result.group_size)
	best_chain = maxi(best_chain, result.chain())
	add_score(result.score)
	if objective != null:
		advance(objective.gain(result))
	if moves_limit > 0:
		moves_left = maxi(moves_left - 1, 0)
		moves_changed.emit(moves_left, moves_limit)
	popped.emit(result)
	return result.score


## True when the round cannot take another pop: the budget is spent, or the
## board has no legal pop left. Surge never runs out this way, because a jammed
## Surge board is simply fed another row.
func out_of_moves(board_stuck: bool) -> bool:
	if not is_playing() or mode != MODE_JOURNEY:
		return false
	return board_stuck or (moves_limit > 0 and moves_left <= 0)


## Ends a Journey round that cannot go on. A met objective is a win whatever is
## left standing; otherwise the round is lost, for the reason that stopped it.
## [param board_empty] earns the perfect-clear bonus on a win, and
## [param leftover], the tiles still standing, the near-clear bonus
## ([method Objective.near_clear_bonus]).
func finish_board(board_empty: bool, board_stuck: bool = true, leftover: int = 0) -> bool:
	if not is_playing() or mode != MODE_JOURNEY:
		return false
	if objective_complete():
		return _win_with_bonus(board_empty, leftover)
	if board_stuck:
		return lose(REASON_STUCK)
	return lose(REASON_MOVES)


## Ends the level now, keeping the moves that are left as bonus points. Only
## allowed once the objective has been met; before that there is nothing to bank.
## [param leftover] earns the near-clear bonus, as in [method finish_board].
func bank(board_empty: bool = false, leftover: int = 0) -> bool:
	if not is_playing() or mode != MODE_JOURNEY or not objective_complete():
		return false
	return _win_with_bonus(board_empty, leftover)


## Stars the round has earned so far: none until it is won.
func stars() -> int:
	return Objective.stars_for(score, state == State.WON, star_scores[0], star_scores[1])


## The stars [param points] would earn if the round were won with them. The HUD
## uses it to light the star pips as the score climbs.
func stars_at(points: int) -> int:
	return Objective.stars_for(points, true, star_scores[0], star_scores[1])


## Counts a row Surge pushed.
func record_row() -> bool:
	if not is_playing() or mode != MODE_SURGE:
		return false
	rows += 1
	rows_changed.emit(rows)
	return true


## Ends a Surge run: a column reached the top.
func top_out() -> bool:
	if mode != MODE_SURGE:
		return false
	return lose(REASON_TOP)


## Extra fields for the screenshot driver's `state` step.
func debug_state() -> Dictionary:
	return {
		"mode": String(mode),
		"moves_left": moves_left,
		"moves_limit": moves_limit,
		"pops": pops,
		"best_pop": best_pop,
		"best_chain": best_chain,
		"rows": rows,
		"stars": stars(),
		"objective": objective.describe() if objective != null else "",
	}


# The bonuses are paid before the round closes, because Session.add_score() is
# refused once the state leaves PLAYING.
func _win_with_bonus(board_empty: bool, leftover: int) -> bool:
	bonus = 0
	if moves_limit > 0:
		bonus += moves_left * Objective.MOVE_BONUS
	if board_empty:
		bonus += Objective.PERFECT_BONUS
	else:
		bonus += Objective.near_clear_bonus(leftover)
	if bonus > 0:
		add_score(bonus)
	return win()


func _clear_counters() -> void:
	pops = 0
	best_pop = 0
	best_chain = 0
	rows = 0
	bonus = 0
