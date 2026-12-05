extends GodotGoTest
## Every rank-and-file behaviour, one state transition at a time.
##
## Most of these step the enemy's [StateMachine] by hand with a fixed delta
## rather than waiting for physics frames: the transitions depend on distances
## and timers, both of which a test can set exactly, and a hand-stepped machine
## gives the same answer on every machine at any speed.

const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const STEP := 1.0 / 60.0
const KINDS: Array[String] = [
	"drone", "mite", "brute", "dart", "spitter", "splitter", "bomber", "brood", "core"
]

var _target: Node2D
var _nodes: Array[Node] = []


func before_each() -> void:
	_target = Node2D.new()
	add_node(_target)
	_nodes = [_target]


func after_each() -> void:
	for node in _nodes:
		await free_node(node)


func test_every_kind_in_the_roster_is_complete_and_distinct() -> void:
	var seen := {}
	for name in KINDS:
		var stats := _stats(name)
		assert_not_null(stats, "resources/%s.tres did not load" % name)
		assert_eq(stats.kind, StringName(name))
		assert_false(seen.has(stats.kind))
		seen[stats.kind] = true
		assert_not_null(stats.texture, "%s has no sprite" % name)
		assert_false(stats.display_name.is_empty(), "%s has no name" % name)
		assert_true(stats.max_health >= 1)
		assert_true(stats.radius > 0.0)
		assert_eq(
			stats.texture.get_width() % stats.frames, 0, "%s: sprite strip does not divide" % name
		)


func test_the_roster_covers_every_behaviour() -> void:
	var behaviours := {}
	for name in KINDS:
		behaviours[_stats(name).behaviour] = true
	for behaviour: StringName in [
		EnemyStats.BEHAVIOUR_CHASE,
		EnemyStats.BEHAVIOUR_LUNGE,
		EnemyStats.BEHAVIOUR_RANGED,
		EnemyStats.BEHAVIOUR_BOMB,
		EnemyStats.BEHAVIOUR_BOSS,
	]:
		assert_true(behaviours.has(behaviour), "no kind uses %s" % behaviour)


func test_every_kind_the_planner_can_buy_has_stats() -> void:
	for kind: StringName in WavePlanner.ROSTER:
		assert_true(KINDS.has(String(kind)), "the planner sells %s but there is no resource" % kind)
	assert_true(KINDS.has(String(WavePlanner.KIND_BROOD)))
	assert_true(KINDS.has(String(WavePlanner.KIND_CORE)))


func test_an_enemy_takes_its_body_and_health_from_its_stats() -> void:
	var brute := _spawn("brute")
	var shape := brute.get_node(^"CollisionShape2D") as CollisionShape2D
	assert_almost_eq((shape.shape as CircleShape2D).radius, _stats("brute").radius)
	assert_eq(brute.health, _stats("brute").max_health)
	assert_almost_eq(brute.radius(), _stats("brute").radius)
	assert_almost_eq(brute.health_fraction(), 1.0)
	assert_eq(brute.collision_layer, 16, "layer 5 = enemies")
	assert_eq(brute.collision_mask, 17, "world and other enemies")


func test_two_enemies_do_not_share_a_collision_shape() -> void:
	var first := _spawn("drone")
	var second := _spawn("brute")
	var a := (first.get_node(^"CollisionShape2D") as CollisionShape2D).shape
	var b := (second.get_node(^"CollisionShape2D") as CollisionShape2D).shape
	assert_ne(a, b)


func test_a_spawning_enemy_is_not_solid_and_cannot_be_seen_clearly() -> void:
	var drone := _spawn("drone", Vector2(400, 0), 0.5)
	assert_eq(drone.state(), Enemy.STATE_SPAWNING)
	assert_false(drone.is_solid())
	assert_true(drone.is_alive())
	assert_true((drone.get_node(^"CollisionShape2D") as CollisionShape2D).disabled)
	assert_true((drone.get_node(^"SpawnRing") as Sprite2D).visible)
	_run(drone, 0.4)
	assert_eq(drone.state(), Enemy.STATE_SPAWNING, "still telegraphing")
	_run(drone, 0.2)
	assert_eq(drone.state(), Enemy.STATE_CHASE)
	assert_true(drone.is_solid())
	assert_false((drone.get_node(^"SpawnRing") as Sprite2D).visible)


func test_each_behaviour_leaves_the_telegraph_in_its_own_first_state() -> void:
	assert_eq(_ready_enemy("drone").state(), Enemy.STATE_CHASE)
	assert_eq(_ready_enemy("dart").state(), Enemy.STATE_STALK)
	assert_eq(_ready_enemy("spitter").state(), Enemy.STATE_HOVER)
	assert_eq(_ready_enemy("bomber").state(), Enemy.STATE_CHASE)


