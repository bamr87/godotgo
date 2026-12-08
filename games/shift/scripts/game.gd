extends Session
## Shift's session, registered in project.godot as the autoload [code]Game[/code].
##
## The framework's [Session] already owns the state machine, the score and the
## objective counter. Shift adds the vocabulary a puzzle is judged in: moves and
## pushes, the level's par and the stars it implies, how many hints were taken,
## and whether the board is known to be past saving.
##
## Three things here are deliberate. The objective counter is targets
## satisfied, which unlike a coin count goes [i]down[/i] again when a crate is
## pushed back off. There is no countdown, ever: every round starts with a limit
## of zero, the no-timer path through [Session]. And being stuck does not end
## the round: a dead board is something the player is told, and can undo out
## of. The only way to lose is to walk away with [method give_up].

## Emitted after every change to [member moves] or [member pushes], including
## an undo, a redo and a restart.
signal counts_changed(moves: int, pushes: int)
## Emitted when the board becomes, or stops being, provably unfinishable.
signal stuck_changed(stuck: bool)
## Emitted each time a hint is taken.
signal hints_changed(hints: int)

## Awarded while a target has its crate, and taken back when the crate leaves.
const POINTS_PER_TARGET := 100
## Awarded per star when the board is solved.
const POINTS_PER_STAR := 500

## Which level the round is being played on, 1-based. 0 between rounds.
var level_number := 0
## Fewest moves the level can be solved in; stars are counted against it.
var par := 0
## Moves on the board right now: the puzzle's own count, undo included.
var moves := 0
## How many of those moves pushed a crate.
var pushes := 0
## Hints taken this round. A hint costs nothing but is owned up to.
var hints := 0
## True while the board is known to have no solution left.
var stuck := false


## Starts a round on a level: [param target_count] targets to satisfy, judged
## against [param par_moves].
func begin_level(number: int, target_count: int, par_moves: int) -> void:
	start(target_count, 0.0)
	level_number = number
	par = maxi(par_moves, 0)


## Starts a round. [param limit] stays at zero for every level, so nothing in
## this game watches a clock. Prefer [method begin_level], which also says
## which level and what par.
func start(goal_value: int = 0, limit: float = 0.0) -> void:
	_clear_round()
	super(goal_value, limit)
	counts_changed.emit(moves, pushes)
	hints_changed.emit(hints)
	stuck_changed.emit(stuck)


## Clears Shift's counters along with the framework's. Without this the counts
## would survive back into [constant Session.State.READY], and a HUD built
## before the next [method start] would open showing the last round's totals.
func reset() -> void:
	_clear_round()
	super()
	counts_changed.emit(moves, pushes)
	hints_changed.emit(hints)
	stuck_changed.emit(stuck)


## Copies the puzzle's move and push counts. Called after every move, undo,
## redo and restart, so the session can never disagree with the board. Returns
## false when no round is running, which is what stops a solved board from
## accepting further input.
func set_counts(move_total: int, push_total: int) -> bool:
	if not is_playing():
		return false
	moves = maxi(move_total, 0)
	pushes = maxi(push_total, 0)
	counts_changed.emit(moves, pushes)
	return true


## Records how many targets a freshly loaded board already has satisfied,
## without paying for them or winning the round.
##
## A level may be authored with a crate already home, and the player did not
## put it there. Scoring the baseline would hand out points before the first
## keypress, and a level authored fully solved would win itself while loading.
func seed_targets_filled(filled: int) -> bool:
	if not is_playing():
		return false
	var delta := filled - progress
	if delta != 0:
		advance(delta)
	return true


## Syncs objective progress with the board, scoring the difference and winning
## the round, with its star bonus, once every target is satisfied.
func set_targets_filled(filled: int) -> bool:
	if not is_playing():
		return false
	var delta := filled - progress
	if delta != 0:
		advance(delta)
		add_score(delta * POINTS_PER_TARGET)
	if objective_complete():
		add_score(stars_in_reach() * POINTS_PER_STAR)
		win()
	return true


## Says whether the board can still be finished. Returns true when that changed.
## Refused once the round is over: a solved board is not stuck.
func set_stuck(value: bool) -> bool:
	if not is_playing() or stuck == value:
		return false
	stuck = value
	stuck_changed.emit(stuck)
	return true


## Counts a hint. Returns false unless a round is running.
func use_hint() -> bool:
	if not is_playing():
		return false
	hints += 1
	hints_changed.emit(hints)
	return true


## The stars this round earns if it is solved on this very move: three until
## [member par] is passed, then two, then one. After a win it is the stars the
## round did earn.
func stars_in_reach() -> int:
	return Campaign.stars_for(maxi(moves, 1), par)


## Walks away from the level. This is the one way a round is lost, and it is a
## choice, never a verdict: the reason is [constant Session.REASON_QUIT].
func give_up() -> bool:
	return lose(REASON_QUIT)


## Shift's own vocabulary for the screenshot driver's [code]state[/code] step.
func debug_state() -> Dictionary:
	return {
		"level": level_number,
		"par": par,
		"moves": moves,
		"pushes": pushes,
		"hints": hints,
		"stuck": stuck,
		"stars_in_reach": stars_in_reach() if level_number > 0 else 0,
	}


func _clear_round() -> void:
	level_number = 0
	par = 0
	moves = 0
	pushes = 0
	hints = 0
	stuck = false
