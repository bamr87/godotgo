class_name Player
extends CharacterBody3D
## First-person character controller built for momentum.
##
## Movement is integrated in [method _physics_process]; mouse look comes from
## raw deltas in [method _unhandled_input] and stick look from the
## [code]look_*[/code] actions. Every tunable is exported, and
## [MoveEnvelope] reads them to decide what a sector may ask of the player, so
## the controller and the level validator can never disagree.
##
## The verbs: run and sprint; a jump with coyote time and a buffer; one more
## jump in the air; a dash that ignores gravity for its length; and momentum
## that the air does not take away, so speed from a dash, a sprint or a boost
## strip carries across the gap it was built up for.
##
## Physics: layer 2 (player), mask 1 (world).

## Emitted when the player leaves the floor because of a jump.
signal jumped
## Emitted when the second, mid-air jump is spent.
signal double_jumped
## Emitted when a dash starts.
signal dashed
## Emitted when a jump pad throws the player.
signal launched
## Emitted when the player touches the floor after being airborne.
## [param fall_speed] is the downward speed (m/s, positive) at the moment of contact.
signal landed(fall_speed: float)

const ACTION_FORWARD := &"move_forward"
const ACTION_BACK := &"move_back"
const ACTION_LEFT := &"move_left"
const ACTION_RIGHT := &"move_right"
const ACTION_JUMP := &"jump"
const ACTION_SPRINT := &"sprint"
const ACTION_DASH := &"dash"
const ACTION_LOOK_LEFT := &"look_left"
const ACTION_LOOK_RIGHT := &"look_right"
const ACTION_LOOK_UP := &"look_up"
const ACTION_LOOK_DOWN := &"look_down"
## Seconds after a boost strip during which the ground brakes only gently, so
## the speed survives long enough to be jumped with.
const BOOST_CARRY := 0.9
## Fraction of [member acceleration] the ground applies while a boost carries.
const BOOST_GRIP := 0.12
## How quickly the walking bob cycles, in radians per metre travelled.
const BOB_FREQUENCY := 1.9
## Camera shake at full trauma, in metres.
const SHAKE_OFFSET := Vector2(0.11, 0.08)

@export_group("Movement")
## Ground speed in m/s.
@export_range(0.0, 50.0, 0.1) var speed := 7.0
## Speed multiplier while [constant ACTION_SPRINT] is held.
@export_range(1.0, 5.0, 0.05) var sprint_multiplier := 1.45
## Horizontal acceleration on the ground in m/s^2.
@export_range(1.0, 200.0, 1.0) var acceleration := 60.0
## Fraction of [member acceleration] available while airborne. It steers the
## momentum the player already has; it never brakes it.
@export_range(0.0, 1.0, 0.05) var air_control := 0.35
## Multiple of the project's gravity this body falls at. Above 1 the jump is
## snappier than the engine default, which reads as weight in first person.
@export_range(0.1, 5.0, 0.05) var gravity_scale := 2.2
## Upward velocity applied when jumping, in m/s.
@export_range(0.0, 30.0, 0.1) var jump_velocity := 8.0
## Upward velocity of the second jump, taken in the air, in m/s.
@export_range(0.0, 30.0, 0.1) var double_jump_velocity := 7.5
## Seconds after walking off a ledge during which a jump is still accepted.
@export_range(0.0, 0.5, 0.01) var coyote_time := 0.1
## Seconds before landing during which a jump press is remembered.
@export_range(0.0, 0.5, 0.01) var jump_buffer := 0.12

@export_group("Dash")
## Speed held for the length of a dash, in m/s.
@export_range(0.0, 60.0, 0.5) var dash_speed := 18.0
## Seconds a dash lasts. Gravity is suspended for exactly this long.
@export_range(0.02, 1.0, 0.01) var dash_time := 0.16
## Seconds before the next dash.
@export_range(0.0, 10.0, 0.05) var dash_cooldown := 1.0

@export_group("Look")
## Radians of rotation per pixel of mouse movement.
@export_range(0.0005, 0.02, 0.0001) var mouse_sensitivity := 0.002
## Radians per second at full stick deflection.
@export_range(0.5, 10.0, 0.1) var stick_sensitivity := 3.2
## Maximum pitch (up or down) in radians.
@export_range(0.0, 1.57, 0.01) var pitch_limit := 1.4
## Node rotated for pitch. Defaults to the child named [code]CameraPivot[/code].
@export var camera_pivot: Node3D

@export_group("Feel")
## Field of view at rest, in degrees.
@export_range(40.0, 120.0, 1.0) var base_fov := 80.0
## Extra degrees of field of view at dash speed.
@export_range(0.0, 40.0, 0.5) var fov_kick := 14.0
## Height of the walking bob, in metres.
@export_range(0.0, 0.2, 0.005) var bob_height := 0.03
## Furthest the camera dips on a hard landing, in metres.
@export_range(0.0, 0.5, 0.01) var landing_dip := 0.16

