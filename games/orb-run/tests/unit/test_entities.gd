extends GodotGoTest
## The things a sector is furnished with, one at a time: orbs, the gate,
## checkpoints, platforms, lasers, panels, turrets and their shots.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ORB_SCENE := preload("res://scenes/orb.tscn")
const GATE_SCENE := preload("res://scenes/exit_portal.tscn")
const SHOT_SCENE := preload("res://scenes/shot.tscn")
## Game time runs this many times faster than real time in these tests. Each
## physics step is still a sixtieth of a second (see GodotGoTest.fast_forward),
## so the controller is the one a player gets; only the waiting is shorter.
const SPEED := 4

var _nodes: Array[Node] = []
var _player: Player


func before_each() -> void:
	fast_forward(SPEED)
	Game.reset()
	_nodes = []
	_player = _add(PLAYER_SCENE.instantiate()) as Player
	_add(add_floor_3d())
	_player.global_position = Vector3(0, 0.05, 0)


func after_each() -> void:
	for node in _nodes:
		await free_node(node)
	Game.reset()


func _add(node: Node) -> Node:
	if node.get_parent() == null:
		add_node(node)
	_nodes.append(node)
	return node


func test_an_orb_sits_on_the_pickups_layer_and_watches_the_player() -> void:
	var orb := _add(ORB_SCENE.instantiate()) as Orb
	assert_eq(orb.collision_layer, 4, "layer 3 = pickups")
	assert_eq(orb.collision_mask, 2, "mask 2 = player")
	assert_true(orb.is_in_group(&"orbs"))
	assert_not_null(orb.get_node(^"Light"), "an orb lights the floor round it")


func test_an_orb_is_collected_once_and_frees_itself() -> void:
	var orb := _add(ORB_SCENE.instantiate()) as Orb
	orb.position = Vector3(8, 1, 8)
	var collected := record(orb.collected)
	orb.collect()
	orb.collect()
	assert_eq(collected.size(), 1)
	assert_true(orb.is_collected())
	assert_false((orb.get_node(^"Mesh") as MeshInstance3D).visible)
	await tree.create_timer(0.9).timeout
	assert_false(is_instance_valid(orb), "gone once its burst has faded")


func test_walking_into_an_orb_collects_it() -> void:
	var orb := _add(ORB_SCENE.instantiate()) as Orb
	orb.position = Vector3(0, 1.0, 0)
	var collected := record(orb.collected)
	await physics_frames(4)
	assert_eq(collected.size(), 1)


func test_the_gate_ignores_the_player_until_it_is_opened() -> void:
	var gate := _add(GATE_SCENE.instantiate()) as ExitPortal
	assert_eq(gate.collision_layer, 8, "layer 4 = triggers")
	assert_eq(gate.collision_mask, 2)
	var entered := record(gate.player_entered)
	await physics_frames(4)
	assert_false(gate.active)
	assert_eq(gate.power(), 0.0)
	assert_eq(entered.size(), 0, "standing in a shut gate does nothing")


func test_opening_the_gate_on_a_player_already_inside_lets_them_through() -> void:
	var gate := _add(GATE_SCENE.instantiate()) as ExitPortal
	var entered := record(gate.player_entered)
	await physics_frames(4)
	gate.active = true
	assert_eq(entered.size(), 1)
	assert_eq(gate.power(), 1.0)


func test_walking_into_an_open_gate_lets_the_player_through() -> void:
	var gate := _add(GATE_SCENE.instantiate()) as ExitPortal
	gate.position = Vector3(10, 0, 0)
	gate.active = true
	var entered := record(gate.player_entered)
	await physics_frames(3)
	assert_eq(entered.size(), 0)
	_player.global_position = Vector3(10, 0.05, 0)
	await physics_frames(4)
	assert_eq(entered.size(), 1)


