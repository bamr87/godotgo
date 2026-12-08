class_name Ship
extends CharacterBody2D
## The player's ship: fly, aim, hold to fire, dash.
##
## It is twin-stick on every device. On a keyboard the pointer aims and a held
## button fires; on a gamepad the right stick does both, aiming where it is
## pushed and firing for as long as it is deflected. The ship follows whichever
## was used last.
##
## The pointer is read from [InputEventMouseMotion] events, not by asking the
## display server where the cursor is. An event carries its own position, so a
## scripted pointer (the screenshot driver, a test) aims the ship exactly as a
## real one does, including on Wayland, where a program may not move the
## cursor.
##
## Movement, aim and trigger also fall back to plain variables when
## [member use_input_override] is set, which is what lets the whole shooting
## loop be driven from a headless test with no display and no input map.
##
## The ship knows nothing about bullets or hull. It emits [signal fired] with a
## muzzle and a direction, and the arena decides what comes out; it reports
## [method is_invulnerable], and the arena decides whether a hit counts.
##
## Physics: layer 2 (player), mask 1 (world).

## Emitted by [method try_fire]. [param from] is the muzzle in world space and
## [param direction] is a unit vector.
signal fired(from: Vector2, direction: Vector2)
## Emitted by [method try_dash] when a dash begins.
signal dashed(direction: Vector2)

const ACTION_UP := &"move_up"
const ACTION_DOWN := &"move_down"
const ACTION_LEFT := &"move_left"
const ACTION_RIGHT := &"move_right"
const ACTION_AIM_UP := &"aim_up"
const ACTION_AIM_DOWN := &"aim_down"
const ACTION_AIM_LEFT := &"aim_left"
const ACTION_AIM_RIGHT := &"aim_right"
const ACTION_FIRE := &"fire"
const ACTION_DASH := &"dash"
## How far the right stick must be pushed before it aims and fires.
const STICK_THRESHOLD := 0.35
## Seconds per animation cell of the engine flame.
const FRAME_TIME := 0.08

## Top speed in pixels per second. The arena sets it from the build.
@export_range(20.0, 1000.0, 5.0) var speed := 250.0
## Acceleration towards the wished-for velocity, in pixels per second squared.
@export_range(10.0, 8000.0, 10.0) var acceleration := 2200.0
## Deceleration when no direction is held. Higher than [member acceleration]
## so the ship stops crisply, which matters when dodging between drones.
@export_range(10.0, 8000.0, 10.0) var friction := 2800.0
## Seconds between shots while the trigger is held. Set from the build.
@export_range(0.02, 2.0, 0.01) var fire_interval := 0.2
## Distance from the ship's centre that bullets appear at, so a shot does not
## start inside the ship's own collision circle.
@export_range(0.0, 64.0, 1.0) var muzzle_offset := 22.0
## Speed of a dash in pixels per second.
@export_range(100.0, 3000.0, 10.0) var dash_speed := 860.0
## Seconds a dash lasts.
@export_range(0.02, 1.0, 0.01) var dash_time := 0.17
## Seconds of invulnerability a dash grants, a little longer than the dash
## itself so its end is forgiving.
@export_range(0.0, 2.0, 0.01) var dash_invulnerability := 0.3
## Seconds before the dash is ready again. Set from the build.
@export_range(0.05, 10.0, 0.05) var dash_cooldown := 1.6
## Distance from the ship's centre the orbit blades circle at.
@export_range(10.0, 200.0, 1.0) var blade_orbit := 70.0
## Blade revolutions per second.
@export_range(0.1, 5.0, 0.05) var blade_spin := 0.75

## Movement wish used instead of the input map while [member use_input_override]
## is true. Longer than one unit is clamped, so it cannot outrun the input map.
var input_override := Vector2.ZERO
## World point aimed at instead of the pointer while [member use_input_override]
## is true.
var aim_override := Vector2.RIGHT
## Trigger-held flag used instead of the fire action while
## [member use_input_override] is true.
var fire_override := false
## Switches the three overrides above on.
var use_input_override := false