## While false the player ignores every input: movement, jumps, the dash and
## looking. Gravity still applies. The sector clears it when a panel is open.
var control_enabled := true
## Camera shake. Anything may [method Shake.add] to it.
var shake := Shake.new(11)

var _coyote_timer := 0.0
var _jump_buffer_timer := 0.0
var _air_jumps := 1
var _dash_timer := 0.0
var _dash_cooldown_left := 0.0
var _dash_direction := Vector3.ZERO
var _dash_exit_speed := 0.0
var _boost_timer := 0.0
var _bob_phase := 0.0
var _dip := 0.0
var _pivot_rest_y := 0.0
var _pitch := 0.0

@onready var _camera: Camera3D = get_node_or_null(^"CameraPivot/Camera3D")


func _ready() -> void:
	if camera_pivot == null:
		camera_pivot = get_node_or_null(^"CameraPivot")
	assert(camera_pivot != null, "Player needs a camera_pivot Node3D")
	_pivot_rest_y = camera_pivot.position.y
	shake.max_offset = SHAKE_OFFSET
	shake.max_roll = 0.03
	if _camera != null:
		_camera.fov = base_fov
	# The dummy display has no pointer to capture, and capturing one on a real
	# desktop during an automated run would take it from whoever is sitting there.
	if DisplayServer.get_name() != "headless":
		set_mouse_captured(true)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and is_mouse_captured() and control_enabled:
		look((event as InputEventMouseMotion).relative * mouse_sensitivity)


func _process(delta: float) -> void:
	if control_enabled:
		var stick := Input.get_vector(
			ACTION_LOOK_LEFT, ACTION_LOOK_RIGHT, ACTION_LOOK_UP, ACTION_LOOK_DOWN
		)
		if stick != Vector2.ZERO:
			# Squared response: fine aim near the centre, a fast turn at the rim.
			look(stick * stick.length() * stick_sensitivity * delta)
	_update_camera_feel(delta)


func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()
	_update_timers(delta, on_floor)
	if on_floor:
		_air_jumps = 1

	if control_enabled and Input.is_action_just_pressed(ACTION_DASH):
		try_dash()

	if _dash_timer > 0.0:
		_dash_timer = maxf(_dash_timer - delta, 0.0)
		if _dash_timer == 0.0:
			_end_dash()
	elif not on_floor:
		velocity.y -= gravity() * delta

	if _jump_buffer_timer > 0.0:
		if _coyote_timer > 0.0:
			_jump()
		elif _air_jumps > 0 and not on_floor:
			_double_jump()

	_apply_movement(delta, on_floor)
	# move_and_slide() cancels the vertical velocity on contact, so sample it first.
	var vertical_speed := velocity.y
	move_and_slide()
	if is_on_floor() and not on_floor:
		var fall_speed := maxf(-vertical_speed, 0.0)
		_dip = minf(fall_speed * 0.014, landing_dip)
		landed.emit(fall_speed)


## Downward acceleration this body falls at, in m/s^2.
func gravity() -> float:
	return float(ProjectSettings.get_setting("physics/3d/default_gravity")) * gravity_scale


## Captures or releases the mouse cursor.
func set_mouse_captured(captured: bool) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if captured else Input.MOUSE_MODE_VISIBLE


func is_mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## Desired horizontal movement direction in world space, or [constant Vector3.ZERO].
func get_wish_direction() -> Vector3:
	if not control_enabled:
		return Vector3.ZERO
	var input_dir := Input.get_vector(ACTION_LEFT, ACTION_RIGHT, ACTION_FORWARD, ACTION_BACK)
	return (global_transform.basis * Vector3(input_dir.x, 0.0, input_dir.y)).normalized()


## The direction the body faces, flattened onto the ground.
func forward() -> Vector3:
	var ahead := -global_transform.basis.z
	ahead.y = 0.0
	return ahead.normalized()


## Speed over the ground in m/s, ignoring rise and fall.
func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## Turns the view by [param amount] radians: x is yaw to the right, y is pitch
## downwards, matching both the mouse and the stick.
func look(amount: Vector2) -> void:
	rotate_y(-amount.x)
	# The pitch is kept as a number and written out, not read back from the
	# node: an angle read back from a rotation wraps, and a clamp on a wrapped
	# angle lets a fast flick put the camera upside down.
	_pitch = clampf(_pitch - amount.y, -pitch_limit, pitch_limit)
	camera_pivot.rotation.x = _pitch


## Starts a dash along the held direction, or straight ahead with none held.
## Returns false while the cooldown is running.
func try_dash() -> bool:
	if _dash_cooldown_left > 0.0 or _dash_timer > 0.0:
		return false
	var direction := get_wish_direction()
	if direction == Vector3.ZERO:
		direction = forward()
	# Leaving a dash at less than the speed it was entered with would make it a
	# brake, so whatever was being carried comes out the other side.
	_dash_exit_speed = maxf(horizontal_speed(), speed * sprint_multiplier)
	_dash_direction = direction
	_dash_timer = dash_time
	_dash_cooldown_left = dash_cooldown
	velocity = direction * dash_speed
	dashed.emit()
	return true