func test_a_chaser_closes_the_distance_through_real_physics() -> void:
	var drone := _spawn("drone", Vector2(300, 0), 0.0)
	_target.position = Vector2.ZERO
	await physics_frames(40)
	assert_true(drone.position.x < 280.0, "it should have moved towards the ship")
	assert_almost_eq(drone.position.y, 0.0, 1.0)
	assert_true(drone.velocity.length() <= _stats("drone").speed + 0.5)


func test_a_chaser_attacks_at_once_on_arrival_then_on_a_cooldown() -> void:
	var drone := _ready_enemy("drone", Vector2(400, 0))
	var hits := record(drone.attacked)
	drone.position = Vector2(_stats("drone").attack_range - 2.0, 0.0)
	_run(drone, STEP)
	assert_eq(drone.state(), Enemy.STATE_ATTACK)
	_run(drone, STEP)
	assert_eq(hits.size(), 1, "closing to melee range hurts immediately")
	assert_eq(hits[0][1], _stats("drone").attack_damage)
	_run(drone, _stats("drone").attack_cooldown * 0.5)
	assert_eq(hits.size(), 1)
	_run(drone, _stats("drone").attack_cooldown * 0.6)
	assert_eq(hits.size(), 2)


func test_an_attacker_only_gives_chase_again_past_the_hysteresis_band() -> void:
	var drone := _ready_enemy("drone", Vector2(400, 0))
	var reach := _stats("drone").attack_range
	drone.position = Vector2(reach - 2.0, 0.0)
	_run(drone, STEP * 2.0)
	drone.position = Vector2(reach * 1.2, 0.0)
	_run(drone, STEP)
	assert_eq(drone.state(), Enemy.STATE_ATTACK, "inside the band it keeps attacking")
	drone.position = Vector2(reach * drone.chase_resume_factor + 5.0, 0.0)
	_run(drone, STEP)
	assert_eq(drone.state(), Enemy.STATE_CHASE)


func test_an_enemy_with_no_target_holds_still() -> void:
	var drone := _spawn("drone", Vector2(100, 0), 0.0)
	drone.target = null
	_run(drone, 0.5)
	assert_eq(drone.state(), Enemy.STATE_CHASE)
	assert_eq(drone.velocity, Vector2.ZERO)
	assert_almost_eq(drone.distance_to_target(), -1.0)


func test_a_dart_stalks_winds_up_lunges_and_recovers() -> void:
	var dart := _ready_enemy("dart", Vector2(600, 0))
	var stats := _stats("dart")
	var moves := record(dart.state_machine.transitioned)
	dart.position = Vector2(stats.preferred_range - 10.0, 0.0)
	_run(dart, STEP)
	assert_eq(dart.state(), Enemy.STATE_WINDUP)
	_run(dart, stats.windup_time + STEP)
	assert_eq(dart.state(), Enemy.STATE_LUNGE)
	assert_almost_eq(dart.velocity.length(), stats.lunge_speed, 0.5)
	_run(dart, stats.lunge_time + STEP)
	assert_eq(dart.state(), Enemy.STATE_RECOVER)
	# Out of reach, so the dart goes back to stalking rather than straight into
	# another wind-up.
	_target.position = Vector2(-4000, 0)
	_run(dart, stats.recover_time + STEP)
	assert_eq(dart.state(), Enemy.STATE_STALK)
	var order: Array = []
	for move in moves:
		order.append(move[1])
	assert_eq(order, [&"windup", &"lunge", &"recover", &"stalk"])


func test_a_lunge_keeps_the_line_fixed_when_the_wind_up_began() -> void:
	var dart := _ready_enemy("dart", Vector2(600, 0))
	var stats := _stats("dart")
	dart.position = Vector2(stats.preferred_range - 10.0, 0.0)
	_run(dart, STEP)
	assert_eq(dart.state(), Enemy.STATE_WINDUP)
	# The ship sidesteps during the telegraph: that is what the telegraph is for.
	_target.position = Vector2(0, 400)
	_run(dart, stats.windup_time + STEP)
	assert_eq(dart.state(), Enemy.STATE_LUNGE)
	assert_almost_eq(dart.heading().distance_to(Vector2.LEFT), 0.0, 0.001)
	assert_almost_eq(dart.velocity.normalized().distance_to(Vector2.LEFT), 0.0, 0.001)


