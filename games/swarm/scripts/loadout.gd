class_name Loadout
extends RefCounted
## The ship's build: how many stacks of each upgrade it holds, and every number
## that follows from them.
##
## This is the whole of Swarm's stat maths, and none of it needs a scene. The
## ship asks it how fast to fly, the arena asks it which way the bullets go and
## how hard they hit, and a test asks it the same questions with no tree at
## all. An upgrade that is not in here does nothing.
##
## [codeblock]
## var build := Loadout.new()
## build.add(Upgrades.SPLIT)
## build.shot_directions(Vector2.RIGHT)   # two unit vectors, fanned
## [/codeblock]

## Emitted after every successful [method add].
signal changed

const BASE_FIRE_INTERVAL := 0.2
const BASE_DAMAGE := 1
const BASE_BULLET_SPEED := 620.0
const BASE_MOVE_SPEED := 250.0
const BASE_MAGNET_RADIUS := 80.0
const BASE_DASH_COOLDOWN := 1.6
## Multiplier applied to the fire interval per stack of rapid fire.
const RAPID_FACTOR := 0.85
## Floor on the fire interval, so no build can outrun the bullet pool.
const MIN_FIRE_INTERVAL := 0.07
## Fan angle in degrees between neighbouring bullets of a split shot.
const SPLIT_STEP_DEGREES := 11.0
const CRIT_PER_STACK := 0.12
const CRIT_MULTIPLIER := 3
const VELOCITY_PER_STACK := 0.25
const BLAST_BASE_RADIUS := 34.0
const BLAST_RADIUS_PER_STACK := 14.0
const BLADE_DAMAGE := 2
const NOVA_BASE_INTERVAL := 4.2
const NOVA_INTERVAL_PER_STACK := 0.7
const NOVA_BASE_RADIUS := 110.0
const NOVA_RADIUS_PER_STACK := 22.0
const MAGNET_PER_STACK := 0.6
const THRUSTERS_PER_STACK := 0.12
const DASH_FACTOR := 0.78
## Hull restored by one Field Repair.
const REPAIR_AMOUNT := 2

var _stacks: Dictionary[StringName, int] = {}


## Adds one stack of [param id]. Returns false, changing nothing, for an
## unknown upgrade or one already at its limit. An instant upgrade is accepted
## and not stored: its effect is the caller's to apply.
func add(id: StringName) -> bool:
	if not Upgrades.has(id) or is_maxed(id):
		return false
	if not Upgrades.is_instant(id):
		_stacks[id] = stacks(id) + 1
	changed.emit()
	return true


## Stacks of [param id] held. 0 for one never taken.
func stacks(id: StringName) -> int:
	return int(_stacks.get(id, 0))


## True once [param id] can take no more stacks.
func is_maxed(id: StringName) -> bool:
	return stacks(id) >= Upgrades.max_stacks(id)


## Stacks held across every upgrade.
func total() -> int:
	var sum := 0
	for count: int in _stacks.values():
		sum += count
	return sum


## The upgrades held, in catalogue order, for the HUD.
func owned() -> Array[StringName]:
	var out: Array[StringName] = []
	for id in Upgrades.ids():
		if stacks(id) > 0:
			out.append(id)
	return out


## The upgrades that could still be offered: everything not maxed and not in
## [param excluded], in catalogue order.
func available(excluded: Array[StringName] = []) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in Upgrades.ids():
		if not is_maxed(id) and not excluded.has(id):
			out.append(id)
	return out


## Draws up to [param count] different upgrades from [method available],
## weighted by [method Upgrades.weight]. The same [Rng] state and the same
## build always give the same cards. Fewer than [param count] come back when
## fewer are left to offer.
func draw(rng: Rng, count: int, excluded: Array[StringName] = []) -> Array[StringName]:
	var pool := available(excluded)
	var out: Array[StringName] = []
	while out.size() < count and not pool.is_empty():
		var weights: Array = []
		for id in pool:
			weights.append(Upgrades.weight(id))
		var picked: Variant = rng.weighted_pick(pool, weights)
		if picked == null:
			break
		out.append(picked)
		pool.erase(picked)
	return out


