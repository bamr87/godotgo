extends Session
## Orb Run's session, registered in project.godot as the autoload [code]Game[/code].
##
## A round has two acts. In the [b]heist[/b] every orb is one unit of the
## framework's objective, and collecting the last one is what opens the exit:
## [signal Session.objective_reached] gates the scene. That same moment starts
## the [b]escape[/b]: the hazard under the sector begins to climb, and the round
## is only won at the gate.
##
## The hazard's height lives here, not on the mesh that draws it, because
## "the hazard reached your checkpoint" is a rule, and rules must stay testable
## with no node in the tree. The scene reads [member hazard_height] and draws.
##
## Getting hurt is one rule with two faces:
## [br]- A hazard in the course (a laser, a turret's shot, a live floor panel)
## costs [constant HIT_PENALTY] seconds and returns the player to the last
## checkpoint. If that checkpoint is already under the hazard there is nowhere
## to send them, so they keep their footing and only lose the time.
## [br]- Touching the hazard itself (falling into it, or being caught by it)
## costs [constant FALL_PENALTY] seconds and returns the player to the last
## checkpoint. If that checkpoint is under the hazard the round is lost.

## Emitted when the heist becomes the escape, and when a new round resets it.
signal phase_changed(phase: Phase)
## Emitted whenever [member hazard_height] changes.
signal hazard_changed(height: float)
## Emitted for every hit that counted, with what happened next.
signal player_hit(kind: StringName, result: HitResult)
## Emitted when a different checkpoint becomes the one to return to.
signal checkpoint_changed(index: int)

enum Phase { HEIST, ESCAPE }
enum Medal { NONE, BRONZE, SILVER, GOLD }
## What [method take_hit] decided.
enum HitResult {
	## Not playing, or still inside the grace period after the last hit.
	IGNORED,
	## Time lost; the scene should put the player back on the checkpoint.
	RESPAWN,
	## Time lost; the checkpoint is submerged, so the player stays where they are.
	STAGGER,
	## The round is over: caught by the hazard with no checkpoint above it, or
	## the penalty used up the clock.
	LOST,
}

## Score awarded for each orb.
const POINTS_PER_ORB := 100
## Bonus per whole second left on the clock when the gate is reached.
const POINTS_PER_SECOND_LEFT := 5
## Seconds lost to a laser, a turret's shot or a live panel.
const HIT_PENALTY := 4.0
## Seconds lost to touching the hazard.
const FALL_PENALTY := 3.0
## Seconds after a hit during which another one is ignored, so a respawn can
## never be answered with a second hit before the player has moved.
const GRACE_SECONDS := 1.2
## Metres of air a checkpoint needs above the hazard to still be usable.
const CHECKPOINT_CLEARANCE := 0.3
## [signal Session.lost] reason: caught by the hazard with nowhere to return to.
const REASON_ENGULFED := "engulfed"
const HIT_LASER := &"laser"
const HIT_SHOT := &"shot"
const HIT_SHOCK := &"shock"
## Touching the hazard plane: a fall in the heist, being caught in the escape.
const HIT_HAZARD := &"hazard"
const MEDAL_NAMES: Dictionary[Medal, String] = {
	Medal.NONE: "No medal",
	Medal.BRONZE: "Bronze",
	Medal.SILVER: "Silver",
	Medal.GOLD: "Gold",
}

## Which sector the main scene should build. -1 means "the next one not yet
## beaten". It is navigation, not a round counter, so [method reset] keeps it:
## restarting a sector reloads the scene and must come back to the same one.
var sector_index := -1
## Which act the round is in.
var phase := Phase.HEIST
## World height of the hazard's surface.
var hazard_height := -6.0
## Where the hazard rests during the heist.
var hazard_start := -6.0
## Metres per second it climbs during the escape.
var hazard_speed := 0.5
## Seconds between the last orb and the climb starting.
var hazard_delay := 2.0
## Seconds since the escape began.
var escape_elapsed := 0.0
## Seconds left needed for gold; 0 disables medals above bronze.
var gold_time := 0.0
## Seconds left needed for silver.
var silver_time := 0.0
## The checkpoint a hit returns the player to. 0 is the spawn.
var checkpoint_index := 0
## World height of that checkpoint's floor.
var checkpoint_height := 0.0
## Hits that counted this round.
var hits := 0

var _grace := 0.0


## Begins a round. [param goal_value] is the number of orbs.
func start(goal_value: int = 0, limit: float = 0.0) -> void:
	_clear_round()
	super(goal_value, limit)
	phase_changed.emit(phase)
	hazard_changed.emit(hazard_height)