func test_a_lunge_lands_once_however_long_the_two_overlap() -> void:
	var dart := _ready_enemy("dart", Vector2(600, 0))
	var stats := _stats("dart")
	var hits := record(dart.attacked)
	dart.position = Vector2(stats.preferred_range - 10.0, 0.0)
	_run(dart, STEP)
	_run(dart, stats.windup_time + STEP)
	dart.position = Vector2(stats.attack_range - 4.0, 0.0)
	_run(dart, stats.lunge_time * 0.5)
	assert_eq(dart.state(), Enemy.STATE_LUNGE)
	assert_eq(hits.size(), 1)


func test_a_lunge_that_misses_hurts_nothing() -> void:
	var dart := _ready_enemy("dart", Vector2(600, 0))
	var stats := _stats("dart")
	var hits := record(dart.attacked)
	dart.position = Vector2(stats.preferred_range - 10.0, 0.0)
	_run(dart, STEP)
	_target.position = Vector2(0, 900)
	_run(dart, stats.windup_time + stats.lunge_time + stats.recover_time)
	assert_eq(hits.size(), 0)


func test_a_spitter_aims_fires_at_the_ship_and_goes_back_to_hovering() -> void:
	var spitter := _ready_enemy("spitter", Vector2(240, 0))
	var stats := _stats("spitter")
	var shots := record(spitter.shot)
	_run(spitter, stats.shot_cooldown * 0.5 + STEP * 2.0)
	assert_eq(spitter.state(), Enemy.STATE_AIM)
	assert_eq(shots.size(), 0, "the telegraph comes first")
	_run(spitter, stats.windup_time + STEP)
	assert_eq(spitter.state(), Enemy.STATE_HOVER)
	assert_eq(shots.size(), 1)
	var direction: Vector2 = shots[0][1]
	assert_almost_eq(direction.distance_to(Vector2.LEFT), 0.0, 0.001)
	assert_almost_eq(direction.length(), 1.0, 0.001)
	assert_almost_eq(float(shots[0][2]), stats.shot_speed)
	var muzzle: Vector2 = shots[0][0]
	assert_almost_eq(muzzle.distance_to(spitter.global_position), stats.radius, 0.01)


func test_a_spitter_waits_a_full_cooldown_between_shots() -> void:
	var spitter := _ready_enemy("spitter", Vector2(240, 0))
	var stats := _stats("spitter")
	var shots := record(spitter.shot)
	_run(spitter, stats.shot_cooldown * 0.5 + stats.windup_time + STEP * 4.0)
	assert_eq(shots.size(), 1)
	_run(spitter, stats.shot_cooldown * 0.8)
	assert_eq(shots.size(), 1)
	_run(spitter, stats.shot_cooldown * 0.2 + stats.windup_time + STEP * 4.0)
	assert_eq(shots.size(), 2)


func test_a_spitter_backs_off_closes_in_and_strafes_to_hold_its_range() -> void:
	var stats := _stats("spitter")
	var near := _ready_enemy("spitter", Vector2(stats.preferred_range * 0.4, 0.0))
	_run(near, 0.2)
	assert_true(near.velocity.x > 0.0, "too close: it retreats")
	var far := _ready_enemy("spitter", Vector2(stats.preferred_range * 1.5, 0.0))
	_run(far, 0.2)
	assert_true(far.velocity.x < 0.0, "too far: it approaches")
	var placed := _ready_enemy("spitter", Vector2(stats.preferred_range, 0.0))
	_run(placed, 0.2)
	assert_true(
		absf(placed.velocity.y) > absf(placed.velocity.x), "at range: it circles rather than closes"
	)


func test_a_spitter_holds_fire_when_the_ship_is_far_out_of_range() -> void:
	var stats := _stats("spitter")
	var spitter := _ready_enemy("spitter", Vector2(stats.preferred_range * 3.0, 0.0))
	var shots := record(spitter.shot)
	_run(spitter, stats.shot_cooldown * 2.0)
	assert_eq(shots.size(), 0)
	assert_eq(spitter.state(), Enemy.STATE_HOVER)


func test_a_bomber_lights_its_fuse_in_range_and_goes_off() -> void:
	var bomber := _ready_enemy("bomber", Vector2(500, 0))
	var stats := _stats("bomber")
	var blasts := record(bomber.exploded)
	var deaths := record(bomber.died)
	bomber.position = Vector2(stats.attack_range - 4.0, 0.0)
	_run(bomber, STEP)
	assert_eq(bomber.state(), Enemy.STATE_FUSE)
	_run(bomber, stats.fuse_time * 0.5)
	assert_eq(blasts.size(), 0)
	_run(bomber, stats.fuse_time * 0.6)
	assert_eq(bomber.state(), Enemy.STATE_DEAD)
	assert_eq(blasts.size(), 1)
	assert_eq(deaths.size(), 1)
	assert_almost_eq(float(blasts[0][1]), stats.blast_radius)
	assert_eq(blasts[0][2], stats.blast_damage)


