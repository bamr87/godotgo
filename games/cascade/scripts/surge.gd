class_name Surge
extends RefCounted
## Surge mode's clock and its supply of rows: when the next row rises, how fast
## that is getting, how long the rise is frozen, and what the row contains.
##
## It holds no board and no node. [Level] asks it each frame whether a row is
## due and pushes the row it is handed; everything about pacing can therefore be
## asserted by calling [method tick] with exact deltas.
##
## A row is a pure function of the seed and its index (see [method plan_row]),
## so the same seed is the same run every time, row for row, and row 40 can be
## asked for directly without generating the thirty-nine before it. That is the
## property Swarm's waves have, and it is what lets a run be retried.

## Seconds between rows at the start of a run.
const START_INTERVAL := 6.5
## The interval never gets shorter than this.
const MIN_INTERVAL := 2.0
## Each row pushed multiplies the interval by this.
const SPEEDUP := 0.972
## Rows per speed level, for the HUD.
const ROWS_PER_LEVEL := 8
## Rows the board opens with.
const START_ROWS := 5
## Colours in the first rows.
const START_COLOURS := 4
## From this row on a fifth colour joins.
const FIFTH_COLOUR_ROW := 26
## From this row on stones may appear.
const STONE_ROW := 9
## From this row on iced tiles may appear.
const ICE_ROW := 17
## Seconds of freeze earned per link of a chain after the first.
const FREEZE_PER_LINK := 1.25
## Seconds of freeze earned by a group big enough to leave a special.
const FREEZE_PER_SPECIAL := 0.75
## The most freeze that can be banked.
const MAX_FREEZE := 6.0
## Points for calling a row early.
const RAISE_POINTS := 40

## The seed every row of this run is drawn from.
var seed_value := 0
## Columns in a row.
var width := 0
## Rows handed out so far, the opening rows included. Also the next row's index.
var rows_taken := 0
## Seconds until the next row is due. Does not run while frozen.
var time_to_row := START_INTERVAL
## Seconds of freeze left.
var freeze_left := 0.0


func _init(run_seed: int = 0, columns: int = 9) -> void:
	seed_value = run_seed
	width = maxi(columns, 1)
	time_to_row = interval()


## The row at [param index] for a seed: the same answer every time it is asked.
## Rows are always full, so a pushed row never leaves a tile standing on air.
## Later rows mix in a fifth colour, the odd stone and the odd iced tile.
static func plan_row(run_seed: int, index: int, columns: int) -> PackedInt32Array:
	# Reseeded per row rather than drawn from one long sequence, so asking for a
	# row out of order cannot change what any other row is.
	var rng := Rng.new(run_seed * 7919 + index * 104729 + 13)
	var colours := START_COLOURS if index < FIFTH_COLOUR_ROW else Board.MAX_COLOURS
	var stone_chance := 0.0 if index < STONE_ROW else minf(0.05 + index * 0.001, 0.12)
	var ice_chance := 0.0 if index < ICE_ROW else minf(0.04 + index * 0.001, 0.1)
	var row := PackedInt32Array()
	var stones := 0
	for x in columns:
		var colour := rng.randi_range(0, colours - 1)
		var roll := rng.randf()
		# Never more than a third of a row in stone: a wall would end the run by
		# arithmetic rather than by play.
		if roll < stone_chance and stones * 3 < columns:
			row.append(Board.STONE)
			stones += 1
		elif roll < stone_chance + ice_chance:
			row.append(Board.make(Board.Kind.ICE, colour))
		else:
			row.append(colour)
	return row


## Seconds between rows right now. It shrinks with every row pushed after the
## opening ones, down to [constant MIN_INTERVAL].
func interval() -> float:
	var pushed := maxi(rows_taken - START_ROWS, 0)
	return maxf(START_INTERVAL * pow(SPEEDUP, pushed), MIN_INTERVAL)


## The speed level, counted from 1.
func level() -> int:
	@warning_ignore("integer_division")
	return maxi(rows_taken - START_ROWS, 0) / ROWS_PER_LEVEL + 1


## Rows pushed during play: the opening rows do not count.
func rows_survived() -> int:
	return maxi(rows_taken - START_ROWS, 0)


## Moves the clock on. A freeze is spent before the countdown resumes, and any
## delta left over once it runs out still counts. Returns true when a row is
## due; the caller takes it with [method next_row] when the board can accept it.
func tick(delta: float) -> bool:
	var step := maxf(delta, 0.0)
	if freeze_left > 0.0:
		var spent := minf(freeze_left, step)
		freeze_left -= spent
		step -= spent
	time_to_row = maxf(time_to_row - step, 0.0)
	return is_due()


## True once the countdown has run out and no freeze is holding it.
func is_due() -> bool:
	return time_to_row <= 0.0 and freeze_left <= 0.0


## Hands out the next row and restarts the countdown at the new, shorter
## interval.
func next_row() -> PackedInt32Array:
	var row := plan_row(seed_value, rows_taken, width)
	rows_taken += 1
	time_to_row = interval()
	return row


## Holds the rise for [param seconds] more, up to [constant MAX_FREEZE] banked.
func freeze(seconds: float) -> void:
	if seconds > 0.0:
		freeze_left = minf(freeze_left + seconds, MAX_FREEZE)


## The freeze a pop earns: some for each link after the first, a little for a
## group big enough to leave a special, nothing for a plain pop.
static func freeze_for(result: PopResult) -> float:
	if result == null:
		return 0.0
	var earned := float(maxi(result.chain() - 1, 0)) * FREEZE_PER_LINK
	if result.made_special():
		earned += FREEZE_PER_SPECIAL
	return earned


## How far the countdown has run, 0.0 (just pushed) to 1.0 (due), for the HUD's
## bar.
func pressure() -> float:
	var span := interval()
	if span <= 0.0:
		return 1.0
	return clampf(1.0 - time_to_row / span, 0.0, 1.0)
