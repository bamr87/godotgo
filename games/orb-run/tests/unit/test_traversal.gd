extends GodotGoTest
## The validator and the physics engine, held to each other.
##
## [SectorValidator] accepts a move because an equation says the player can
## make it. Each test here builds the hardest version of a move the validator
## accepts, out of the same boxes the game uses, and then makes it with the
## real controller and nothing but button presses. If the controller is retuned
## so that a move stops being possible while the validator still allows it,
## this is the suite that fails.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const HEADER := "time: 60\ngold: 30\nsilver: 15\nhazard_start: -9\nhazard_speed: 0.2\n"
## Game time runs this many times faster than real time in these tests. Each
## physics step is still a sixtieth of a second (see GodotGoTest.fast_forward),
## so the controller is the one a player gets; only the waiting is shorter.
const SPEED := 4

var _root: Node3D
var _player: Player
var _def: SectorDef
var _envelope: MoveEnvelope


func before_each() -> void:
	fast_forward(SPEED)
	Game.reset()
	_root = Node3D.new()
	add_node(_root)


func after_each() -> void:
	for action in [
		Player.ACTION_FORWARD, Player.ACTION_SPRINT, Player.ACTION_JUMP, Player.ACTION_DASH
	]:
		Input.action_release(action)
	await free_node(_root)
	Game.reset()


## Builds a one-row sector running east and stands the player on its spawn.
func _build(ground: String, things: String, header: String = HEADER) -> void:
	var text := "%sfacing: east\n[height]\n%s\n[entities]\n%s" % [header, ground, things]
	_def = SectorDef.parse(text)
	# These one-row courses have no orbs; anything else wrong is a typo here.
	for error in _def.errors:
		assert_true(error.begins_with("no orbs"), "fixture: %s" % error)
	var built := SectorBuilder.new().build(_def, _root, SectorLook.new())
	_player = PLAYER_SCENE.instantiate() as Player
	_root.add_child(_player)
	_player.teleport(built.spawn_position, built.spawn_yaw)
	_envelope = MoveEnvelope.from_player(_player)
	await physics_frames(10)


func _accepted(from_x: int, to_x: int, envelope: MoveEnvelope = null) -> bool:
	var using := envelope if envelope != null else _envelope
	return SectorValidator.move_time(_def, using, Vector2i(from_x, 0), Vector2i(to_x, 0)) > 0.0


## The player's envelope with the second jump and the dash taken away, to ask
## the validator what one plain jump is trusted with.
func _single_jump_only() -> MoveEnvelope:
	var envelope := MoveEnvelope.from_player(_player)
	envelope.double_jump_velocity = 0.0
	envelope.dash_distance = 0.0
	return envelope


## Holds forward (and sprint, if asked), jumps once the player is within
## [param margin] metres of [param edge_x], jumps again at the top of the first
## jump when [param double] is set, and returns once the player is standing on
## something past [param beyond_x] or [param frames] run out.
func _run_and_jump(
	edge_x: float, beyond_x: float, sprint: bool, double: bool, frames: int = 240
) -> bool:
	Input.action_press(Player.ACTION_FORWARD)
	if sprint:
		Input.action_press(Player.ACTION_SPRINT)
	var jumped_at := -1
	var doubled := false
	for i in frames:
		await tree.physics_frame
		Input.action_release(Player.ACTION_JUMP)
		var x := _player.global_position.x
		if jumped_at < 0 and _player.is_on_floor() and x >= edge_x - 0.45:
			Input.action_press(Player.ACTION_JUMP)
			jumped_at = i
		elif double and not doubled and jumped_at >= 0 and _player.velocity.y <= 0.3:
			if i > jumped_at + 3:
				Input.action_press(Player.ACTION_JUMP)
				doubled = true
		if jumped_at >= 0 and i > jumped_at + 5 and _player.is_on_floor() and x > beyond_x:
			return true
	return false


func test_a_single_jump_climbs_one_level() -> void:
	await _build("1122", "S..G")
	assert_true(_accepted(1, 2))
	var landed := await _run_and_jump(4.0, 4.0, false, false)
	assert_true(landed, "ended at %s" % _player.global_position)
	assert_almost_eq(_player.global_position.y, 2.0, 0.1)


func test_a_double_jump_climbs_two_levels() -> void:
	await _build("1133", "S..G")
	assert_true(_accepted(1, 2))
	var landed := await _run_and_jump(4.0, 4.0, false, true)
	assert_true(landed, "ended at %s" % _player.global_position)
	assert_almost_eq(_player.global_position.y, 3.0, 0.1)


func test_the_validator_stops_a_level_short_of_what_the_controller_can_scrape() -> void:
	# Three levels is 3 m and a double jump tops out at 2.8 m, so the validator
	# refuses it. A capsule pressed into a ledge does ride up over its lip, and a
	# perfectly timed double jump just makes it, but a sector may not depend on
	# that. The margin is the point.
	await _build("1144", "S..G")
	assert_false(_accepted(1, 2), "the validator will not ask for this")
	assert_true(_envelope.double_jump_apex() < 3.0)


