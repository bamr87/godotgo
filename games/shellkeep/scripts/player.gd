class_name Player
extends CharacterBody3D
## First-person controller for walking the keep. Movement is integrated in
## [method _physics_process]; the view turns with the mouse while it is
## captured, and with the turn keys always, so the game is playable from the
## keyboard alone.
##
## The same keys that walk also type, so the controller stands still whenever
## [member controls_enabled] is false: that is the terminal having focus.

const ACTION_FORWARD := &"move_forward"
const ACTION_BACK := &"move_back"
const ACTION_LEFT := &"move_left"
const ACTION_RIGHT := &"move_right"
const ACTION_TURN_LEFT := &"turn_left"
const ACTION_TURN_RIGHT := &"turn_right"
const ACTION_SPRINT := &"sprint"

@export_group("Movement")
## Walking speed in m/s.
@export_range(0.0, 20.0, 0.1) var speed := 5.0
## Speed multiplier while [constant ACTION_SPRINT] is held.
@export_range(1.0, 3.0, 0.05) var sprint_multiplier := 1.6
## Horizontal acceleration in m/s^2.
@export_range(1.0, 200.0, 1.0) var acceleration := 40.0

@export_group("Look")
## Radians per second turned by the turn keys.
@export_range(0.5, 6.0, 0.1) var turn_speed := 2.4
## Radians of rotation per pixel of mouse movement.
@export_range(0.0005, 0.02, 0.0001) var mouse_sensitivity := 0.002
## Maximum pitch (up or down) in radians.
@export_range(0.0, 1.57, 0.01) var pitch_limit := 1.3
## Node rotated for pitch. Defaults to the child named [code]CameraPivot[/code].
@export var camera_pivot: Node3D

## False while the player is typing: movement and look are ignored.
var controls_enabled := true
## How far above the middle of the screen the point being looked at is drawn,
## as a fraction of the screen's height. The terminal covers the bottom of the
## screen, so the view is shifted up to sit in what is left; the picture is
## sheared rather than tilted, so walls stay upright.
var view_shift := 0.0:
	set(value):
		view_shift = value
		_apply_view_shift()

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _camera: Camera3D


func _ready() -> void:
	if camera_pivot == null:
		camera_pivot = get_node_or_null(^"CameraPivot")
	assert(camera_pivot != null, "Player needs a camera_pivot Node3D")
	_camera = camera_pivot.get_node_or_null(^"Camera3D")
	if _camera != null:
		# The same picture as the scene's perspective camera, as an explicit
		# frustum, which is the projection that can be moved off-centre.
		var near_height := 2.0 * _camera.near * tan(deg_to_rad(_camera.fov) * 0.5)
		_camera.set_frustum(near_height, Vector2.ZERO, _camera.near, _camera.far)
		_apply_view_shift()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and controls_enabled and is_mouse_captured():
		var motion := event as InputEventMouseMotion
		rotate_y(-motion.relative.x * mouse_sensitivity)
		camera_pivot.rotate_x(-motion.relative.y * mouse_sensitivity)
		camera_pivot.rotation.x = clampf(camera_pivot.rotation.x, -pitch_limit, pitch_limit)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= _gravity * delta
	var target := Vector3.ZERO
	if controls_enabled:
		rotate_y(Input.get_axis(ACTION_TURN_RIGHT, ACTION_TURN_LEFT) * turn_speed * delta)
		var pace := speed * (sprint_multiplier if Input.is_action_pressed(ACTION_SPRINT) else 1.0)
		target = get_wish_direction() * pace
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(target, acceleration * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	move_and_slide()


## Desired horizontal movement direction in world space, or [constant Vector3.ZERO].
func get_wish_direction() -> Vector3:
	var input_dir := Input.get_vector(ACTION_LEFT, ACTION_RIGHT, ACTION_FORWARD, ACTION_BACK)
	return (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()


## Sets the player down at [param spot] looking along [param facing], at rest
## and with a level gaze.
func place(spot: Vector3, facing: Vector3) -> void:
	global_position = spot
	rotation = Vector3(0.0, atan2(-facing.x, -facing.z), 0.0)
	camera_pivot.rotation = Vector3.ZERO
	velocity = Vector3.ZERO


## Where the eyes are, in world space.
func eye_position() -> Vector3:
	return camera_pivot.global_position


## The direction the player is looking, as a unit vector in world space.
func look_direction() -> Vector3:
	return -camera_pivot.global_transform.basis.z


func _apply_view_shift() -> void:
	if _camera != null:
		_camera.frustum_offset = Vector2(0.0, -view_shift * _camera.size)


## Captures or releases the mouse cursor.
func set_mouse_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func is_mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
