extends GodotGoTest
## The player's reach as numbers. These are the figures the sector validator
## trusts, so they are checked against the equations and, in test_player.gd,
## against the physics engine.

const PLAYER_SCENE := preload("res://scenes/player.tscn")

var _envelope: MoveEnvelope


func before_each() -> void:
	_envelope = MoveEnvelope.new()
	_envelope.gravity = 20.0
	_envelope.run_speed = 6.0
	_envelope.sprint_speed = 10.0
	_envelope.jump_velocity = 8.0
	_envelope.double_jump_velocity = 6.0
	_envelope.dash_distance = 3.0


func test_a_jump_rises_v_squared_over_two_g() -> void:
	assert_almost_eq(_envelope.jump_apex(), 1.6)
	assert_almost_eq(_envelope.apex(6.0), 0.9)
	assert_almost_eq(_envelope.double_jump_apex(), 2.5)


func test_a_pad_is_given_exactly_the_speed_its_height_needs() -> void:
	var velocity := _envelope.launch_velocity(5.0)
	assert_almost_eq(_envelope.apex(velocity), 5.0)
	assert_eq(_envelope.launch_velocity(-1.0), 0.0)


func test_air_time_to_the_same_height_is_twice_the_climb() -> void:
	assert_almost_eq(_envelope.air_time(0.0, 8.0), 0.8)


func test_a_drop_hangs_longer_and_a_climb_shorter() -> void:
	var flat := _envelope.air_time(0.0, 8.0)
	assert_true(_envelope.air_time(-3.0, 8.0) > flat)
	assert_true(_envelope.air_time(1.0, 8.0) < flat)
	assert_almost_eq(_envelope.air_time(1.6, 8.0), 0.4, 0.001, "exactly the apex: the climb alone")


func test_a_rise_above_the_apex_is_refused() -> void:
	assert_eq(_envelope.air_time(1.7, 8.0), -1.0)
	assert_eq(_envelope.reach(1.7, 10.0), -1.0)
	assert_eq(_envelope.double_air_time(2.6, 8.0), -1.0)


func test_a_double_jump_reaches_what_a_single_cannot() -> void:
	assert_true(_envelope.double_air_time(2.0, 8.0) > 0.0)
	assert_true(_envelope.reach(2.0, 10.0, true) > 0.0)
	assert_true(_envelope.reach(0.0, 10.0, true) > _envelope.reach(0.0, 10.0))


func test_reach_is_speed_times_air_time_plus_the_dash() -> void:
	assert_almost_eq(_envelope.reach(0.0, 10.0), 8.0)
	assert_almost_eq(_envelope.reach(0.0, 10.0, false, true), 11.0)
	assert_almost_eq(_envelope.reach(0.0, 5.0), 4.0)


func test_it_is_read_off_the_players_own_tunables() -> void:
	var player := PLAYER_SCENE.instantiate() as Player
	var envelope := MoveEnvelope.from_player(player)
	assert_almost_eq(envelope.gravity, player.gravity())
	assert_almost_eq(envelope.run_speed, player.speed)
	assert_almost_eq(envelope.sprint_speed, player.speed * player.sprint_multiplier)
	assert_almost_eq(envelope.jump_velocity, player.jump_velocity)
	assert_almost_eq(envelope.double_jump_velocity, player.double_jump_velocity)
	assert_almost_eq(envelope.dash_distance, player.dash_speed * player.dash_time)
	assert_almost_eq(envelope.boost_speed, BoostStrip.DEFAULT_SPEED)
	player.jump_velocity = 4.0
	assert_true(
		MoveEnvelope.from_player(player).jump_apex() < envelope.jump_apex(),
		"retuning the player retunes the envelope"
	)
	player.free()
