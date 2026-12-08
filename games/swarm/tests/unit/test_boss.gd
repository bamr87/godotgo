extends GodotGoTest
## The two bosses: phases keyed off health, and the four attack patterns, each
## counted from the shots the boss asks the arena for.

const BOSS_SCENE := preload("res://scenes/boss.tscn")
const STEP := 1.0 / 60.0

var _target: Node2D
var _nodes: Array[Node] = []


func before_each() -> void:
	_target = Node2D.new()
	add_node(_target)
	_nodes = [_target]


func after_each() -> void:
	for node in _nodes:
		await free_node(node)


func test_the_brood_mother_has_two_phases_and_the_hive_core_three() -> void:
	assert_eq(_boss("brood").phase_count(), 2)
	assert_eq(_boss("core").phase_count(), 3)


func test_every_phase_of_every_boss_has_a_pattern_that_attacks() -> void:
	for kind in ["brood", "core"]:
		var boss := _boss(kind)
		assert_eq((Boss.PATTERNS[StringName(kind)] as Array).size(), boss.phase_count())
		for phase in range(1, boss.phase_count() + 1):
			var row := boss.pattern(phase)
			assert_true(
				row.has("ring") or row.has("fan") or row.has("spiral_every"),
				"%s phase %d never fires" % [kind, phase]
			)
		assert_eq(boss.pattern(0), {})
		assert_eq(boss.pattern(boss.phase_count() + 1), {})


func test_every_kind_a_boss_summons_is_one_the_planner_knows() -> void:
	for kind: StringName in Boss.PATTERNS:
		for row: Dictionary in Boss.PATTERNS[kind]:
			if row.has("summon"):
				assert_true(WavePlanner.ROSTER.has(row["summon"]), "%s summons %s" % [kind, row])


func test_a_boss_spawns_into_phase_one() -> void:
	var boss := _boss("brood")
	assert_eq(boss.phase(), 1)
	assert_eq(boss.state(), &"phase_1")
	assert_true(boss.is_solid())


func test_a_boss_still_telegraphing_is_in_no_phase() -> void:
	var boss := _spawn("brood", 0.5)
	assert_eq(boss.phase(), 0)
	assert_false(boss.is_solid())


func test_the_phase_for_a_health_fraction() -> void:
	var core := _boss("core")
	assert_eq(core.phase_for(1.0), 1)
	assert_eq(core.phase_for(0.67), 1)
	assert_eq(core.phase_for(0.66), 2)
	assert_eq(core.phase_for(0.4), 2)
	assert_eq(core.phase_for(0.33), 3)
	assert_eq(core.phase_for(0.0), 3)


func test_damage_past_a_threshold_moves_the_boss_on_exactly_once() -> void:
	var brood := _boss("brood")
	var changes := record(brood.phase_changed)
	var full := brood.stats.max_health
	brood.take_damage(full / 2 - 1)
	assert_eq(brood.phase(), 1, "one point short of half")
	assert_eq(changes.size(), 0)
	brood.take_damage(1)
	assert_eq(brood.phase(), 2)
	assert_eq(brood.state(), &"phase_2")
	assert_eq(changes.size(), 1)
	assert_eq(changes[0][1], 2)
	brood.take_damage(5)
	assert_eq(changes.size(), 1, "further damage inside a phase announces nothing")


func test_one_huge_hit_can_skip_a_phase() -> void:
	var core := _boss("core")
	var changes := record(core.phase_changed)
	core.take_damage(int(float(core.stats.max_health) * 0.8))
	assert_eq(core.phase(), 3)
	assert_eq(changes.size(), 1)
	assert_eq(changes[0][1], 3)


func test_a_boss_dies_like_any_enemy() -> void:
	var brood := _boss("brood")
	var deaths := record(brood.died)
	brood.take_damage(brood.stats.max_health)
	assert_eq(brood.state(), Enemy.STATE_DEAD)
	assert_eq(deaths.size(), 1)


func test_a_ring_is_evenly_spaced_all_the_way_round() -> void:
	var brood := _boss("brood")
	var shots := record(brood.shot)
	var row := brood.pattern(1)
	_run(brood, float(row["ring_every"]) * 0.5 + STEP * 2.0)
	var count := int(row["ring"])
	assert_eq(shots.size(), count)
	var step := TAU / float(count)
	for i in count:
		var direction: Vector2 = shots[i][1]
		assert_almost_eq(direction.length(), 1.0, 0.001)
		assert_almost_eq(direction.angle_to(Vector2.RIGHT.rotated(step * float(i))), 0.0, 0.001)
		assert_almost_eq(float(shots[i][2]), brood.stats.shot_speed)


