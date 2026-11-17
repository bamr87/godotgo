class_name Boss
extends Enemy
## A boss: an [Enemy] whose states are phases.
##
## A boss moves to its next phase each time its health crosses one of
## [member EnemyStats.phase_thresholds], and each phase runs its own row of
## [constant PATTERNS]: how fast it closes, and which of four attacks it uses.
##
## [br]- a [b]ring[/b]: bullets evenly spaced all the way round, turned a
## little each time so the gaps move;
## [br]- a [b]fan[/b]: a spread aimed at the ship;
## [br]- a [b]spiral[/b]: two opposite streams that sweep round;
## [br]- a [b]summon[/b]: rank-and-file enemies called in beside it.
##
## The patterns are data, the timers are plain floats, and every bullet is a
## [signal Enemy.shot] the arena answers from its pool, so a test can stand a
## boss in an empty tree, step it, and count what it asked for.

## Emitted when the boss enters a phase after its first.
signal phase_changed(boss: Boss, phase: int)
## Emitted when the boss calls for [param count] enemies of [param kind].
signal summoned(boss: Boss, kind: StringName, count: int)

## Prefix of the phase states: [code]phase_1[/code], [code]phase_2[/code], ...
const PHASE_PREFIX := "phase_"

## Per boss kind, one dictionary per phase. Every key is optional:
## [code]speed[/code] scales [member EnemyStats.speed]; [code]ring[/code],
## [code]fan[/code] are bullet counts fired every [code]ring_every[/code],
## [code]fan_every[/code] seconds; [code]spiral_every[/code] is the gap between
## spiral shots and [code]spiral_turn[/code] the degrees it turns per shot;
## [code]summon[/code] names a kind, [code]summon_count[/code] of which arrive
## every [code]summon_every[/code] seconds.
const PATTERNS := {
	&"brood":
	[
		{"speed": 1.0, "ring": 10, "ring_every": 1.7},
		{
			"speed": 1.5,
			"ring": 12,
			"ring_every": 1.25,
			"summon": &"mite",
			"summon_count": 3,
			"summon_every": 5.0,
		},
	],
	&"core":
	[
		{"speed": 1.0, "fan": 5, "fan_every": 1.2},
		{
			"speed": 1.2,
			"spiral_every": 0.12,
			"spiral_turn": 17.0,
			"summon": &"dart",
			"summon_count": 2,
			"summon_every": 6.5,
		},
		{
			"speed": 1.6,
			"ring": 14,
			"ring_every": 1.1,
			"spiral_every": 0.22,
			"spiral_turn": -23.0,
			"summon": &"bomber",
			"summon_count": 2,
			"summon_every": 7.0,
		},
	],
}
## Degrees a fan spans from its first bullet to its last.
const FAN_SPREAD_DEGREES := 50.0

var _phase := 0
var _ring_timer := 0.0
var _fan_timer := 0.0
var _spiral_timer := 0.0
var _summon_timer := 0.0
var _ring_offset := 0.0
var _spiral_angle := 0.0
var _melee_timer := 0.0


## The phase the boss is in, from 1. 0 while it is still spawning.
func phase() -> int:
	return _phase


## How many phases this boss has: one more than its thresholds.
func phase_count() -> int:
	return (stats.phase_thresholds.size() if stats != null else 0) + 1


## The phase a boss with [param fraction] of its health left belongs in.
func phase_for(fraction: float) -> int:
	var wanted := 1
	if stats != null:
		for threshold in stats.phase_thresholds:
			if fraction <= threshold:
				wanted += 1
	return mini(wanted, phase_count())


## The pattern row for [param which] phase of this boss, or an empty
## dictionary when the kind or the phase has none.
func pattern(which: int) -> Dictionary:
	if stats == null or not PATTERNS.has(stats.kind):
		return {}
	var rows: Array = PATTERNS[stats.kind]
	if which < 1 or which > rows.size():
		return {}
	return rows[which - 1]


