class_name WavePlanner
extends RefCounted
## Turns a wave number into the enemies that wave contains, where each comes in
## and when, using the framework's [Rng] so a seed replays a run exactly.
##
## A wave is bought, not counted. Every kind has a price, every wave has a
## budget that grows with the wave number, and the planner spends the budget on
## whatever has been unlocked so far. That is what makes wave 8 feel different
## from wave 2 instead of merely larger: the same budget buys two brutes or a
## dozen mites.
##
## Enemies arrive in squads. Each squad shares an anchor point and a delay, so
## the player reads "a group from the left, then a group from above" rather
## than a uniform scatter all at once.
##
## [method plan] reseeds before every wave with a value derived from
## [member seed_value] and the wave number, so a plan depends on those two
## things alone. Planning wave 7 straight away gives the same answer as
## planning waves 1 to 7 in order.
##
## [codeblock]
## var planner := WavePlanner.new(1234, Rect2(40, 40, 1520, 920))
## var wave := planner.plan(3)
## for i in wave["kinds"].size():
##     spawn_later(wave["kinds"][i], wave["positions"][i], wave["delays"][i])
## [/codeblock]

const KIND_DRONE := &"drone"
const KIND_MITE := &"mite"
const KIND_DART := &"dart"
const KIND_SPITTER := &"spitter"
const KIND_BRUTE := &"brute"
const KIND_SPLITTER := &"splitter"
const KIND_BOMBER := &"bomber"
## The mid-boss.
const KIND_BROOD := &"brood"
## The final boss.
const KIND_CORE := &"core"

## What each rank-and-file kind costs, the first wave it may appear in, and its
## draw weight in that wave. Matches [member EnemyStats.kind] in
## [code]resources/[/code].
const ROSTER := {
	KIND_DRONE: {"cost": 2, "from": 1, "weight": 4.0},
	KIND_MITE: {"cost": 1, "from": 2, "weight": 3.0},
	KIND_DART: {"cost": 3, "from": 3, "weight": 2.5},
	KIND_SPITTER: {"cost": 4, "from": 4, "weight": 2.0},
	KIND_BRUTE: {"cost": 6, "from": 6, "weight": 1.5},
	KIND_SPLITTER: {"cost": 4, "from": 7, "weight": 2.0},
	KIND_BOMBER: {"cost": 3, "from": 8, "weight": 2.0},
}
## Waves that open with a boss, and which one.
const BOSSES := {5: KIND_BROOD, 10: KIND_CORE}
## Odd 32-bit multiplier (the golden-ratio hash constant) that spreads adjacent
## wave numbers across the seed space, so wave 2 is not a near-copy of wave 1.
const WAVE_SALT := 0x9E3779B9

## Base seed for the whole run. Two planners with the same value are
## interchangeable.
var seed_value := 0
## Rectangle spawn points are kept inside.
var bounds := Rect2(0.0, 0.0, 1600.0, 1000.0)
## Budget of wave 1.
var base_budget := 10
## Budget added per wave after the first.
var budget_growth := 6
## Share of a boss wave's budget spent on the boss's escort.
var escort_share := 0.5
## Ceiling on a wave's size, so a long run stays playable and the pools keep up.
var max_count := 40
## Enemies that share one anchor point and one delay.
var squad_size := 5
## Seconds between one squad arriving and the next.
var squad_interval := 2.4
## How far from its squad's anchor an enemy may be placed.
var squad_scatter := 70.0
## Extra draw weight a kind gains per wave after it unlocks, as a fraction of
## its base weight, so newer threats become commoner as the run goes on.
var weight_growth := 0.12

var _rng := Rng.new(0)


func _init(initial_seed: int = 0, arena_bounds: Rect2 = Rect2(0.0, 0.0, 1600.0, 1000.0)) -> void:
	seed_value = initial_seed
	bounds = arena_bounds


## What [param kind] costs. 0 for a boss or an unknown kind.
static func cost_of(kind: StringName) -> int:
	if not ROSTER.has(kind):
		return 0
	return int((ROSTER[kind] as Dictionary)["cost"])


