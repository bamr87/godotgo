class_name SectorValidator
extends RefCounted
## Proves a sector can be finished, from its text alone.
##
## A platforming course that cannot be completed looks exactly like one that
## can, right up to the jump that is a metre too far. So every shipped sector is
## run through this in the test suite, and so is a deliberately broken one.
##
## The proof has four parts, each a problem the report can name:
## [br]1. [b]Reach.[/b] Standable cells are nodes; an edge exists where the
## [MoveEnvelope] says the player can get from one to the other by walking,
## dropping, jumping, double jumping, dashing, riding a platform, leaving a jump
## pad or leaving a boost strip, with safety margins on both height and
## distance. Every orb and the gate must be reachable from the spawn.
## [br]2. [b]Order.[/b] Drops are one-way, so reachability alone is not enough:
## there must be an order that collects every orb, and the gate must be
## reachable from the last one.
## [br]3. [b]Escape.[/b] The last orb starts the hazard climbing. Whichever orb
## a player could take last, a route from it to the gate must stay above the
## hazard for someone moving at [constant PACE] of running speed and waiting a
## whole cycle for every platform.
## [br]4. [b]Clock.[/b] That same unhurried player must finish the whole sector
## inside the time limit, and the medal times must be attainable.
##
## All of it is conservative on purpose. A sector this accepts may be easier
## than the numbers suggest; it will not be impossible.

## Fraction of a jump's true height the validator will rely on.
const RISE_SAFETY := 0.85
## Fraction of a jump's true distance the validator will rely on.
const REACH_SAFETY := 0.8
## The stated pace: the fraction of running speed the escape and the clock are
## proven against.
const PACE := 0.7
## Seconds added to every jump for lining it up.
const JUMP_OVERHEAD := 0.35
## Metres of air there must be between a node and the hazard on arrival.
const HAZARD_CLEARANCE := 0.5
## Fraction of the time limit the unhurried route may use.
const CLOCK_SHARE := 0.75
## The gold medal must leave at least this fraction of the unhurried route time
## to play with, or nobody could earn it.
const GOLD_SHARE := 0.5
## No single move is credited with carrying further than this many cells, which
## also bounds the work of building the graph.
const MAX_WINDOW := 9
## A time that means "cannot be reached".
const INF_TIME := 1.0e12

var _def: SectorDef
var _envelope: MoveEnvelope
var _nodes: Array[Vector2i] = []
var _index: Dictionary[Vector2i, int] = {}
var _edges: Array[Array] = []
var _mover_partner: Dictionary[Vector2i, Vector2i] = {}
var _max_reach := 0.0


## Checks [param def] against [param envelope] and returns a report:
## [codeblock]
## {
##     "ok": bool,
##     "problems": PackedStringArray,   # empty when ok
##     "nodes": int,                    # standable cells
##     "reachable": int,                # of them, how many the spawn can reach
##     "order": Array[Vector2i],        # the quickest order to take the orbs in
##     "route_time": float,             # seconds for it at the stated pace
##     "escape_margin": float,          # least air over the hazard at the gate
##     "escape_time": float,            # longest escape among possible last orbs
## }
## [/codeblock]
static func validate(def: SectorDef, envelope: MoveEnvelope) -> Dictionary:
	var validator := SectorValidator.new()
	return validator._run(def, envelope)


## Seconds for an edge from [param from] to [param to], or -1.0 when the move is
## outside the envelope. Exposed so a test can ask about one jump at a time.
static func move_time(
	def: SectorDef, envelope: MoveEnvelope, from: Vector2i, to: Vector2i
) -> float:
	var validator := SectorValidator.new()
	validator._prepare(def, envelope)
	return validator._edge_time(from, to)


func _run(def: SectorDef, envelope: MoveEnvelope) -> Dictionary:
	var report := {
		"ok": false,
		"problems": PackedStringArray(),
		"nodes": 0,
		"reachable": 0,
		"order": [] as Array[Vector2i],
		"route_time": 0.0,
		"escape_margin": 0.0,
		"escape_time": 0.0,
	}
	var problems := PackedStringArray()
	if not def.is_valid():
		problems.append_array(def.errors)
		report["problems"] = problems
		return report
	_prepare(def, envelope)
	_build_graph()
	report["nodes"] = _nodes.size()

	var from_spawn := _times_from(def.spawn, false)
	var reachable := 0
	for seconds: float in from_spawn:
		if seconds < INF_TIME:
			reachable += 1
	report["reachable"] = reachable
	for orb in def.orbs:
		if from_spawn[_index[orb]] >= INF_TIME:
			problems.append("the orb at %s cannot be reached from the spawn" % _name(orb))
	if from_spawn[_index[def.gate]] >= INF_TIME:
		problems.append("the gate at %s cannot be reached from the spawn" % _name(def.gate))
	if problems.is_empty():
		_check_order_escape_and_clock(from_spawn, report, problems)
	report["problems"] = problems
	report["ok"] = problems.is_empty()
	return report