func test_four_levels_is_refused_and_really_is_out_of_reach() -> void:
	await _build("1155", "S..G")
	assert_false(_accepted(1, 2))
	var landed := await _run_and_jump(4.0, 4.0, false, true, 150)
	assert_false(landed, "and the controller cannot do it: %s" % _player.global_position)


func test_a_sprinting_jump_clears_the_widest_gap_a_single_jump_is_trusted_with() -> void:
	# Three cells of void, six metres: the validator's limit for one jump.
	await _build("111...111", "S.......G")
	assert_true(_accepted(2, 6, _single_jump_only()))
	var wider := SectorDef.parse(HEADER + "[height]\n111....111\n[entities]\nS........G")
	assert_eq(
		SectorValidator.move_time(wider, _single_jump_only(), Vector2i(2, 0), Vector2i(7, 0)),
		-1.0,
		"four cells is past a single jump"
	)
	var landed := await _run_and_jump(6.0, 12.0, true, false)
	assert_true(landed, "ended at %s" % _player.global_position)
	assert_almost_eq(_player.global_position.y, 1.0, 0.1)


func test_a_double_jump_clears_four_cells_of_void() -> void:
	await _build("111....111", "S........G")
	assert_true(_accepted(2, 7))
	var landed := await _run_and_jump(6.0, 14.0, true, true)
	assert_true(landed, "ended at %s" % _player.global_position)
	assert_almost_eq(_player.global_position.y, 1.0, 0.1)


func test_a_dash_adds_its_distance_to_a_jump() -> void:
	await _build("111.....111", "S.........G")
	assert_true(_accepted(2, 8), "five cells: a double jump and a dash together")
	Input.action_press(Player.ACTION_FORWARD)
	Input.action_press(Player.ACTION_SPRINT)
	var stage := 0
	var landed := false
	for i in 260:
		await tree.physics_frame
		Input.action_release(Player.ACTION_JUMP)
		var x := _player.global_position.x
		if stage == 0 and _player.is_on_floor() and x >= 5.55:
			Input.action_press(Player.ACTION_JUMP)
			stage = 1
		elif stage == 1 and _player.velocity.y <= 0.3 and not _player.is_on_floor():
			Input.action_press(Player.ACTION_JUMP)
			stage = 2
		elif stage == 2 and _player.velocity.y <= 0.3:
			_player.try_dash()
			stage = 3
		elif stage == 3 and _player.is_on_floor() and x > 16.0:
			landed = true
			break
	assert_true(landed, "ended at %s" % _player.global_position)


func test_a_pad_lifts_the_player_four_levels_onto_a_ledge_two_cells_away() -> void:
	await _build("11..5", "SJ..G", HEADER + "pad_height: 5\n")
	assert_true(_accepted(1, 4))
	Input.action_press(Player.ACTION_FORWARD)
	var landed := false
	for i in 200:
		await tree.physics_frame
		if _player.is_on_floor() and _player.global_position.y > 4.5:
			landed = true
			break
	assert_true(landed, "ended at %s" % _player.global_position)
	assert_almost_eq(_player.global_position.y, 5.0, 0.1)
	assert_true(_player.global_position.x > 8.0, "on the ledge, not hanging off its face")


func test_a_boost_strip_carries_a_single_jump_across_four_cells() -> void:
	await _build("111....111", "S.>......G")
	assert_true(_accepted(2, 7, _single_jump_only()), "the strip alone makes it a single jump")
	var landed := await _run_and_jump(6.0, 14.0, false, false)
	assert_true(landed, "ended at %s" % _player.global_position)
	assert_almost_eq(_player.global_position.y, 1.0, 0.1)


func test_the_same_gap_without_the_strip_is_not_a_single_jump() -> void:
	await _build("111....111", "S........G")
	assert_false(_accepted(2, 7, _single_jump_only()))
	var landed := await _run_and_jump(6.0, 14.0, false, false, 150)
	assert_false(landed, "a walking single jump falls short: %s" % _player.global_position)


func test_a_platform_can_be_boarded_ridden_and_left() -> void:
	await _build("111..1111", "S.1..1..G")
	assert_true(_accepted(2, 5), "the ride is an edge")
	assert_true(_accepted(1, 2), "stepping onto the platform's end is a move the validator allows")
	var mover := _root.get_node(^"Movers").get_child(0) as Mover
	# A platform starts its cycle at home, so it is still there: step on, and
	# ride without touching anything until it is at the far end.
	assert_true(mover.global_position.x < 5.3, "still at its near end")
	_player.teleport(mover.global_position + Vector3(0.0, 0.05, 0.0), -PI * 0.5)
	var carried := false
	for i in 400:
		await tree.physics_frame
		if mover.global_position.x > 10.7:
			carried = true
			break
	assert_true(carried, "the platform reached the far end")
	assert_true(_player.is_on_floor(), "with the player still on it")
	assert_almost_eq(_player.global_position.x, mover.global_position.x, 0.4)
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(40)
	assert_true(_player.is_on_floor())
	assert_true(_player.global_position.x > 12.0, "and they walked off onto the far side")
	assert_almost_eq(_player.global_position.y, 1.0, 0.15)