## Begins a round of [param def]: its hazard, its medal times, its orb count
## and its clock. [param spawn_height] is the floor the player starts on, which
## is checkpoint 0.
func start_sector(def: SectorDef, spawn_height: float = 0.0) -> void:
	hazard_start = def.hazard_start
	hazard_speed = def.hazard_speed
	hazard_delay = def.hazard_delay
	gold_time = def.gold
	silver_time = def.silver
	start(def.orbs.size(), def.time_limit)
	checkpoint_height = spawn_height


## Records one orb. The last one starts the escape. Returns false when no round
## is in progress.
func collect_orb() -> bool:
	if not advance():
		return false
	add_score(POINTS_PER_ORB)
	if objective_complete() and phase == Phase.HEIST:
		phase = Phase.ESCAPE
		escape_elapsed = 0.0
		phase_changed.emit(phase)
	return true


## Advances the clock, the grace period and, during the escape, the hazard.
func tick(delta: float) -> void:
	super(delta)
	if not is_playing():
		return
	_grace = maxf(_grace - delta, 0.0)
	if phase != Phase.ESCAPE:
		return
	escape_elapsed += delta
	if escape_elapsed > hazard_delay:
		hazard_height += hazard_speed * minf(delta, escape_elapsed - hazard_delay)
		hazard_changed.emit(hazard_height)


## Makes [param index] the checkpoint to return to. During the heist the last
## one touched wins, so a player exploring a far corner returns near it. During
## the escape a lower checkpoint is refused: nobody should trade a safe floor
## for one closer to the hazard by brushing past it. Returns true on a change.
func set_checkpoint(index: int, height: float) -> bool:
	if not is_playing() or index == checkpoint_index:
		return false
	if phase == Phase.ESCAPE and height < checkpoint_height:
		return false
	checkpoint_index = index
	checkpoint_height = height
	checkpoint_changed.emit(index)
	return true


## True when the current checkpoint no longer has air above the hazard.
func checkpoint_submerged() -> bool:
	return checkpoint_height < hazard_height + CHECKPOINT_CLEARANCE


## True during the grace period after a hit.
func is_invulnerable() -> bool:
	return _grace > 0.0


## Applies one hit of [param kind] (one of the HIT constants) and says what the
## scene should do about it. See the class description for the rule.
func take_hit(kind: StringName) -> HitResult:
	if not is_playing() or is_invulnerable():
		return HitResult.IGNORED
	hits += 1
	_grace = GRACE_SECONDS
	var by_hazard := kind == HIT_HAZARD
	var result := HitResult.RESPAWN
	if checkpoint_submerged():
		result = HitResult.LOST if by_hazard else HitResult.STAGGER
	if time_limit > 0.0:
		time_left = maxf(time_left - (FALL_PENALTY if by_hazard else HIT_PENALTY), 0.0)
		_emit_time()
	if result == HitResult.LOST:
		lose(REASON_ENGULFED)
	elif time_limit > 0.0 and time_left <= 0.0:
		result = HitResult.LOST
		lose(REASON_TIME)
	player_hit.emit(kind, result)
	return result


## Ends the round as a win, adding the time bonus first. Refused until every
## orb is collected: the gate is shut during the heist.
func reach_exit() -> bool:
	if not is_playing() or not objective_complete():
		return false
	add_score(int(time_left) * POINTS_PER_SECOND_LEFT)
	return win()


## The medal [param seconds_left] on the clock at the gate would earn.
func medal_for(seconds_left: float) -> Medal:
	if gold_time > 0.0 and seconds_left >= gold_time:
		return Medal.GOLD
	if silver_time > 0.0 and seconds_left >= silver_time:
		return Medal.SILVER
	return Medal.BRONZE


## The medal the round is on pace for right now.
func medal_pace() -> Medal:
	return medal_for(time_left)


## Metres between [param height] and the hazard's surface; negative when under.
func hazard_gap(height: float) -> float:
	return height - hazard_height


## The round summary, with Orb Run's own vocabulary added.
func summary() -> Dictionary:
	var result := super()
	result["sector"] = sector_index
	result["hits"] = hits
	result["medal"] = medal_for(time_left)
	return result


## Clears Orb Run's counters alongside the framework's. [member sector_index]
## is kept on purpose.
func reset() -> void:
	hazard_start = -6.0
	hazard_speed = 0.5
	hazard_delay = 2.0
	gold_time = 0.0
	silver_time = 0.0
	_clear_round()
	super()


## Extra fields for the screenshot driver's [code]state[/code] step.
func debug_state() -> Dictionary:
	return {
		"sector": sector_index,
		"phase": Phase.keys()[phase],
		"hazard": snappedf(hazard_height, 0.01),
		"checkpoint": checkpoint_index,
		"hits": hits,
		"medal_pace": MEDAL_NAMES[medal_pace()],
	}


func _clear_round() -> void:
	phase = Phase.HEIST
	hazard_height = hazard_start
	escape_elapsed = 0.0
	checkpoint_index = 0
	checkpoint_height = 0.0
	hits = 0
	_grace = 0.0