func _prepare(def: SectorDef, envelope: MoveEnvelope) -> void:
	_def = def
	_envelope = envelope
	_nodes.clear()
	_index.clear()
	_mover_partner.clear()
	for z in def.depth:
		for x in def.width:
			var cell := Vector2i(x, z)
			if def.is_standable(cell):
				_index[cell] = _nodes.size()
				_nodes.append(cell)
	for mover in def.movers:
		_mover_partner[mover["from"]] = mover["to"]
		_mover_partner[mover["to"]] = mover["from"]
	# The furthest any single move can carry: a pad launch or a boosted double
	# jump with a dash, falling the whole height of the sector.
	var fastest := maxf(_envelope.sprint_speed, _envelope.boost_speed)
	var longest_fall := _envelope.double_air_time(-_tallest() * SectorDef.STEP, _pad_velocity())
	_max_reach = longest_fall * fastest + _envelope.dash_distance


func _tallest() -> int:
	var tallest := 0
	for level in _def.heights:
		tallest = maxi(tallest, level)
	return tallest


func _pad_velocity() -> float:
	var height := _def.pad_height * SectorDef.BIG_PAD_FACTOR
	return maxf(_envelope.launch_velocity(height), _envelope.jump_velocity)


func _build_graph() -> void:
	_edges.clear()
	var window := mini(ceili(_max_reach / SectorDef.CELL) + 1, MAX_WINDOW)
	for from in _nodes:
		var out: Array = []
		for dz in range(-window, window + 1):
			for dx in range(-window, window + 1):
				if dx == 0 and dz == 0:
					continue
				var to := from + Vector2i(dx, dz)
				if not _index.has(to):
					continue
				var seconds := _edge_time(from, to)
				if seconds >= 0.0:
					out.append([_index[to], seconds])
		_edges.append(out)


# The quickest allowed way from one cell to another, or -1.0.
func _edge_time(from: Vector2i, to: Vector2i) -> float:
	if not _def.is_standable(from) or not _def.is_standable(to) or from == to:
		return -1.0
	var best := -1.0
	for seconds: float in [
		_ride_time(from, to),
		_walk_time(from, to),
		_jump_time(from, to),
		_pad_time(from, to),
		_boost_time(from, to),
	]:
		if seconds >= 0.0 and (best < 0.0 or seconds < best):
			best = seconds
	return best


func _ride_time(from: Vector2i, to: Vector2i) -> float:
	if _mover_partner.get(from, Vector2i(-1, -1)) != to:
		return -1.0
	# Worst case: the platform has just left, so wait for it to come back and
	# then ride it across. That is one whole cycle.
	return Mover.period_for(_def.cell_center(from), _def.cell_center(to))


func _walk_time(from: Vector2i, to: Vector2i) -> float:
	var step := (to - from).abs()
	if step.x + step.y != 1:
		return -1.0
	# Stepping onto or off a platform's end is a jump, because the platform may
	# not be there; walking is for solid ground at the same level or lower.
	if _def.is_mover_end(from) or _def.is_mover_end(to):
		return -1.0
	if _def.level_at(to) > _def.level_at(from):
		return -1.0
	return SectorDef.CELL / _pace_speed()


func _jump_time(from: Vector2i, to: Vector2i) -> float:
	var rise := _def.top_y(to) - _def.top_y(from)
	var gap := _gap(from, to)
	var speed := _envelope.sprint_speed
	if not _clear_between(from, to, maxf(_def.top_y(from), _def.top_y(to))):
		return -1.0
	var overhead := -1.0
	if _covers(rise, gap, speed, false, false):
		overhead = JUMP_OVERHEAD
	elif _covers(rise, gap, speed, true, false):
		overhead = JUMP_OVERHEAD * 1.5
	elif _covers(rise, gap, speed, true, true):
		overhead = JUMP_OVERHEAD * 2.0
	if overhead < 0.0:
		return -1.0
	return _centre_distance(from, to) / _pace_speed() + overhead


