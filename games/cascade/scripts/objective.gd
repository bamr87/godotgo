class_name Objective
extends RefCounted
## What a Journey level asks for, and how far one pop moves towards it.
##
## A level states its objective as a small dictionary; this turns it into a
## target number for the board in front of it and reads progress out of a
## [PopResult]. Because both are plain arithmetic the session, the solver and
## the HUD all ask the same object and cannot disagree about whether a level has
## been beaten.
##
## [codeblock]
## var objective := Objective.from_dict({"type": "stones"}, board)
## objective.target                # every stone on that board
## objective.gain(board.pop(cell)) # stones this pop broke
## [/codeblock]

## Reach a score. The target is the score.
const SCORE := &"score"
## Break every stone. The target is how many the board starts with.
const STONES := &"stones"
## Clear a number of tiles. Given as [code]target[/code], or as a
## [code]ratio[/code] of the tiles the board starts with.
const CLEAR := &"clear"
## Collect tiles of one colour. Needs [code]colour[/code] and [code]target[/code].
const COLLECT := &"collect"
## Leave nothing on the board at all.
const CLEAR_ALL := &"clear_all"
## Every type, for validating a level table.
const TYPES: Array[StringName] = [SCORE, STONES, CLEAR, COLLECT, CLEAR_ALL]
## What the tile colours are called, by colour index.
const COLOUR_NAMES: Array[String] = ["red", "blue", "green", "gold", "violet"]
## Paid per unused move when a level is won, so finishing early is worth
## something and every extra pop after the target has a price.
const MOVE_BONUS := 30
## Paid for leaving nothing on the board.
const PERFECT_BONUS := 500
## A won board left with at most this many tiles earns a near-clear bonus;
## more than this and it earns nothing extra.
const NEAR_CLEAR_MAX := 5
## Paid per tile of headroom under [constant NEAR_CLEAR_MAX]: one stranded tile
## pays the most (half a perfect clear), [constant NEAR_CLEAR_MAX] pay one step.
const NEAR_CLEAR_STEP := 50

## One of the type constants.
var type := SCORE
## The number [method gain] has to add up to.
var target := 1
## Colour index a [constant COLLECT] objective counts. -1 otherwise.
var colour := -1


## Builds the objective a level table entry describes, sized for [param board].
## A missing or unknown type falls back to a score target, so a typo makes a
## dull level rather than an unbeatable one; the level tests catch the typo.
static func from_dict(data: Dictionary, board: Board) -> Objective:
	var objective := Objective.new()
	var named := StringName(str(data.get("type", SCORE)))
	objective.type = named if TYPES.has(named) else SCORE
	objective.colour = int(data.get("colour", -1))
	match objective.type:
		STONES:
			objective.target = board.count_kind(Board.Kind.STONE)
		CLEAR_ALL:
			objective.target = board.remaining()
		CLEAR:
			if data.has("ratio"):
				var tiles := board.remaining() - board.count_kind(Board.Kind.STONE)
				objective.target = ceili(float(tiles) * clampf(float(data["ratio"]), 0.0, 1.0))
			else:
				objective.target = int(data.get("target", 1))
		_:
			objective.target = int(data.get("target", 1))
	# Never zero: Session.objective_complete() needs something to compare with.
	objective.target = maxi(objective.target, 1)
	return objective


## How far [param result] moves this objective.
func gain(result: PopResult) -> int:
	if result == null:
		return 0
	var gained := result.score
	match type:
		STONES:
			gained = result.stones
		CLEAR:
			gained = result.tiles
		COLLECT:
			var counted := colour >= 0 and colour < result.by_colour.size()
			gained = result.by_colour[colour] if counted else 0
		CLEAR_ALL:
			gained = result.net_removed()
	return gained


## The objective as a sentence for the HUD and the level map.
func describe() -> String:
	match type:
		STONES:
			return "Break every stone"
		CLEAR:
			return "Clear %d tiles" % target
		COLLECT:
			return "Collect %d %s" % [target, colour_name(colour)]
		CLEAR_ALL:
			return "Clear the whole board"
	return "Score %d" % target


## A progress readout such as "12 / 40", clamped so it never overshoots.
func progress_text(progress: int) -> String:
	return "%d / %d" % [clampi(progress, 0, target), target]


## What a colour index is called, or "tiles" for one the game has no name for.
## What leaving [param leftover] tiles on a won board pays:
## [code](NEAR_CLEAR_MAX + 1 - leftover) * NEAR_CLEAR_STEP[/code], or 0 outside
## 1..[constant NEAR_CLEAR_MAX]. An empty board is the perfect clear, which has
## its own bonus.
static func near_clear_bonus(leftover: int) -> int:
	if leftover < 1 or leftover > NEAR_CLEAR_MAX:
		return 0
	return (NEAR_CLEAR_MAX + 1 - leftover) * NEAR_CLEAR_STEP


static func colour_name(index: int) -> String:
	if index < 0 or index >= COLOUR_NAMES.size():
		return "tiles"
	return COLOUR_NAMES[index]


## Stars for a finished level: none for a loss, one for meeting the objective,
## and one more for each of the two score thresholds reached.
static func stars_for(score: int, won: bool, two_stars: int, three_stars: int) -> int:
	if not won:
		return 0
	var stars := 1
	if score >= two_stars:
		stars += 1
	if score >= three_stars and three_stars >= two_stars:
		stars += 1
	return stars