func _build_states() -> void:
	for i in phase_count():
		state_machine.add_state(_phase_state(i + 1), _phase_update, _phase_enter.bind(i + 1))


func _first_state() -> StringName:
	return _phase_state(1)


# Health crossing a threshold is what moves a boss on. Checked from the damage
# itself rather than polled, so the phase changes on the hit that earned it.
func _after_damage() -> void:
	if not is_solid():
		return
	var wanted := phase_for(health_fraction())
	if wanted > _phase:
		state_machine.transition_to(_phase_state(wanted))


func _phase_state(which: int) -> StringName:
	return StringName("%s%d" % [PHASE_PREFIX, which])


func _phase_enter(which: int) -> void:
	var first := _phase == 0
	_phase = which
	var row := pattern(which)
	# Half an interval before the first volley of a phase: time to read it.
	_ring_timer = float(row.get("ring_every", 0.0)) * 0.5
	_fan_timer = float(row.get("fan_every", 0.0)) * 0.5
	_spiral_timer = 0.6
	_summon_timer = float(row.get("summon_every", 0.0)) * 0.4
	if not first:
		phase_changed.emit(self, which)


func _phase_update(delta: float) -> void:
	var row := pattern(_phase)
	_move(delta, float(row.get("speed", 1.0)))
	if row.has("ring"):
		_ring_timer -= delta
		if _ring_timer <= 0.0:
			_ring_timer = float(row["ring_every"])
			_fire_ring(int(row["ring"]))
	if row.has("fan"):
		_fan_timer -= delta
		if _fan_timer <= 0.0:
			_fan_timer = float(row["fan_every"])
			_fire_fan(int(row["fan"]))
	if row.has("spiral_every"):
		_spiral_timer -= delta
		if _spiral_timer <= 0.0:
			_spiral_timer = float(row["spiral_every"])
			_fire_spiral(float(row.get("spiral_turn", 15.0)))
	if row.has("summon"):
		_summon_timer -= delta
		if _summon_timer <= 0.0:
			_summon_timer = float(row["summon_every"])
			summoned.emit(self, row["summon"], int(row.get("summon_count", 1)))


# Bosses close in slowly and hit on a cooldown while touching, the same rule
# the rank and file follow, folded into the phase so there is one state.
func _move(delta: float, speed_scale: float) -> void:
	var distance := distance_to_target()
	_melee_timer = maxf(_melee_timer - delta, 0.0)
	if distance >= 0.0 and distance <= stats.attack_range:
		_steer(Vector2.ZERO, delta)
		if _melee_timer <= 0.0:
			_melee_timer = stats.attack_cooldown
			attacked.emit(self, stats.attack_damage)
		return
	_steer(_direction_to_target(), delta, speed_scale)


func _fire_ring(count: int) -> void:
	if count <= 0:
		return
	var step := TAU / float(count)
	for i in count:
		_fire(Vector2.RIGHT.rotated(_ring_offset + step * float(i)))
	# Half a step, so the next ring's bullets fly through this one's gaps.
	_ring_offset = fmod(_ring_offset + step * 0.5, TAU)


func _fire_fan(count: int) -> void:
	var centre := _direction_to_target()
	if centre == Vector2.ZERO:
		centre = _heading
	if count <= 1:
		_fire(centre)
		return
	var spread := deg_to_rad(FAN_SPREAD_DEGREES)
	for i in count:
		_fire(centre.rotated(spread * (float(i) / float(count - 1) - 0.5)))


func _fire_spiral(turn_degrees: float) -> void:
	var direction := Vector2.RIGHT.rotated(_spiral_angle)
	_fire(direction)
	_fire(-direction)
	_spiral_angle = fmod(_spiral_angle + deg_to_rad(turn_degrees), TAU)


func _fire(direction: Vector2) -> void:
	shot.emit(global_position + direction * radius() * 0.8, direction, stats.shot_speed)