## True while a dash is in progress.
func is_dashing() -> bool:
	return _dash_timer > 0.0


## How ready the dash is, from 0.0 (just used) to 1.0 (available).
func dash_charge() -> float:
	if dash_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - _dash_cooldown_left / dash_cooldown, 0.0, 1.0)


## True while the mid-air jump has not been spent.
func has_air_jump() -> bool:
	return _air_jumps > 0


## Throws the player upwards at [param vertical_speed] m/s, as a jump pad does,
## and hands back the mid-air jump and the dash so the flight can be steered.
func launch(vertical_speed: float) -> void:
	velocity.y = vertical_speed
	_air_jumps = 1
	_dash_cooldown_left = 0.0
	_dash_timer = 0.0
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	launched.emit()


## Sets the speed over the ground to at least [param boost_speed] along
## [param direction], as a boost strip does. The ground then brakes gently for
## [constant BOOST_CARRY] seconds so the speed can be taken into a jump.
func apply_boost(direction: Vector3, boost_speed: float) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z).normalized()
	if flat == Vector3.ZERO:
		return
	var carried := maxf(Vector3(velocity.x, 0.0, velocity.z).dot(flat), boost_speed)
	velocity.x = flat.x * carried
	velocity.z = flat.z * carried
	_boost_timer = BOOST_CARRY


## Puts the player at [param at] facing [param yaw] radians, at rest, with
## every timer cleared: a spawn or a return to a checkpoint.
func teleport(at: Vector3, yaw: float) -> void:
	global_position = at
	velocity = Vector3.ZERO
	rotation = Vector3(0.0, yaw, 0.0)
	_pitch = 0.0
	camera_pivot.rotation.x = 0.0
	_dash_timer = 0.0
	_dash_cooldown_left = 0.0
	_boost_timer = 0.0
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_air_jumps = 1
	reset_physics_interpolation()


func _update_timers(delta: float, on_floor: bool) -> void:
	_coyote_timer = coyote_time if on_floor else maxf(_coyote_timer - delta, 0.0)
	_dash_cooldown_left = maxf(_dash_cooldown_left - delta, 0.0)
	_boost_timer = maxf(_boost_timer - delta, 0.0)
	if control_enabled and Input.is_action_just_pressed(ACTION_JUMP):
		_jump_buffer_timer = jump_buffer
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)


func _jump() -> void:
	velocity.y = jump_velocity
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	jumped.emit()


func _double_jump() -> void:
	velocity.y = double_jump_velocity
	_air_jumps -= 1
	_jump_buffer_timer = 0.0
	double_jumped.emit()


func _end_dash() -> void:
	velocity.x = _dash_direction.x * _dash_exit_speed
	velocity.z = _dash_direction.z * _dash_exit_speed


func _apply_movement(delta: float, on_floor: bool) -> void:
	if _dash_timer > 0.0:
		velocity = _dash_direction * dash_speed
		return
	var target_speed := speed
	if control_enabled and Input.is_action_pressed(ACTION_SPRINT):
		target_speed *= sprint_multiplier
	var wish := get_wish_direction()
	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	if on_floor:
		var grip := acceleration
		if _boost_timer > 0.0 and horizontal.length() > target_speed:
			grip *= BOOST_GRIP
		horizontal = horizontal.move_toward(wish * target_speed, grip * delta)
	elif wish != Vector3.ZERO:
		# In the air input turns the momentum already there, and can add up to
		# running speed, but letting go of the stick takes nothing away.
		var carried := maxf(horizontal.length(), target_speed)
		horizontal = horizontal.move_toward(wish * carried, acceleration * air_control * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z


func _update_camera_feel(delta: float) -> void:
	var pace := horizontal_speed()
	if is_on_floor() and pace > 0.5:
		_bob_phase += pace * delta * BOB_FREQUENCY
	_dip = lerpf(_dip, 0.0, 1.0 - exp(-9.0 * delta))
	var bob := sin(_bob_phase) * bob_height * clampf(pace / maxf(speed, 0.01), 0.0, 1.0)
	camera_pivot.position.y = _pivot_rest_y + bob - _dip
	shake.update(delta)
	if _camera == null:
		return
	var excess := clampf((pace - speed) / maxf(dash_speed - speed, 0.01), 0.0, 1.0)
	_camera.fov = lerpf(_camera.fov, base_fov + fov_kick * excess, 1.0 - exp(-10.0 * delta))
	var offset := shake.offset()
	_camera.h_offset = offset.x
	_camera.v_offset = offset.y
	_camera.rotation.z = shake.roll()
