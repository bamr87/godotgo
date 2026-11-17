extends GodotGoTest
## Wave composition: a budget spent on what has been unlocked, in squads, from
## a seed, with a boss on the fifth and tenth wave.

const BOUNDS := Rect2(40.0, 40.0, 1520.0, 920.0)

var _planner: WavePlanner


func before_each() -> void:
	_planner = WavePlanner.new(1234, BOUNDS)


func test_the_same_seed_plans_the_same_wave() -> void:
	var twin := WavePlanner.new(1234, BOUNDS)
	for wave in [1, 4, 5, 9, 10]:
		assert_eq(_planner.plan(wave), twin.plan(wave), "wave %d" % wave)


func test_a_different_seed_plans_a_different_wave() -> void:
	var other := WavePlanner.new(4321, BOUNDS)
	assert_ne(_planner.plan(6)["positions"], other.plan(6)["positions"])


func test_planning_a_wave_directly_matches_planning_up_to_it() -> void:
	var walked := WavePlanner.new(1234, BOUNDS)
	for wave in range(1, 8):
		walked.plan(wave)
	assert_eq(_planner.plan(8), walked.plan(8))
	assert_eq(_planner.plan(3), walked.plan(3), "and going back gives the same answer too")


func test_the_three_arrays_are_always_parallel() -> void:
	for wave in range(1, 13):
		var plan := _planner.plan(wave)
		var count := (plan["kinds"] as Array).size()
		assert_true(count > 0, "wave %d is empty" % wave)
		assert_eq((plan["positions"] as PackedVector2Array).size(), count)
		assert_eq((plan["delays"] as PackedFloat32Array).size(), count)
		assert_eq(plan["wave"], wave)
		assert_eq(_planner.count_for(wave), count)


func test_a_wave_below_one_is_empty() -> void:
	assert_eq((_planner.plan(0)["kinds"] as Array).size(), 0)
	assert_eq(_planner.budget_for(0), 0)
	assert_eq(_planner.count_for(-3), 0)


func test_a_wave_never_overspends_and_never_leaves_enough_to_buy_more() -> void:
	for wave in range(1, 13):
		var kinds := _rank_and_file(_planner.plan(wave))
		var spent := WavePlanner.total_cost(kinds)
		var budget := _planner.budget_for(wave)
		assert_true(spent <= budget, "wave %d spent %d of %d" % [wave, spent, budget])
		var cheapest := 999
		for kind in _planner.unlocked(wave):
			cheapest = mini(cheapest, WavePlanner.cost_of(kind))
		assert_true(budget - spent < cheapest, "wave %d left %d unspent" % [wave, budget - spent])


func test_the_budget_grows_with_the_wave() -> void:
	assert_eq(_planner.budget_for(1), _planner.base_budget)
	assert_eq(_planner.budget_for(2), _planner.base_budget + _planner.budget_growth)
	assert_true(_planner.budget_for(9) > _planner.budget_for(8))
	assert_true(_planner.count_for(9) > _planner.count_for(1))


func test_wave_one_is_nothing_but_drones() -> void:
	for kind: StringName in _planner.plan(1)["kinds"]:
		assert_eq(kind, WavePlanner.KIND_DRONE)


func test_no_kind_appears_before_the_wave_that_unlocks_it() -> void:
	for seed_value in [1, 22, 333]:
		var planner := WavePlanner.new(seed_value, BOUNDS)
		for wave in range(1, 11):
			for kind in _rank_and_file(planner.plan(wave)):
				var from := int((WavePlanner.ROSTER[kind] as Dictionary)["from"])
				assert_true(wave >= from, "%s in wave %d, unlocks in %d" % [kind, wave, from])


func test_every_rank_and_file_kind_turns_up_by_the_last_ordinary_wave() -> void:
	var seen := {}
	for seed_value in range(1, 30):
		for kind in _rank_and_file(WavePlanner.new(seed_value, BOUNDS).plan(9)):
			seen[kind] = true
	for kind: StringName in WavePlanner.ROSTER:
		assert_true(seen.has(kind), "%s never appeared in wave 9 across 29 seeds" % kind)


