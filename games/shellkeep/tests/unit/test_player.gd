extends GodotGoTest
## The first-person controller: scene wiring, walking and turning on a real
## physics floor, and standing still while the keyboard belongs to the terminal.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const ACTIONS: Array[StringName] = [
	Player.ACTION_FORWARD,
	Player.ACTION_BACK,
	Player.ACTION_LEFT,
	Player.ACTION_RIGHT,
	Player.ACTION_TURN_LEFT,
	Player.ACTION_TURN_RIGHT,
	Player.ACTION_SPRINT,
]

var _player: Player
var _floor: StaticBody3D


func before_each() -> void:
	_floor = add_floor_3d()
	_player = add_scene(PLAYER_SCENE) as Player
	_player.global_position = Vector3(0, 0.02, 0)
	await physics_frames(10)


func after_each() -> void:
	for action in ACTIONS:
		Input.action_release(action)
	await free_node(_player)
	await free_node(_floor)


func _horizontal_speed() -> float:
	return Vector2(_player.velocity.x, _player.velocity.z).length()


func test_scene_wiring_and_physics_layers() -> void:
	assert_not_null(_player.camera_pivot)
	assert_eq(_player.camera_pivot.name, &"CameraPivot")
	assert_eq(_player.collision_layer, 2, "layer 2 = player")
	assert_eq(_player.collision_mask, 1, "collides with world only")
	assert_not_null(
		_player.get_node_or_null(^"CameraPivot/Lantern"), "a light to see a dark room by"
	)


func test_every_action_it_reads_is_in_the_input_map() -> void:
	for action in ACTIONS:
		assert_true(InputMap.has_action(action), String(action))
	assert_true(InputMap.has_action(&"terminal"))
	assert_true(InputMap.has_action(&"restart"))


func test_it_rests_on_the_floor() -> void:
	assert_true(_player.is_on_floor())
	assert_almost_eq(_player.global_position.y, 0.0, 0.05)


func test_forward_walks_north_at_walking_speed() -> void:
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(40)
	assert_true(_player.global_position.z < -1.0)
	assert_almost_eq(_horizontal_speed(), _player.speed, 0.2)
	assert_almost_eq(_player.global_position.x, 0.0, 0.01)


func test_sprint_is_faster() -> void:
	Input.action_press(Player.ACTION_FORWARD)
	Input.action_press(Player.ACTION_SPRINT)
	await physics_frames(40)
	assert_almost_eq(_horizontal_speed(), _player.speed * _player.sprint_multiplier, 0.3)


func test_releasing_the_keys_brings_it_to_rest() -> void:
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(30)
	Input.action_release(Player.ACTION_FORWARD)
	await physics_frames(30)
	assert_almost_eq(_horizontal_speed(), 0.0, 0.01)


func test_the_turn_keys_turn_without_a_mouse() -> void:
	Input.action_press(Player.ACTION_TURN_LEFT)
	await physics_frames(30)
	Input.action_release(Player.ACTION_TURN_LEFT)
	assert_true(_player.rotation.y > 0.5, "left is counter-clockwise from above")
	var turned := _player.rotation.y
	Input.action_press(Player.ACTION_TURN_RIGHT)
	await physics_frames(30)
	assert_true(_player.rotation.y < turned)


func test_it_ignores_the_keys_while_the_terminal_has_them() -> void:
	_player.controls_enabled = false
	Input.action_press(Player.ACTION_FORWARD)
	Input.action_press(Player.ACTION_TURN_LEFT)
	await physics_frames(30)
	assert_almost_eq(_player.global_position.z, 0.0, 0.01)
	assert_almost_eq(_player.rotation.y, 0.0)


func test_typing_stops_a_walk_already_under_way() -> void:
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(30)
	_player.controls_enabled = false
	await physics_frames(30)
	assert_almost_eq(_horizontal_speed(), 0.0, 0.01, "the w key is now a letter, not a step")


func test_place_sets_position_and_facing_and_stops_dead() -> void:
	Input.action_press(Player.ACTION_FORWARD)
	await physics_frames(20)
	Input.action_release(Player.ACTION_FORWARD)
	_player.camera_pivot.rotation.x = 0.6
	_player.place(Vector3(3, 0, -2), Vector3.LEFT)
	assert_eq(_player.global_position, Vector3(3, 0, -2))
	assert_eq(_player.velocity, Vector3.ZERO)
	assert_almost_eq(_player.camera_pivot.rotation.x, 0.0)
	assert_almost_eq(_player.look_direction().x, -1.0)
	assert_almost_eq(_player.look_direction().z, 0.0)
	_player.place(Vector3.ZERO, Vector3.BACK)
	assert_almost_eq(_player.look_direction().z, 1.0)


func test_forward_follows_the_way_it_faces() -> void:
	_player.place(Vector3(0, 0.02, 0), Vector3.RIGHT)
	Input.action_press(Player.ACTION_FORWARD)
	var direction := _player.get_wish_direction()
	assert_almost_eq(direction.x, 1.0)
	assert_almost_eq(direction.z, 0.0)


func test_the_eyes_are_at_head_height() -> void:
	assert_almost_eq(_player.eye_position().y - _player.global_position.y, 1.45, 0.01)


func test_shifting_the_view_moves_the_picture_not_the_gaze() -> void:
	var camera: Camera3D = _player.get_node(^"CameraPivot/Camera3D")
	var gaze := _player.look_direction()
	assert_eq(camera.projection, Camera3D.PROJECTION_FRUSTUM)
	assert_eq(camera.frustum_offset, Vector2.ZERO)
	_player.view_shift = 0.2
	assert_almost_eq(camera.frustum_offset.y, -0.2 * camera.size)
	assert_eq(_player.look_direction(), gaze)


func test_mouse_capture_toggle() -> void:
	if is_headless():
		skip("headless DisplayServer ignores mouse mode")
		return
	_player.set_mouse_captured(true)
	assert_true(_player.is_mouse_captured())
	_player.set_mouse_captured(false)
	assert_false(_player.is_mouse_captured())