func _covers(rise: float, gap: float, speed: float, double: bool, dash: bool) -> bool:
	var limit := _envelope.double_jump_apex() if double else _envelope.jump_apex()
	if rise > limit * RISE_SAFETY:
		return false
	var carried := _envelope.reach(rise, speed, double, dash)
	return carried >= 0.0 and carried * REACH_SAFETY >= gap


func _pad_time(from: Vector2i, to: Vector2i) -> float:
	var height := _def.pad_height_at(from)
	if height <= 0.0:
		return -1.0
	var rise := _def.top_y(to) - _def.top_y(from)
	var velocity := _envelope.launch_velocity(height)
	# A pad refreshes the double jump, so the flight may end with one.
	var ceiling := height + _envelope.apex(_envelope.double_jump_velocity)
	if rise > ceiling * RISE_SAFETY:
		return -1.0
	var seconds := _envelope.air_time(rise, velocity)
	if seconds < 0.0:
		seconds = _envelope.double_air_time(rise, velocity)
	if seconds < 0.0:
		return -1.0
	if seconds * _envelope.run_speed * REACH_SAFETY < _gap(from, to):
		return -1.0
	if not _clear_between(from, to, _def.top_y(from) + height * RISE_SAFETY):
		return -1.0
	return seconds


func _boost_time(from: Vector2i, to: Vector2i) -> float:
	if not _def.boosts.has(from):
		return -1.0
	var push := Vector2(_def.boosts[from])
	var heading := Vector2(to - from).normalized()
	# A strip only helps along its own arrow.
	if heading.dot(push) < 0.9:
		return -1.0
	var rise := _def.top_y(to) - _def.top_y(from)
	var gap := _gap(from, to)
	# Speed off a strip survives the jump, so it stretches a single or a double
	# jump alike. No dash on top: that would be crediting two tricks at once.
	var single := _covers(rise, gap, _envelope.boost_speed, false, false)
	if not single and not _covers(rise, gap, _envelope.boost_speed, true, false):
		return -1.0
	if not _clear_between(from, to, maxf(_def.top_y(from), _def.top_y(to))):
		return -1.0
	var overhead := JUMP_OVERHEAD if single else JUMP_OVERHEAD * 1.5
	return _centre_distance(from, to) / _envelope.boost_speed + overhead


func _pace_speed() -> float:
	return _envelope.run_speed * PACE


# Metres of open air between the nearest edges of two cells.
func _gap(from: Vector2i, to: Vector2i) -> float:
	var step := (to - from).abs()
	var across := maxf(float(step.x) - 1.0, 0.0) * SectorDef.CELL
	var along := maxf(float(step.y) - 1.0, 0.0) * SectorDef.CELL
	return Vector2(across, along).length()


func _centre_distance(from: Vector2i, to: Vector2i) -> float:
	return Vector2(to - from).length() * SectorDef.CELL


# True when no column between the two cells stands above [param ceiling]. A
# straight line is sampled twice per cell, which is enough to visit every cell
# the line passes through or clips.
func _clear_between(from: Vector2i, to: Vector2i, ceiling: float) -> bool:
	var steps := maxi(absi(to.x - from.x), absi(to.y - from.y)) * 2
	for i in range(1, steps):
		var at := Vector2(from).lerp(Vector2(to), float(i) / float(steps))
		var cell := Vector2i(roundi(at.x), roundi(at.y))
		if cell == from or cell == to or not _def.is_ground(cell):
			continue
		if _def.top_y(cell) > ceiling + 0.01:
			return false
	return true