func test_later_kinds_grow_commoner_after_they_unlock() -> void:
	assert_almost_eq(_planner.weight_for(WavePlanner.KIND_DART, 2), 0.0)
	var fresh := _planner.weight_for(WavePlanner.KIND_DART, 3)
	assert_true(fresh > 0.0)
	assert_true(_planner.weight_for(WavePlanner.KIND_DART, 8) > fresh)
	assert_almost_eq(_planner.weight_for(&"nonsense", 5), 0.0)


func test_the_fifth_and_tenth_waves_open_with_a_boss() -> void:
	assert_eq(_planner.boss_for(5), WavePlanner.KIND_BROOD)
	assert_eq(_planner.boss_for(10), WavePlanner.KIND_CORE)
	assert_eq(_planner.boss_for(4), &"")
	for wave in [5, 10]:
		var plan := _planner.plan(wave)
		assert_eq(plan["boss"], _planner.boss_for(wave))
		assert_eq((plan["kinds"] as Array)[0], _planner.boss_for(wave), "the boss is entry 0")
		assert_almost_eq((plan["delays"] as PackedFloat32Array)[0], 0.0)
		assert_true(WavePlanner.is_boss((plan["kinds"] as Array)[0]))


func test_an_ordinary_wave_has_no_boss_in_it() -> void:
	var plan := _planner.plan(7)
	assert_eq(plan["boss"], &"")
	for kind: StringName in plan["kinds"]:
		assert_false(WavePlanner.is_boss(kind))


func test_a_boss_arrives_alone_and_its_escort_spends_half_a_budget() -> void:
	var plan := _planner.plan(5)
	var delays: PackedFloat32Array = plan["delays"]
	for i in range(1, delays.size()):
		assert_true(delays[i] >= _planner.squad_interval - 0.001, "the escort is held back")
	var full := _planner.base_budget + _planner.budget_growth * 4
	assert_eq(_planner.budget_for(5), full / 2)


func test_enemies_arrive_in_squads_a_fixed_interval_apart() -> void:
	var plan := _planner.plan(9)
	var delays: PackedFloat32Array = plan["delays"]
	for i in delays.size():
		assert_almost_eq(delays[i], float(i / _planner.squad_size) * _planner.squad_interval, 0.001)


func test_a_squad_stays_together() -> void:
	var plan := _planner.plan(9)
	var positions: PackedVector2Array = plan["positions"]
	for start in range(0, positions.size(), _planner.squad_size):
		var end := mini(start + _planner.squad_size, positions.size())
		for i in range(start, end):
			assert_true(
				positions[i].distance_to(positions[start]) <= _planner.squad_scatter * 2.0 + 0.01,
				"enemy %d strayed from its squad" % i
			)


func test_every_spawn_point_is_inside_the_bounds() -> void:
	for wave in range(1, 11):
		for point: Vector2 in _planner.plan(wave)["positions"]:
			assert_true(BOUNDS.grow(0.01).has_point(point), "wave %d spawns at %s" % [wave, point])


func test_a_wave_is_capped_however_large_the_budget() -> void:
	_planner.base_budget = 5000
	assert_eq(_planner.count_for(3), _planner.max_count)


func test_costs_and_totals() -> void:
	assert_eq(WavePlanner.cost_of(WavePlanner.KIND_MITE), 1)
	assert_eq(WavePlanner.cost_of(WavePlanner.KIND_BRUTE), 6)
	assert_eq(WavePlanner.cost_of(WavePlanner.KIND_BROOD), 0, "a boss is not bought")
	var kinds: Array[StringName] = [WavePlanner.KIND_DRONE, WavePlanner.KIND_BRUTE, &"nonsense"]
	assert_eq(WavePlanner.total_cost(kinds), 8)


func _rank_and_file(plan: Dictionary) -> Array[StringName]:
	var out: Array[StringName] = []
	for kind: StringName in plan["kinds"]:
		if not WavePlanner.is_boss(kind):
			out.append(kind)
	return out