var _aim := Vector2.RIGHT
var _cooldown := 0.0
var _pointer := Vector2.ZERO
var _pointer_seen := false
var _stick_aiming := false
var _dash_left := 0.0
var _dash_ready_in := 0.0
var _dash_direction := Vector2.RIGHT
var _invulnerable_for := 0.0
var _blade_angle := 0.0
var _anim_time := 0.0
var _ghost_timer := 0.0

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _flash: Sprite2D = $Muzzle
@onready var _blades: Node2D = $Blades


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_pointer = (event as InputEventMouseMotion).position
		_pointer_seen = true
		_stick_aiming = false


func _physics_process(delta: float) -> void:
	_cooldown = maxf(_cooldown - delta, 0.0)
	_dash_ready_in = maxf(_dash_ready_in - delta, 0.0)
	_invulnerable_for = maxf(_invulnerable_for - delta, 0.0)
	if not use_input_override and Input.is_action_just_pressed(ACTION_DASH):
		try_dash()
	if _dash_left > 0.0:
		_dash_left = maxf(_dash_left - delta, 0.0)
		velocity = _dash_direction * dash_speed
		_leave_ghost(delta)
	else:
		var wish := move_direction()
		if wish.is_zero_approx():
			velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
		else:
			velocity = velocity.move_toward(wish * speed, acceleration * delta)
	move_and_slide()
	_sprite.rotation = aim_direction().angle()
	_animate(delta)
	if wants_fire():
		try_fire()


## The movement wish, at most one unit long.
func move_direction() -> Vector2:
	if use_input_override:
		return input_override.limit_length(1.0)
	return Input.get_vector(ACTION_LEFT, ACTION_RIGHT, ACTION_UP, ACTION_DOWN)


## The right stick, or zero below [constant STICK_THRESHOLD] and under override.
func stick_aim() -> Vector2:
	if use_input_override:
		return Vector2.ZERO
	var stick := Input.get_vector(
		ACTION_AIM_LEFT, ACTION_AIM_RIGHT, ACTION_AIM_UP, ACTION_AIM_DOWN, 0.1
	)
	return stick if stick.length() >= STICK_THRESHOLD else Vector2.ZERO


## The world point the ship is aiming at.
func aim_point() -> Vector2:
	if use_input_override:
		return aim_override
	if _pointer_seen and not _stick_aiming:
		return get_canvas_transform().affine_inverse() * _pointer
	return global_position + _aim * 100.0


## A unit vector along the aim. A deflected right stick wins; otherwise it
## points at [method aim_point]. When that sits exactly on the ship the last
## good direction is kept, so the ship never snaps to east.
func aim_direction() -> Vector2:
	var stick := stick_aim()
	if stick != Vector2.ZERO:
		_stick_aiming = true
		_aim = stick.normalized()
		return _aim
	var offset := aim_point() - global_position
	if offset.length_squared() > 0.0001:
		_aim = offset.normalized()
	return _aim


## True while the trigger is held, or the right stick is deflected.
func wants_fire() -> bool:
	if use_input_override:
		return fire_override
	return Input.is_action_pressed(ACTION_FIRE) or stick_aim() != Vector2.ZERO


## True when [method try_fire] would produce a shot right now.
func can_fire() -> bool:
	return _cooldown <= 0.0


## Fires if the cooldown has elapsed, emitting [signal fired]. Returns whether a
## shot was actually taken.
func try_fire() -> bool:
	if not can_fire():
		return false
	_cooldown = fire_interval
	var direction := aim_direction()
	_flash.visible = true
	_flash.position = direction * muzzle_offset
	_flash.modulate.a = 1.0
	fired.emit(global_position + direction * muzzle_offset, direction)
	return true


## True when [method try_dash] would start a dash right now.
func can_dash() -> bool:
	return _dash_ready_in <= 0.0 and _dash_left <= 0.0


