extends Session
## Gem Grove's session, registered in project.godot as the autoload
## [code]Game[/code].
##
## The framework's [Session] owns the state machine, score, objective counter
## and countdown. This adds the two rules every action RPG starts from: the
## player's hearts, with a short invulnerability window after each hit, and
## collectibles that count towards the objective.

## Emitted whenever [member health] changes, including on [method start].
signal health_changed(health: int, max_health: int)

## Hearts the player starts each round with.
const MAX_HEALTH := 3
## Seconds the player cannot be hurt again after a hit.
const INVULNERABLE_SECONDS := 0.8
## Score awarded for each collectible.
const POINTS_PER_PICKUP := 10

## Levels in play order: level 1 is built in Tiled, level 2 in LDtk.
const LEVELS: Array[String] = ["res://maps/level1.tmx", "res://maps/level2.ldtk"]

var health := MAX_HEALTH
var max_health := MAX_HEALTH
## Index into [constant LEVELS] of the level being played.
var level := 0
var _invulnerable_left := 0.0


func _process(delta: float) -> void:
	super(delta)
	_invulnerable_left = maxf(_invulnerable_left - delta, 0.0)


## Begins a round at full health.
func start(goal_value: int = 0, limit: float = 0.0) -> void:
	health = max_health
	_invulnerable_left = 0.0
	super(goal_value, limit)
	health_changed.emit(health, max_health)


## Returns to [constant Session.State.READY] at full health, back on level 1.
func reset() -> void:
	super()
	health = max_health
	_invulnerable_left = 0.0
	level = 0


## True when [member level] is the last one.
func is_last_level() -> bool:
	return level >= LEVELS.size() - 1


## Moves on to the next level. Returns false on the last one.
func next_level() -> bool:
	if is_last_level():
		return false
	level += 1
	return true


## Takes [param amount] hearts unless the player is still invulnerable from the
## last hit. Losing the last heart ends the round. Returns true if it landed.
func hurt(amount: int = 1) -> bool:
	if not is_playing() or amount <= 0 or is_invulnerable():
		return false
	health = maxi(health - amount, 0)
	_invulnerable_left = INVULNERABLE_SECONDS
	health_changed.emit(health, max_health)
	if health == 0:
		lose(REASON_DEATH)
	return true


## Restores up to [param amount] hearts. Returns false when nothing changed.
func heal(amount: int = 1) -> bool:
	if not is_playing() or amount <= 0 or health >= max_health:
		return false
	health = mini(health + amount, max_health)
	health_changed.emit(health, max_health)
	return true


## True during the window after a hit in which [method hurt] is ignored.
func is_invulnerable() -> bool:
	return _invulnerable_left > 0.0


## Records one collectible: points and a step towards the objective.
func collect() -> bool:
	if not advance():
		return false
	add_score(POINTS_PER_PICKUP)
	return true