## Seconds between shots while the trigger is held.
func fire_interval() -> float:
	return maxf(BASE_FIRE_INTERVAL * pow(RAPID_FACTOR, stacks(Upgrades.RAPID)), MIN_FIRE_INTERVAL)


## Health a normal hit removes.
func damage() -> int:
	return BASE_DAMAGE + stacks(Upgrades.POWER)


## Bullets fired forwards per shot.
func projectiles() -> int:
	return 1 + stacks(Upgrades.SPLIT)


## Bullets fired backwards per shot.
func rear_projectiles() -> int:
	return stacks(Upgrades.REAR)


## Extra enemies a bullet passes through before it is spent.
func pierce() -> int:
	return stacks(Upgrades.PIERCE)


## Chance, from 0.0 to 1.0, that a shot is a critical one.
func crit_chance() -> float:
	return CRIT_PER_STACK * float(stacks(Upgrades.CRIT))


## Health a critical hit removes.
func crit_damage() -> int:
	return damage() * CRIT_MULTIPLIER


## Bullet speed in pixels per second.
func bullet_speed() -> float:
	return BASE_BULLET_SPEED * (1.0 + VELOCITY_PER_STACK * float(stacks(Upgrades.VELOCITY)))


## Radius of the burst a hit sets off. 0.0 without explosive rounds.
func blast_radius() -> float:
	var count := stacks(Upgrades.BLAST)
	if count == 0:
		return 0.0
	return BLAST_BASE_RADIUS + BLAST_RADIUS_PER_STACK * float(count - 1)


## Health the burst removes from everything else inside it.
func blast_damage() -> int:
	if stacks(Upgrades.BLAST) == 0:
		return 0
	return maxi(1, damage() / 2 + stacks(Upgrades.BLAST) - 1)


## Blades circling the ship.
func blades() -> int:
	return stacks(Upgrades.BLADES)


## Health a blade removes each time it sweeps through an enemy.
func blade_damage() -> int:
	return BLADE_DAMAGE + stacks(Upgrades.POWER) / 2


## Seconds between shockwaves. 0.0 without a nova.
func nova_interval() -> float:
	var count := stacks(Upgrades.NOVA)
	if count == 0:
		return 0.0
	return NOVA_BASE_INTERVAL - NOVA_INTERVAL_PER_STACK * float(count - 1)


## Reach of the shockwave in pixels.
func nova_radius() -> float:
	if stacks(Upgrades.NOVA) == 0:
		return 0.0
	return NOVA_BASE_RADIUS + NOVA_RADIUS_PER_STACK * float(stacks(Upgrades.NOVA) - 1)


## Health the shockwave removes.
func nova_damage() -> int:
	if stacks(Upgrades.NOVA) == 0:
		return 0
	return 1 + stacks(Upgrades.NOVA) + stacks(Upgrades.POWER) / 2


## Distance at which a shard starts flying to the ship.
func magnet_radius() -> float:
	return BASE_MAGNET_RADIUS * (1.0 + MAGNET_PER_STACK * float(stacks(Upgrades.MAGNET)))


## Top flying speed in pixels per second.
func move_speed() -> float:
	return BASE_MOVE_SPEED * (1.0 + THRUSTERS_PER_STACK * float(stacks(Upgrades.THRUSTERS)))


## Hull points added on top of the starting hull.
func bonus_hull() -> int:
	return stacks(Upgrades.PLATING)


## Seconds before the dash is ready again.
func dash_cooldown() -> float:
	return BASE_DASH_COOLDOWN * pow(DASH_FACTOR, stacks(Upgrades.DASH))


## Every direction one pull of the trigger fires in, as unit vectors: the
## forward fan first, centred on [param aim], then the tail gun's fan centred
## on the opposite direction.
func shot_directions(aim: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	if aim.length_squared() <= 0.0:
		return out
	var forward := aim.normalized()
	_append_fan(out, forward, projectiles())
	_append_fan(out, -forward, rear_projectiles())
	return out


func _append_fan(out: PackedVector2Array, centre: Vector2, count: int) -> void:
	var step := deg_to_rad(SPLIT_STEP_DEGREES)
	for i in count:
		out.append(centre.rotated(step * (float(i) - float(count - 1) * 0.5)))