## The summed price of [param kinds], bosses excluded.
static func total_cost(kinds: Array[StringName]) -> int:
	var sum := 0
	for kind in kinds:
		sum += cost_of(kind)
	return sum


## True for the two boss kinds.
static func is_boss(kind: StringName) -> bool:
	return kind == KIND_BROOD or kind == KIND_CORE


## The boss that opens [param wave], or an empty name for an ordinary wave.
func boss_for(wave: int) -> StringName:
	return BOSSES.get(wave, &"")


## What [param wave] may spend on rank-and-file enemies. Waves below 1 get
## nothing, and a boss wave spends only [member escort_share] of its budget.
func budget_for(wave: int) -> int:
	if wave < 1:
		return 0
	var budget := base_budget + budget_growth * (wave - 1)
	if boss_for(wave) != &"":
		return int(float(budget) * escort_share)
	return budget


## Kinds [param wave] may buy, in roster order.
func unlocked(wave: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for kind: StringName in ROSTER:
		if wave >= int((ROSTER[kind] as Dictionary)["from"]):
			out.append(kind)
	return out


## Draw weight of [param kind] in [param wave]. 0.0 before it unlocks.
func weight_for(kind: StringName, wave: int) -> float:
	if not ROSTER.has(kind):
		return 0.0
	var entry: Dictionary = ROSTER[kind]
	var age := wave - int(entry["from"])
	if age < 0:
		return 0.0
	return float(entry["weight"]) * (1.0 + weight_growth * float(age))


## Enemies in [param wave], boss included.
func count_for(wave: int) -> int:
	return (plan(wave)["kinds"] as Array).size()


## The composition of [param wave]:
## [codeblock]
## {"wave": int, "boss": StringName, "kinds": Array[StringName],
##  "positions": PackedVector2Array, "delays": PackedFloat32Array}
## [/codeblock]
## The three arrays are parallel. A boss, when there is one, is entry 0 with no
## delay; everything else is its escort.
func plan(wave: int) -> Dictionary:
	var kinds: Array[StringName] = []
	var positions := PackedVector2Array()
	var delays := PackedFloat32Array()
	var boss := boss_for(wave)
	var budget := budget_for(wave)
	if wave >= 1:
		# Reseeding per wave, not per run, is what decouples a plan from the
		# order the caller asks for it in.
		_rng.reseed(seed_value ^ (wave * WAVE_SALT))
		if boss != &"":
			kinds.append(boss)
			positions.append(_boss_point())
			delays.append(0.0)
		var options := unlocked(wave)
		var anchor := Vector2.ZERO
		var bought := 0
		while kinds.size() < max_count:
			var kind := _buy(options, wave, budget)
			if kind == &"":
				break
			budget -= cost_of(kind)
			if bought % squad_size == 0:
				anchor = _anchor_point()
			kinds.append(kind)
			positions.append(_scatter(anchor))
			# A boss wave holds its escort back a beat, so the boss arrives alone.
			var squad := bought / squad_size + (1 if boss != &"" else 0)
			delays.append(float(squad) * squad_interval)
			bought += 1
	return {"wave": wave, "boss": boss, "kinds": kinds, "positions": positions, "delays": delays}


func _buy(options: Array[StringName], wave: int, budget: int) -> StringName:
	var affordable: Array = []
	var weights: Array = []
	for kind in options:
		if cost_of(kind) <= budget:
			affordable.append(kind)
			weights.append(weight_for(kind, wave))
	if affordable.is_empty():
		return &""
	var picked: Variant = _rng.weighted_pick(affordable, weights)
	return picked if picked != null else &""


func _boss_point() -> Vector2:
	return Vector2(bounds.get_center().x, bounds.position.y + bounds.size.y * 0.22)


func _anchor_point() -> Vector2:
	return _rng.point_in_rect(bounds.grow(-squad_scatter))


func _scatter(anchor: Vector2) -> Vector2:
	var point := anchor + _rng.direction() * _rng.randf_range(0.0, squad_scatter)
	return Vector2(
		clampf(point.x, bounds.position.x, bounds.end.x),
		clampf(point.y, bounds.position.y, bounds.end.y)
	)