func test_a_bomber_that_is_shot_still_explodes() -> void:
	var bomber := _ready_enemy("bomber", Vector2(500, 0))
	var blasts := record(bomber.exploded)
	bomber.take_damage(999)
	assert_eq(blasts.size(), 1, "shooting one sets it off early, among its own side")


func test_a_drone_does_not_explode() -> void:
	var drone := _ready_enemy("drone", Vector2(300, 0))
	var blasts := record(drone.exploded)
	drone.kill()
	assert_eq(blasts.size(), 0)


func test_a_splitter_says_what_it_breaks_into() -> void:
	var stats := _stats("splitter")
	assert_eq(stats.split_into, &"mite")
	assert_true(stats.split_count >= 2)
	assert_not_null(_stats(String(stats.split_into)))


func test_damage_is_reported_and_the_last_point_kills() -> void:
	var brute := _ready_enemy("brute", Vector2(300, 0))
	var hurts := record(brute.damaged)
	var deaths := record(brute.died)
	assert_true(brute.take_damage(4))
	assert_eq(brute.health, _stats("brute").max_health - 4)
	assert_true(brute.is_alive())
	assert_true(brute.health_fraction() < 1.0)
	assert_true(brute.take_damage(999))
	assert_eq(brute.health, 0)
	assert_eq(brute.state(), Enemy.STATE_DEAD)
	assert_eq(hurts.size(), 2)
	assert_eq(deaths.size(), 1)
	assert_false(brute.take_damage(1), "the dead take no damage")
	assert_eq(deaths.size(), 1, "and die only once")


func test_damage_of_zero_or_less_is_ignored() -> void:
	var drone := _ready_enemy("drone", Vector2(300, 0))
	assert_false(drone.take_damage(0))
	assert_false(drone.take_damage(-3))
	assert_eq(drone.health, _stats("drone").max_health)


func test_kill_takes_the_normal_death_path() -> void:
	var brute := _ready_enemy("brute", Vector2(300, 0))
	var deaths := record(brute.died)
	brute.kill()
	brute.kill()
	assert_eq(deaths.size(), 1)
	assert_false(brute.is_alive())
	assert_false(brute.is_solid())


func test_a_corpse_fades_and_frees_itself() -> void:
	var drone := _ready_enemy("drone", Vector2(300, 0))
	drone.death_fade = 0.05
	drone.kill()
	await tree.create_timer(0.25).timeout
	await tree.process_frame
	assert_false(is_instance_valid(drone))


func test_blade_immunity_counts_down_by_itself() -> void:
	var drone := _spawn("drone", Vector2(500, 0), 0.0)
	drone.blade_immunity = 0.05
	await physics_frames(6)
	assert_almost_eq(drone.blade_immunity, 0.0)


func test_a_dart_turns_to_face_where_it_is_going() -> void:
	var dart := _spawn("dart", Vector2(0, 600), 0.0)
	await physics_frames(10)
	var sprite := dart.get_node(^"Sprite2D") as Sprite2D
	assert_almost_eq(sprite.rotation, Vector2.UP.angle(), 0.05)


func _stats(kind: String) -> EnemyStats:
	return load("res://resources/%s.tres" % kind) as EnemyStats


# Adds an enemy of [param kind] to the tree. [param spawn_time] below zero
# keeps the kind's own telegraph; the stats are copied so a test can change
# them without touching the shared resource.
func _spawn(kind: String, at: Vector2 = Vector2(300, 0), spawn_time: float = -1.0) -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	var stats := _stats(kind).duplicate() as EnemyStats
	if spawn_time >= 0.0:
		stats.spawn_time = spawn_time
	enemy.stats = stats
	enemy.target = _target
	enemy.position = at
	add_node(enemy)
	_nodes.append(enemy)
	return enemy


# An enemy that has finished telegraphing, with physics switched off so only
# the test moves it or steps its state machine.
func _ready_enemy(kind: String, at: Vector2 = Vector2(300, 0)) -> Enemy:
	var enemy := _spawn(kind, at, 0.0)
	enemy.set_physics_process(false)
	enemy.state_machine.update(STEP)
	return enemy


func _run(enemy: Enemy, seconds: float) -> void:
	var steps := maxi(int(round(seconds / STEP)), 1)
	for i in steps:
		enemy.state_machine.update(STEP)