func test_a_checkpoint_reports_the_player_and_knows_where_to_put_them_back() -> void:
	var checkpoint := Checkpoint.new()
	checkpoint.index = 3
	checkpoint.position = Vector3(0, 0, 0)
	_add(checkpoint)
	var reached := record(checkpoint.reached)
	await physics_frames(4)
	assert_eq(reached.size(), 1)
	assert_eq((reached[0][0] as Checkpoint).index, 3)
	assert_eq(checkpoint.respawn_position(), Vector3(0, Checkpoint.RESPAWN_LIFT, 0))
	assert_false(checkpoint.is_lit())
	checkpoint.set_lit(true)
	assert_true(checkpoint.is_lit())


func test_a_platform_path_is_pure_maths() -> void:
	var a := Vector3(0, 2, 0)
	var b := Vector3(12, 4, 0)
	var period := Mover.period_for(a, b)
	assert_almost_eq(period, 2.0 * a.distance_to(b) / Mover.SPEED)
	assert_eq(Mover.position_at(a, b, 0.0), a)
	assert_true(Mover.position_at(a, b, period * 0.5).distance_to(b) < 0.001, "half way: far end")
	assert_true(Mover.position_at(a, b, period).distance_to(a) < 0.001, "a full cycle: home")
	assert_true(Mover.position_at(a, b, period * 0.25).distance_to((a + b) * 0.5) < 0.001)
	# Eased: it covers less ground near the ends than in the middle.
	var near_end := Mover.position_at(a, b, period * 0.05).distance_to(a)
	var mid := Mover.position_at(a, b, period * 0.3).distance_to(
		Mover.position_at(a, b, period * 0.25)
	)
	assert_true(near_end < mid, "lingers where it is boarded")


func test_a_short_platform_run_is_still_slow_enough_to_board() -> void:
	assert_eq(Mover.period_for(Vector3.ZERO, Vector3(1, 0, 0)), Mover.MIN_PERIOD)


func test_a_platform_follows_its_path_and_starts_at_its_phase() -> void:
	var from := Vector3(20, 1, 0)
	var to := Vector3(26, 1, 0)
	var mover := Mover.create(from, to, Mover.period_for(from, to) * 0.5, null)
	_add(mover)
	assert_true(mover.position.distance_to(mover.to) < 0.001, "half a cycle in: the far end")
	assert_eq(mover.collision_layer, 1, "a platform is world")
	await physics_frames(30)
	var expected := Mover.position_at(mover.from, mover.to, mover.time())
	assert_true(mover.position.distance_to(expected) < 0.001)
	assert_true(mover.position.x < 26.0, "it has set off back")


func test_a_laser_bar_turns_at_its_speed() -> void:
	var spinner := SpinnerLaser.new()
	spinner.turn_speed = 2.0
	spinner.start_angle = 1.0
	spinner.position = Vector3(30, 0, 0)
	_add(spinner)
	assert_almost_eq(spinner.angle_at(0.0), 1.0)
	assert_almost_eq(spinner.angle_at(1.5), 4.0)
	assert_almost_eq(spinner.angle_at(TAU), wrapf(1.0 + 2.0 * TAU, 0.0, TAU), 0.0001)
	await physics_frames(30)
	assert_almost_eq(spinner.angle(), spinner.angle_at(0.5), 0.05)


func test_a_laser_bar_sweeping_through_the_player_hits() -> void:
	var spinner := SpinnerLaser.new()
	spinner.turn_speed = 3.0
	spinner.position = Vector3(0, 0, 2.0)
	_add(spinner)
	var hits := record(spinner.hit)
	await physics_frames(80)
	assert_true(hits.size() >= 1, "the bar passes the player within a turn")
	assert_eq(hits[0][0], Game.HIT_LASER)


func test_a_laser_bar_can_be_jumped() -> void:
	assert_true(SpinnerLaser.BAR_HEIGHT + SpinnerLaser.BAR_SIZE < 1.0)
	assert_true(
		MoveEnvelope.from_player(_player).jump_apex() > SpinnerLaser.BAR_HEIGHT + 0.5,
		"a single jump clears the bar with room to spare"
	)