func test_the_next_ring_flies_through_the_gaps_of_the_last() -> void:
	var brood := _boss("brood")
	var shots := record(brood.shot)
	var row := brood.pattern(1)
	var count := int(row["ring"])
	_run(brood, float(row["ring_every"]) * 1.5 + STEP * 2.0)
	assert_eq(shots.size(), count * 2)
	var first: Vector2 = shots[0][1]
	var second: Vector2 = shots[count][1]
	assert_almost_eq(absf(first.angle_to(second)), TAU / float(count) * 0.5, 0.001)


func test_a_fan_is_aimed_at_the_ship() -> void:
	var core := _boss("core")
	core.position = Vector2(0, -300)
	var shots := record(core.shot)
	var row := core.pattern(1)
	_run(core, float(row["fan_every"]) * 0.5 + STEP * 2.0)
	var count := int(row["fan"])
	assert_eq(shots.size(), count)
	var middle: Vector2 = shots[count / 2][1]
	assert_almost_eq(middle.distance_to(Vector2.DOWN), 0.0, 0.001, "the centre bullet is the aim")
	var first: Vector2 = shots[0][1]
	var last: Vector2 = shots[count - 1][1]
	assert_almost_eq(absf(first.angle_to(last)), deg_to_rad(Boss.FAN_SPREAD_DEGREES), 0.001)


func test_a_spiral_fires_two_opposite_streams_that_turn() -> void:
	var core := _boss("core")
	core.take_damage(int(float(core.stats.max_health) * 0.4))
	assert_eq(core.phase(), 2)
	var shots := record(core.shot)
	var row := core.pattern(2)
	_run(core, 0.6 + float(row["spiral_every"]) + STEP * 2.0)
	assert_true(shots.size() >= 4, "two ticks of two streams, got %d" % shots.size())
	var a: Vector2 = shots[0][1]
	var b: Vector2 = shots[1][1]
	assert_almost_eq(a.distance_to(-b), 0.0, 0.001, "the two streams are opposite")
	var next: Vector2 = shots[2][1]
	assert_almost_eq(absf(a.angle_to(next)), deg_to_rad(absf(float(row["spiral_turn"]))), 0.001)


func test_the_brood_mother_calls_mites_only_in_her_second_phase() -> void:
	var brood := _boss("brood")
	var calls := record(brood.summoned)
	_run(brood, 8.0)
	assert_eq(calls.size(), 0, "phase one summons nothing")
	brood.take_damage(brood.stats.max_health / 2 + 1)
	var row := brood.pattern(2)
	_run(brood, float(row["summon_every"]) * 0.4 + STEP * 2.0)
	assert_eq(calls.size(), 1)
	assert_eq(calls[0][1], &"mite")
	assert_eq(calls[0][2], int(row["summon_count"]))
	_run(brood, float(row["summon_every"]) + STEP * 2.0)
	assert_eq(calls.size(), 2)


func test_a_new_phase_gives_a_beat_before_its_first_volley() -> void:
	var brood := _boss("brood")
	brood.take_damage(brood.stats.max_health / 2 + 1)
	var shots := record(brood.shot)
	_run(brood, STEP * 3.0)
	assert_eq(shots.size(), 0)


func test_a_boss_touching_the_ship_hits_on_a_cooldown() -> void:
	var brood := _boss("brood")
	brood.position = Vector2(brood.stats.attack_range - 4.0, 0.0)
	var hits := record(brood.attacked)
	_run(brood, STEP)
	assert_eq(hits.size(), 1)
	_run(brood, brood.stats.attack_cooldown * 0.5)
	assert_eq(hits.size(), 1)
	_run(brood, brood.stats.attack_cooldown * 0.6)
	assert_eq(hits.size(), 2)


func test_a_boss_closes_faster_in_later_phases() -> void:
	var early := _boss("core")
	_run(early, 3.0)
	var late := _boss("core")
	late.take_damage(int(float(late.stats.max_health) * 0.8))
	_run(late, 3.0)
	assert_true(late.velocity.length() > early.velocity.length() * 1.3)


func _spawn(kind: String, spawn_time: float) -> Boss:
	var boss := BOSS_SCENE.instantiate() as Boss
	var stats := (load("res://resources/%s.tres" % kind) as EnemyStats).duplicate() as EnemyStats
	stats.spawn_time = spawn_time
	boss.stats = stats
	boss.target = _target
	boss.position = Vector2(600, 0)
	add_node(boss)
	_nodes.append(boss)
	boss.set_physics_process(false)
	return boss


# A boss that has finished telegraphing, stepped only by the test.
func _boss(kind: String) -> Boss:
	var boss := _spawn(kind, 0.0)
	boss.state_machine.update(STEP)
	return boss


func _run(boss: Boss, seconds: float) -> void:
	var steps := maxi(int(round(seconds / STEP)), 1)
	for i in steps:
		boss.state_machine.update(STEP)