# Dijkstra from [param start]. With [param rising] the hazard is climbing from
# the moment of departure, and a node may only be entered while it still has
# [constant HAZARD_CLEARANCE] of air under it. Arriving earlier is never worse,
# so the usual algorithm stays correct with that extra test.
func _times_from(start: Vector2i, rising: bool) -> PackedFloat64Array:
	var times := PackedFloat64Array()
	times.resize(_nodes.size())
	times.fill(INF_TIME)
	var done := PackedByteArray()
	done.resize(_nodes.size())
	var frontier: Array[int] = [_index[start]]
	times[_index[start]] = 0.0
	while not frontier.is_empty():
		var pick := 0
		for i in range(1, frontier.size()):
			if times[frontier[i]] < times[frontier[pick]]:
				pick = i
		var node := frontier[pick]
		frontier.remove_at(pick)
		if done[node] == 1:
			continue
		done[node] = 1
		for edge: Array in _edges[node]:
			var next: int = edge[0]
			var arrival: float = times[node] + float(edge[1])
			if arrival >= times[next]:
				continue
			if rising and not _above_hazard(_nodes[next], arrival):
				continue
			if times[next] >= INF_TIME:
				frontier.append(next)
			times[next] = arrival
	return times


func _hazard_at(seconds: float) -> float:
	return _def.hazard_start + _def.hazard_speed * maxf(seconds - _def.hazard_delay, 0.0)


func _above_hazard(cell: Vector2i, seconds: float) -> bool:
	return _def.top_y(cell) >= _hazard_at(seconds) + HAZARD_CLEARANCE


func _check_order_escape_and_clock(
	from_spawn: PackedFloat64Array, report: Dictionary, problems: PackedStringArray
) -> void:
	var orbs := _def.orbs
	var count := orbs.size()
	var between: Array[PackedFloat64Array] = []
	for orb in orbs:
		between.append(_times_from(orb, false))
	# best[mask][i]: the least time to have collected exactly the orbs in mask,
	# standing on orb i. The classic subset walk, small because a sector has a
	# handful of orbs.
	var full := (1 << count) - 1
	var best: Array[PackedFloat64Array] = []
	var came_from: Array[PackedInt32Array] = []
	for mask in full + 1:
		var row := PackedFloat64Array()
		row.resize(count)
		row.fill(INF_TIME)
		best.append(row)
		var back := PackedInt32Array()
		back.resize(count)
		back.fill(-1)
		came_from.append(back)
	for i in count:
		best[1 << i][i] = from_spawn[_index[orbs[i]]]
	for mask in range(1, full + 1):
		for i in count:
			if best[mask][i] >= INF_TIME:
				continue
			for j in count:
				if mask & (1 << j) != 0:
					continue
				var leg: float = between[i][_index[orbs[j]]]
				if leg >= INF_TIME:
					continue
				var next := mask | (1 << j)
				if best[mask][i] + leg < best[next][j]:
					best[next][j] = best[mask][i] + leg
					came_from[next][j] = i

	var quickest := INF_TIME
	var quickest_last := -1
	var worst_margin := INF_TIME
	var longest_escape := 0.0
	var any_last := false
	for i in count:
		if best[full][i] >= INF_TIME:
			continue
		any_last = true
		var escape: float = _times_from(orbs[i], true)[_index[_def.gate]]
		if escape >= INF_TIME:
			problems.append(
				(
					"taking the orb at %s last leaves no way to the gate ahead of the hazard"
					% _name(orbs[i])
				)
			)
			continue
		worst_margin = minf(worst_margin, _def.top_y(_def.gate) - _hazard_at(escape))
		longest_escape = maxf(longest_escape, escape)
		if best[full][i] + escape < quickest:
			quickest = best[full][i] + escape
			quickest_last = i
	if not any_last:
		problems.append("no order collects every orb: a drop cuts some of them off")
		return
	if quickest_last < 0:
		return
	report["order"] = _order(came_from, full, quickest_last)
	report["route_time"] = quickest
	report["escape_margin"] = worst_margin
	report["escape_time"] = longest_escape
	if quickest > _def.time_limit * CLOCK_SHARE:
		problems.append(
			(
				"the unhurried route takes %.0f s, more than %.0f%% of the %.0f s limit"
				% [quickest, CLOCK_SHARE * 100.0, _def.time_limit]
			)
		)
	if _def.time_limit - _def.gold < quickest * GOLD_SHARE:
		problems.append(
			(
				"gold needs the sector done in %.0f s, under half the unhurried %.0f s"
				% [_def.time_limit - _def.gold, quickest]
			)
		)


func _order(came_from: Array[PackedInt32Array], full: int, last: int) -> Array[Vector2i]:
	var order: Array[Vector2i] = []
	var mask := full
	var at := last
	while at >= 0:
		order.push_front(_def.orbs[at])
		var previous := came_from[mask][at]
		mask &= ~(1 << at)
		at = previous
	return order


func _name(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]