func test_a_floor_panel_cycles_safe_warning_live() -> void:
	var live_from := ShockPanel.PERIOD - ShockPanel.LIVE_TIME
	var warn_from := live_from - ShockPanel.WARNING_TIME
	assert_eq(ShockPanel.state_at(0.0), ShockPanel.State.SAFE)
	assert_eq(ShockPanel.state_at(warn_from - 0.01), ShockPanel.State.SAFE)
	assert_eq(ShockPanel.state_at(warn_from + 0.01), ShockPanel.State.WARNING)
	assert_eq(ShockPanel.state_at(live_from + 0.01), ShockPanel.State.LIVE)
	assert_eq(ShockPanel.state_at(ShockPanel.PERIOD + 0.01), ShockPanel.State.SAFE, "it repeats")
	assert_true(warn_from > ShockPanel.LIVE_TIME, "safe for longer than it is live")


func test_a_floor_panel_only_hurts_while_it_is_live() -> void:
	var panel := ShockPanel.new()
	panel.material = SectorLook.shader_material("beam")
	panel.position = Vector3(0, 0, 0)
	_add(panel)
	var hits := record(panel.hit)
	await physics_frames(20)
	assert_eq(panel.state(), ShockPanel.State.SAFE)
	assert_eq(hits.size(), 0, "standing on a safe panel is free")
	var live_from := ShockPanel.PERIOD - ShockPanel.LIVE_TIME
	await physics_frames(roundi(live_from * 60.0))
	assert_eq(panel.state(), ShockPanel.State.LIVE)
	assert_true(hits.size() >= 1)
	assert_eq(hits[0][0], Game.HIT_SHOCK)


func test_neighbouring_panels_are_never_live_together() -> void:
	var half := ShockPanel.PERIOD * 0.5
	for i in 64:
		var at := ShockPanel.PERIOD * float(i) / 64.0
		var both := (
			ShockPanel.state_at(at) == ShockPanel.State.LIVE
			and ShockPanel.state_at(at + half) == ShockPanel.State.LIVE
		)
		assert_false(both, "both phases live at %f" % at)


func _turret(at: Vector3) -> Turret:
	var turret := Turret.new()
	turret.position = at
	turret.needs_line_of_sight = false
	_add(turret)
	return turret


func test_a_turret_with_nothing_to_watch_stays_idle() -> void:
	var turret := _turret(Vector3(0, 0, -6))
	await physics_frames(30)
	assert_eq(turret.state(), Turret.STATE_IDLE)
	assert_false(turret.can_see_target())


func test_a_turret_locks_then_fires_then_cools_down() -> void:
	var turret := _turret(Vector3(0, 0, -6))
	turret.lock_time = 0.3
	turret.cooldown = 0.4
	turret.target = _player
	var moves := record(turret.state_machine.transitioned)
	var locks := record(turret.locked)
	var shots := record(turret.fired)
	await physics_frames(3)
	assert_eq(turret.state(), Turret.STATE_TRACK)
	assert_eq(locks.size(), 1)
	assert_eq(shots.size(), 0, "the lock is the warning: nothing has been fired yet")
	await physics_frames(20)
	assert_eq(shots.size(), 1)
	assert_eq(turret.state(), Turret.STATE_COOLDOWN)
	var origin: Vector3 = shots[0][1]
	var direction: Vector3 = shots[0][2]
	assert_eq(origin, turret.muzzle_position())
	assert_almost_eq(direction.length(), 1.0)
	assert_true(
		direction.dot(origin.direction_to(turret.aim_point())) > 0.999, "aimed at the player"
	)
	await physics_frames(60)
	assert_true(shots.size() >= 2, "and it does it again")
	var names: Array[StringName] = []
	for move: Array in moves:
		names.append(move[1])
	assert_eq(
		names.slice(0, 4), [&"track", &"cooldown", &"track", &"cooldown"] as Array[StringName]
	)


func test_a_turret_cannot_see_beyond_its_range() -> void:
	var turret := _turret(Vector3(0, 0, -40))
	turret.target = _player
	await physics_frames(10)
	assert_eq(turret.state(), Turret.STATE_IDLE)
	turret.sight_range = 60.0
	await physics_frames(3)
	assert_eq(turret.state(), Turret.STATE_TRACK)


