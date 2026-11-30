extends GodotGoTest
## GodotGoTest.fast_forward: more game time per real second, at the same
## physics step, and always put back afterwards.

var _steps := 0
var _last_delta := 0.0
var _probe: Node


func before_each() -> void:
	_steps = 0
	_last_delta = 0.0


func after_each() -> void:
	await free_node(_probe)


func test_it_raises_the_tick_rate_and_the_time_scale_together() -> void:
	var ticks := Engine.physics_ticks_per_second
	fast_forward(4)
	assert_eq(Engine.physics_ticks_per_second, ticks * 4)
	assert_almost_eq(Engine.time_scale, 4.0)
	assert_true(Engine.max_physics_steps_per_frame >= 12, "the per-frame cap rises with the speed")


func test_the_previous_test_left_no_speed_behind() -> void:
	# Runs after the test above, which never slowed down again by hand: the
	# runner's teardown is what restored the engine.
	assert_almost_eq(Engine.time_scale, 1.0)
	assert_eq(
		Engine.physics_ticks_per_second,
		int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 60))
	)


func test_each_physics_step_keeps_its_normal_length() -> void:
	_watch_physics()
	await physics_frames(3)
	var normal := _last_delta
	fast_forward(8)
	await physics_frames(6)
	assert_almost_eq(_last_delta, normal, 0.0001, "faster means more steps, not longer ones")
	assert_almost_eq(normal, 1.0 / 60.0, 0.0001)


func test_game_time_outruns_the_wall_clock() -> void:
	_watch_physics()
	fast_forward(8)
	# Let the new pace take hold before timing it.
	await physics_frames(8)
	var started := Time.get_ticks_msec()
	await physics_frames(240)
	var real_seconds := float(Time.get_ticks_msec() - started) / 1000.0
	# 240 steps are four seconds of game time. At eight times they should take
	# about half a second; the bound is loose because a busy CI machine is slow,
	# and it still cannot be met at normal speed.
	assert_true(real_seconds < 2.5, "four game seconds took %.2f real seconds" % real_seconds)


func test_a_scene_tree_timer_runs_faster_too() -> void:
	fast_forward(8)
	var started := Time.get_ticks_msec()
	await tree.create_timer(2.0).timeout
	var real_seconds := float(Time.get_ticks_msec() - started) / 1000.0
	assert_true(real_seconds < 1.5, "a two second timer took %.2f real seconds" % real_seconds)


func test_one_returns_to_normal_speed_mid_test() -> void:
	var ticks := Engine.physics_ticks_per_second
	fast_forward(6)
	fast_forward(1)
	assert_eq(Engine.physics_ticks_per_second, ticks)
	assert_almost_eq(Engine.time_scale, 1.0)


func test_changing_speed_twice_does_not_compound() -> void:
	var ticks := Engine.physics_ticks_per_second
	fast_forward(4)
	fast_forward(3)
	assert_eq(Engine.physics_ticks_per_second, ticks * 3, "the factor is absolute, not cumulative")
	assert_almost_eq(Engine.time_scale, 3.0)


func test_a_factor_below_one_is_treated_as_normal_speed() -> void:
	var ticks := Engine.physics_ticks_per_second
	fast_forward(0)
	assert_eq(Engine.physics_ticks_per_second, ticks)
	fast_forward(-5)
	assert_almost_eq(Engine.time_scale, 1.0)


func _watch_physics() -> void:
	_probe = PhysicsProbe.new()
	(_probe as PhysicsProbe).stepped.connect(_on_stepped)
	add_node(_probe)


func _on_stepped(delta: float) -> void:
	_steps += 1
	_last_delta = delta


## Reports the delta each physics step was given.
class PhysicsProbe:
	extends Node

	signal stepped(delta: float)

	func _physics_process(delta: float) -> void:
		stepped.emit(delta)