## How ready the dash is, from 0.0 (just used) to 1.0 (ready).
func dash_charge() -> float:
	if dash_cooldown <= 0.0:
		return 1.0
	return clampf(1.0 - _dash_ready_in / dash_cooldown, 0.0, 1.0)


## Dashes in the direction being flown, or the direction being aimed when the
## ship is standing still. Returns whether a dash began.
func try_dash() -> bool:
	if not can_dash():
		return false
	var wish := move_direction()
	_dash_direction = wish.normalized() if not wish.is_zero_approx() else aim_direction()
	_dash_left = dash_time
	_dash_ready_in = dash_cooldown
	grant_invulnerability(dash_invulnerability)
	dashed.emit(_dash_direction)
	return true


## True while a dash is carrying the ship.
func is_dashing() -> bool:
	return _dash_left > 0.0


## True while hits must not count: mid-dash, or just after the last hit.
func is_invulnerable() -> bool:
	return _invulnerable_for > 0.0


## Makes the ship untouchable for at least [param seconds] from now. A longer
## window already running is left alone.
func grant_invulnerability(seconds: float) -> void:
	_invulnerable_for = maxf(_invulnerable_for, seconds)


## Sets how many blades circle the ship, creating or removing sprites to match.
func set_blades(count: int) -> void:
	while _blades.get_child_count() > maxi(count, 0):
		var extra := _blades.get_child(_blades.get_child_count() - 1)
		_blades.remove_child(extra)
		extra.queue_free()
	while _blades.get_child_count() < count:
		var blade := Sprite2D.new()
		blade.texture = preload("res://assets/textures/blade.png")
		_blades.add_child(blade)
	_place_blades()


## How many blades are circling.
func blade_count() -> int:
	return _blades.get_child_count()


## Where each blade is right now, in world space.
func blade_positions() -> PackedVector2Array:
	var out := PackedVector2Array()
	for blade: Node2D in _blades.get_children():
		out.append(blade.global_position)
	return out


## Places the ship and cancels its momentum, its dash and its pending shot.
func teleport_to(point: Vector2) -> void:
	global_position = point
	velocity = Vector2.ZERO
	_cooldown = 0.0
	_dash_left = 0.0


func _animate(delta: float) -> void:
	_anim_time += delta
	_sprite.frame = int(_anim_time / FRAME_TIME) % maxi(_sprite.hframes, 1)
	_flash.modulate.a = maxf(_flash.modulate.a - delta * 14.0, 0.0)
	# Blink while untouchable, so "that did not hurt" is visible.
	var blinking := is_invulnerable() and not is_dashing()
	# self_modulate: modulate is Fx.flash's, which restores whatever it found.
	_sprite.self_modulate.a = 0.35 if blinking and int(_anim_time * 20.0) % 2 == 0 else 1.0
	_blade_angle = fmod(_blade_angle + TAU * blade_spin * delta, TAU)
	_place_blades()


func _place_blades() -> void:
	var count := _blades.get_child_count()
	for i in count:
		var blade := _blades.get_child(i) as Node2D
		var angle := _blade_angle + TAU * float(i) / float(count)
		blade.position = Vector2.RIGHT.rotated(angle) * blade_orbit
		blade.rotation = -_blade_angle * 3.0


# A fading copy of the hull every few frames of a dash: the streak that makes
# the dash read as speed rather than as a teleport.
func _leave_ghost(delta: float) -> void:
	_ghost_timer -= delta
	if _ghost_timer > 0.0 or get_parent() == null:
		return
	_ghost_timer = 0.03
	var ghost := Sprite2D.new()
	ghost.texture = _sprite.texture
	ghost.hframes = _sprite.hframes
	ghost.frame = _sprite.frame
	ghost.rotation = _sprite.rotation
	ghost.position = position
	ghost.modulate = Color(0.5, 0.9, 1.0, 0.6)
	ghost.z_index = z_index - 1
	get_parent().add_child(ghost)
	var tween := ghost.create_tween()
	tween.tween_property(ghost, ^"modulate:a", 0.0, 0.22)
	tween.tween_callback(ghost.queue_free)