func test_a_turret_loses_its_lock_when_the_target_leaves() -> void:
	var turret := _turret(Vector3(0, 0, -6))
	turret.lock_time = 5.0
	turret.target = _player
	await physics_frames(3)
	assert_eq(turret.state(), Turret.STATE_TRACK)
	_player.global_position = Vector3(0, 0.05, 80)
	await physics_frames(3)
	assert_eq(turret.state(), Turret.STATE_IDLE)


func test_a_wall_blocks_a_turrets_view() -> void:
	var turret := _turret(Vector3(0, 0, -8))
	turret.needs_line_of_sight = true
	turret.target = _player
	await physics_frames(3)
	assert_true(turret.can_see_target(), "open floor: nothing in the way")
	var wall := StaticBody3D.new()
	wall.collision_layer = Parts.LAYER_WORLD
	wall.position = Vector3(0, 1.5, -4)
	wall.add_child(Parts.box_shape(Vector3(6, 3, 0.5)))
	_add(wall)
	await physics_frames(3)
	assert_false(turret.can_see_target(), "a wall on the world layer hides the player")
	assert_eq(turret.state(), Turret.STATE_IDLE)


func test_a_turret_that_is_shut_down_stays_down() -> void:
	var turret := _turret(Vector3(0, 0, -6))
	turret.target = _player
	var shots := record(turret.fired)
	turret.shut_down()
	await physics_frames(120)
	assert_false(turret.is_alive())
	assert_eq(turret.state(), Turret.STATE_DEAD)
	assert_eq(shots.size(), 0)


func test_a_shot_flies_straight_and_runs_out_of_time() -> void:
	var shot := _add(SHOT_SCENE.instantiate()) as Shot
	assert_eq(shot.collision_layer, 16, "layer 5 = hazards")
	assert_eq(shot.collision_mask, 2, "the area watches the player; a ray finds the world")
	var expired := record(shot.expired)
	var hits := record(shot.hit_player)
	shot.launch(Vector3(20, 5, 0), Vector3(6, 0, 0), 0.5)
	assert_false(shot.is_spent())
	await physics_frames(12)
	assert_almost_eq(shot.global_position.x, 20.0 + 6.0 * 0.2, 0.15)
	assert_almost_eq(shot.global_position.y, 5.0, 0.001)
	await physics_frames(24)
	assert_true(shot.is_spent())
	assert_eq(expired.size(), 1)
	assert_eq(hits.size(), 0)


func test_a_shot_that_reaches_the_player_reports_a_hit() -> void:
	var shot := _add(SHOT_SCENE.instantiate()) as Shot
	var hits := record(shot.hit_player)
	var expired := record(shot.expired)
	shot.launch(Vector3(0, 0.9, -5), Vector3(0, 0, 10), 3.0)
	await physics_frames(40)
	assert_eq(hits.size(), 1)
	assert_eq(expired.size(), 0)
	assert_true(shot.is_spent(), "it ends on the first thing it touches")


func test_a_shot_that_hits_the_world_just_expires() -> void:
	var shot := _add(SHOT_SCENE.instantiate()) as Shot
	var hits := record(shot.hit_player)
	var expired := record(shot.expired)
	shot.launch(Vector3(12, 2, 0), Vector3(0, -10, 0), 3.0)
	await physics_frames(30)
	assert_eq(expired.size(), 1, "the floor ended it")
	assert_eq(hits.size(), 0)


func test_a_pooled_shot_comes_back_spent_and_still() -> void:
	var shot := _add(SHOT_SCENE.instantiate()) as Shot
	shot.launch(Vector3(20, 5, 0), Vector3(6, 0, 0), 3.0)
	shot.pool_released()
	assert_true(shot.is_spent())
	assert_eq(shot.velocity(), Vector3.ZERO)
	var x := shot.global_position.x
	await physics_frames(6)
	assert_eq(shot.global_position.x, x, "a spent shot does not move")
