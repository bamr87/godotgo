class_name Hero
extends CharacterBody2D
## Leap's hero: a run and a jump tuned for feel, plus a wall slide, a wall jump
## and an air dash.
##
## The four ways of moving are states of a framework [StateMachine], so a test
## can ask which one the hero is in rather than infer it from a velocity:
## [constant STATE_GROUNDED], [constant STATE_AIRBORNE],
## [constant STATE_WALL_SLIDE] and [constant STATE_DASH]. Each state sets the
## velocity for the frame; [method _physics_process] then moves the body and
## picks the next state from what it hit.
##
## The hero knows nothing about the session. It announces what it did through
## signals and the level decides what that is worth, so the controller can be
## tested on a bare physics floor.
##
## It builds its own collision shape and sprite, so [code]Hero.new()[/code] is a
## complete hero. Physics: layer 2 (player), mask 1 (world) and 6 (bounds). The
## invisible walls at the ends of a level are on the bounds layer: they stop the
## hero, but they are not something to slide down or kick off.

## Emitted when a jump leaves the ground (or the coyote window).
signal jumped
## Emitted when a jump kicks off a wall. [param away] is the side it went: -1
## left, 1 right.
signal wall_jumped(away: float)
## Emitted when a dash starts, with its direction: -1 left, 1 right.
signal dashed(direction: float)
## Emitted on touchdown. [param fall_speed] is downward speed in px/s, positive.
signal landed(fall_speed: float)
## Emitted by [method bounce]: a spring or a stomped enemy threw the hero up.
signal bounced

const ACTION_LEFT := &"move_left"
const ACTION_RIGHT := &"move_right"
const ACTION_JUMP := &"jump"
const ACTION_DASH := &"dash"
## Standing or running on something.
const STATE_GROUNDED := &"grounded"
## In the air and free: rising, falling or drifting.
const STATE_AIRBORNE := &"airborne"
## In the air, pressed against a wall and falling slowly down it.
const STATE_WALL_SLIDE := &"wall_slide"
## Mid-dash: a fixed horizontal speed with gravity switched off.
const STATE_DASH := &"dash"
## Names of the sprite sheet's frames, left to right.
const FRAMES: Array[StringName] = [&"idle", &"run_a", &"run_b", &"jump", &"fall", &"wall", &"dash"]
## Size of the collision box in pixels. Narrower than a tile so the hero drops
## cleanly into a one-tile gap.
const BODY_SIZE := Vector2(20.0, 28.0)
const TEXTURE := preload("res://assets/textures/hero.png")
## Physics layer bits, named as in project.godot.
const LAYER_WORLD := 1
const LAYER_BOUNDS := 32
const DUST_COLOR := Color(0.92, 0.9, 0.84, 0.9)
const GHOST_COLOR := Color(0.55, 0.9, 1.0, 0.55)

@export_group("Run")
## Top running speed in pixels per second.
@export_range(0.0, 800.0, 5.0) var speed := 230.0
## Ground acceleration in pixels per second squared.
@export_range(10.0, 8000.0, 10.0) var acceleration := 2000.0
## Ground deceleration when no direction is held.
@export_range(10.0, 8000.0, 10.0) var friction := 2400.0
## Fraction of [member acceleration] and [member friction] available in the air.
@export_range(0.0, 1.0, 0.05) var air_control := 0.6

@export_group("Jump")
## Upward speed applied on jump (positive; Y is inverted internally).
@export_range(0.0, 2000.0, 10.0) var jump_speed := 470.0
## Extra gravity multiplier while falling, for a less floaty arc.
@export_range(1.0, 4.0, 0.1) var fall_gravity_scale := 1.6
## Fraction of the upward speed kept when the jump button is let go early. This
## is what makes a tap a hop and a hold a full jump.
@export_range(0.0, 1.0, 0.05) var jump_cut := 0.45
## Fastest the hero can fall, in pixels per second.
@export_range(100.0, 3000.0, 10.0) var max_fall_speed := 760.0
## Seconds after leaving a ledge during which a jump is still accepted.
@export_range(0.0, 0.5, 0.01) var coyote_time := 0.1
## Seconds before landing during which a jump press is remembered.
@export_range(0.0, 0.5, 0.01) var jump_buffer := 0.12
## Downward speed treated as a hard landing, for sound and effects.
@export_range(0.0, 2000.0, 10.0) var hard_landing_speed := 500.0

@export_group("Wall")
## Fastest the hero slides down a wall it is pressed against.
@export_range(0.0, 600.0, 5.0) var wall_slide_speed := 90.0
## Upward speed of a wall jump.
@export_range(0.0, 2000.0, 10.0) var wall_jump_speed := 440.0
## Sideways speed a wall jump kicks away with.
@export_range(0.0, 1000.0, 10.0) var wall_jump_push := 260.0
## Seconds after a wall jump during which steering is ignored. Long enough that
## steering straight back to the same wall gains no height, so one wall cannot
## be climbed alone: a chimney needs both of its sides.
@export_range(0.0, 0.6, 0.01) var wall_jump_lock := 0.2
## Seconds after leaving a wall during which a wall jump is still accepted.
@export_range(0.0, 0.3, 0.01) var wall_coyote := 0.08
## How far to either side, in pixels, a wall counts as touching.
@export_range(0.5, 8.0, 0.5) var wall_probe := 2.0

@export_group("Dash")
## Speed of the dash in pixels per second.
@export_range(0.0, 2000.0, 10.0) var dash_speed := 620.0
## Seconds the dash lasts. Gravity is off for exactly this long.
@export_range(0.02, 0.6, 0.01) var dash_time := 0.16
## Seconds after a dash before another may start.
@export_range(0.0, 1.0, 0.01) var dash_cooldown := 0.2

@export_group("Feel")
## Dust, afterimages and squash. Turn off for a hero that is only being measured.
@export var effects_enabled := true

## Horizontal input to use instead of the input map, when
## [member use_input_override] is set. Lets tests and cutscenes drive the hero.
var input_override := 0.0
var use_input_override := false
## Whether the jump button counts as held while [member use_input_override] is
## set. [method request_jump] sets it; [method release_jump] clears it.
var jump_held_override := false
## The side the hero faces: -1 left, 1 right.
var facing := 1.0
## True while the dash is ready. Spent by a dash, restored by landing, a dash
## crystal, a spring or a stomp.
var dash_available := true
## The movement machine. Public so tests can watch
## [signal StateMachine.transitioned] rather than poll for a state.
var state_machine := StateMachine.new()

var _gravity: float = ProjectSettings.get_setting("physics/2d/default_gravity")
var _coyote_timer := 0.0
var _grounded := false
var _jump_buffer_timer := 0.0
var _jump_cut_armed := false
var _control_lock := 0.0
var _wall_side := 0.0
var _last_wall_side := 0.0
var _wall_timer := 0.0
var _dash_requested := false
var _dash_direction := 1.0
var _dash_timer := 0.0
var _dash_cooldown_timer := 0.0
var _ghost_timer := 0.0
var _invulnerable_timer := 0.0
var _input_hold := 0.0
var _run_phase := 0.0
var _visual: Node2D
var _sprite: Sprite2D


func _init() -> void:
	collision_layer = 2
	collision_mask = LAYER_WORLD | LAYER_BOUNDS
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = BODY_SIZE
	shape.shape = box
	add_child(shape)
	# The visual pivots at the feet, so squash and stretch keep them planted.
	_visual = Node2D.new()
	_visual.name = "Visual"
	_visual.position = Vector2(0.0, BODY_SIZE.y * 0.5)
	add_child(_visual)
	_sprite = Sprite2D.new()
	_sprite.texture = TEXTURE
	_sprite.hframes = FRAMES.size()
	_sprite.scale = Vector2(2.0, 2.0)
	_sprite.position = Vector2(0.0, -float(TEXTURE.get_height()))
	_visual.add_child(_sprite)
	state_machine.add_state(STATE_GROUNDED, _grounded_update)
	state_machine.add_state(STATE_AIRBORNE, _airborne_update)
	state_machine.add_state(STATE_WALL_SLIDE, _wall_slide_update)
	state_machine.add_state(STATE_DASH, _dash_update)
	state_machine.start(STATE_AIRBORNE)


func _physics_process(delta: float) -> void:
	var was_on_floor := is_on_floor()
	_tick_timers(delta, was_on_floor)
	state_machine.update(delta)
	_dash_requested = false
	# move_and_slide() zeroes the vertical speed on contact, so sample it first.
	var fall_speed := velocity.y
	move_and_slide()
	_resolve_state(was_on_floor, fall_speed)
	_animate(delta)


## -1, 0 or 1 from the input map, or the override when one is set.
func direction() -> float:
	if use_input_override:
		return input_override
	return Input.get_axis(ACTION_LEFT, ACTION_RIGHT)


## The movement state's name: one of the STATE constants.
func state() -> StringName:
	return state_machine.current


## Name of the sprite frame being shown, from [constant FRAMES].
func frame_name() -> StringName:
	return FRAMES[_sprite.frame]


## World Y of the soles of the hero's feet.
func feet_y() -> float:
	return global_position.y + BODY_SIZE.y * 0.5


## Places the hero and cancels all momentum, timers and the dash in progress.
func teleport_to(position_2d: Vector2) -> void:
	global_position = position_2d
	velocity = Vector2.ZERO
	_grounded = false
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_jump_cut_armed = false
	_control_lock = 0.0
	_wall_timer = 0.0
	_dash_requested = false
	_dash_timer = 0.0
	_dash_cooldown_timer = 0.0
	dash_available = true
	state_machine.transition_to(STATE_AIRBORNE)


## Remembers a jump press, as if the player had hit the button this frame. The
## jump still happens only when the hero is on the ground, inside the coyote
## window or against a wall, exactly as a real press would. With
## [param hold] false the button counts as already let go, giving the short hop.
func request_jump(hold: bool = true) -> void:
	_jump_buffer_timer = jump_buffer
	jump_held_override = hold


## Lets go of an overridden jump button, cutting a rising jump short.
func release_jump() -> void:
	jump_held_override = false


## Asks for a dash this frame, as if the player had hit the button. Ignored
## when the dash is spent or still cooling down.
func request_dash() -> void:
	_dash_requested = true


## Restores the dash in mid-air: what a dash crystal does.
func refill_dash() -> void:
	dash_available = true


## Throws the hero upward at [param launch_speed] px/s and restores the dash.
## Used by springs and by stomping an enemy. The height is fixed: letting go of
## jump does not cut it short.
func bounce(launch_speed: float) -> void:
	if state() == STATE_DASH:
		_end_dash()
	velocity.y = -launch_speed
	_jump_cut_armed = false
	_coyote_timer = 0.0
	dash_available = true
	_squash(Vector2(0.75, 1.3))
	bounced.emit()


## Ignores jump and dash presses for [param seconds]. The button that picked a
## level from a menu is the jump button, and without this the press that
## started the level would also be the level's first jump.
func hold_input(seconds: float) -> void:
	_input_hold = maxf(seconds, 0.0)


## Makes the hero blink and report [method is_invulnerable] for
## [param seconds]: the grace given after a respawn.
func set_invulnerable(seconds: float) -> void:
	_invulnerable_timer = maxf(seconds, 0.0)
	if _invulnerable_timer <= 0.0:
		_visual.modulate.a = 1.0


func is_invulnerable() -> bool:
	return _invulnerable_timer > 0.0


## The numbers a level must be finishable with: what [LevelValidator] simulates.
## Read from the live exports, so retuning the hero retunes the proof.
func tuning() -> Dictionary:
	return {
		"speed": speed,
		"jump_speed": jump_speed,
		"jump_cut": jump_cut,
		"gravity": _gravity,
		"fall_gravity_scale": fall_gravity_scale,
		"max_fall_speed": max_fall_speed,
		"wall_jump_speed": wall_jump_speed,
		"wall_jump_push": wall_jump_push,
		"dash_speed": dash_speed,
		"dash_time": dash_time,
		"width": BODY_SIZE.x,
		"height": BODY_SIZE.y,
	}


func _tick_timers(delta: float, on_floor: bool) -> void:
	_grounded = on_floor
	_coyote_timer = coyote_time if on_floor else maxf(_coyote_timer - delta, 0.0)
	_control_lock = maxf(_control_lock - delta, 0.0)
	_dash_cooldown_timer = maxf(_dash_cooldown_timer - delta, 0.0)
	if _invulnerable_timer > 0.0:
		_invulnerable_timer = maxf(_invulnerable_timer - delta, 0.0)
	_input_hold = maxf(_input_hold - delta, 0.0)
	var listening := not use_input_override and _input_hold <= 0.0
	if listening and Input.is_action_just_pressed(ACTION_JUMP):
		_jump_buffer_timer = jump_buffer
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	if listening and Input.is_action_just_pressed(ACTION_DASH):
		_dash_requested = true
	_wall_side = 0.0 if on_floor else _probe_wall()
	if _wall_side != 0.0:
		_wall_timer = wall_coyote
		_last_wall_side = _wall_side
	else:
		_wall_timer = maxf(_wall_timer - delta, 0.0)


## Which side has a wall within [member wall_probe]: -1 left, 1 right, 0 none.
## With a wall on both sides the one being pressed towards wins. Only the world
## counts: the probe is made with the bounds layer masked out, so the invisible
## wall at the end of a level is never a wall to kick off.
func _probe_wall() -> float:
	var mask := collision_mask
	collision_mask = LAYER_WORLD
	var right := test_move(global_transform, Vector2(wall_probe, 0.0))
	var left := test_move(global_transform, Vector2(-wall_probe, 0.0))
	collision_mask = mask
	if right and left:
		return -1.0 if direction() < 0.0 else 1.0
	if right:
		return 1.0
	return -1.0 if left else 0.0


func _grounded_update(delta: float) -> void:
	_steer(delta, acceleration, friction)
	if _try_jump():
		return
	_try_dash()


func _airborne_update(delta: float) -> void:
	_apply_gravity(delta, max_fall_speed)
	_cut_jump_if_released()
	if _control_lock <= 0.0:
		_steer(delta, acceleration * air_control, friction * air_control)
	if _try_jump() or _try_wall_jump():
		return
	_try_dash()


func _wall_slide_update(delta: float) -> void:
	_apply_gravity(delta, wall_slide_speed)
	_steer(delta, acceleration * air_control, friction * air_control)
	if _try_wall_jump():
		return
	_try_dash()


func _dash_update(delta: float) -> void:
	velocity = Vector2(_dash_direction * dash_speed, 0.0)
	_dash_timer -= delta
	_ghost_timer -= delta
	if _ghost_timer <= 0.0:
		_ghost_timer = 0.035
		_spawn_ghost()
	if _dash_timer <= 0.0:
		_end_dash()


func _apply_gravity(delta: float, fall_limit: float) -> void:
	var scale_factor := fall_gravity_scale if velocity.y > 0.0 else 1.0
	velocity.y = minf(velocity.y + _gravity * scale_factor * delta, fall_limit)


func _steer(delta: float, accel: float, decel: float) -> void:
	var wish := direction()
	if is_zero_approx(wish):
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)
	else:
		velocity.x = move_toward(velocity.x, wish * speed, accel * delta)
		facing = signf(wish)


func _cut_jump_if_released() -> void:
	if not _jump_cut_armed:
		return
	if velocity.y >= 0.0:
		_jump_cut_armed = false
	elif not _jump_held():
		velocity.y *= jump_cut
		_jump_cut_armed = false


func _jump_held() -> bool:
	if use_input_override:
		return jump_held_override
	return Input.is_action_pressed(ACTION_JUMP)


func _try_jump() -> bool:
	# Standing counts by itself; the coyote timer only extends it past a ledge,
	# so a coyote time of zero still leaves a hero that can jump.
	if _jump_buffer_timer <= 0.0 or not (_grounded or _coyote_timer > 0.0):
		return false
	velocity.y = -jump_speed
	_grounded = false
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_jump_cut_armed = true
	_squash(Vector2(0.78, 1.26))
	_dust()
	jumped.emit()
	return true


func _try_wall_jump() -> bool:
	if _jump_buffer_timer <= 0.0 or _wall_timer <= 0.0:
		return false
	var away := -_last_wall_side
	velocity = Vector2(away * wall_jump_push, -wall_jump_speed)
	facing = away
	_control_lock = wall_jump_lock
	_jump_buffer_timer = 0.0
	_wall_timer = 0.0
	# A wall jump is one fixed arc: predictable to play and to validate.
	_jump_cut_armed = false
	_squash(Vector2(0.8, 1.22))
	_dust(Vector2(_last_wall_side * BODY_SIZE.x * 0.5, 0.0))
	wall_jumped.emit(away)
	return true


func _try_dash() -> bool:
	if not _dash_requested or not dash_available or _dash_cooldown_timer > 0.0:
		return false
	var wish := direction()
	_dash_direction = signf(wish) if not is_zero_approx(wish) else facing
	facing = _dash_direction
	_dash_timer = dash_time
	_ghost_timer = 0.0
	dash_available = false
	_jump_cut_armed = false
	velocity = Vector2(_dash_direction * dash_speed, 0.0)
	state_machine.transition_to(STATE_DASH)
	_squash(Vector2(1.35, 0.72))
	dashed.emit(_dash_direction)
	return true


## Hands the hero back to gravity at running speed, so a dash flows into a run
## or a fall rather than stopping dead.
func _end_dash() -> void:
	velocity = Vector2(_dash_direction * speed, 0.0)
	_dash_timer = 0.0
	_dash_cooldown_timer = dash_cooldown
	state_machine.transition_to(STATE_AIRBORNE)


func _resolve_state(was_on_floor: bool, fall_speed: float) -> void:
	var on_floor := is_on_floor()
	if on_floor and not was_on_floor:
		_squash(Vector2(1.0 + minf(fall_speed / 1800.0, 0.35), 0.74))
		_dust()
		landed.emit(maxf(fall_speed, 0.0))
	if state() == STATE_DASH:
		if not is_on_wall():
			return
		# Something solid ended the dash early.
		_end_dash()
	if on_floor:
		state_machine.transition_to(STATE_GROUNDED)
		if _dash_cooldown_timer <= 0.0:
			dash_available = true
	elif _is_wall_sliding():
		state_machine.transition_to(STATE_WALL_SLIDE)
	else:
		state_machine.transition_to(STATE_AIRBORNE)


## Sliding needs a wall, a fall and the stick held into the wall; letting go
## drops the hero off it.
func _is_wall_sliding() -> bool:
	if _wall_side == 0.0 or velocity.y <= 0.0 or _control_lock > 0.0:
		return false
	return signf(direction()) == _wall_side


func _animate(delta: float) -> void:
	var frame := &"idle"
	_sprite.flip_h = facing < 0.0
	match state():
		STATE_DASH:
			frame = &"dash"
		STATE_WALL_SLIDE:
			frame = &"wall"
			# The clinging frame is drawn against a wall on its right.
			_sprite.flip_h = _wall_side < 0.0
		STATE_AIRBORNE:
			frame = &"jump" if velocity.y < 0.0 else &"fall"
		_:
			if absf(velocity.x) > 20.0:
				_run_phase = fmod(_run_phase + absf(velocity.x) * delta, 44.0)
				frame = &"run_a" if _run_phase < 22.0 else &"run_b"
	_sprite.frame = FRAMES.find(frame)
	_visual.scale = _visual.scale.lerp(Vector2.ONE, 1.0 - exp(-14.0 * delta))
	if _invulnerable_timer > 0.0:
		_visual.modulate.a = 0.35 if fmod(_invulnerable_timer, 0.16) < 0.08 else 1.0
	else:
		_visual.modulate.a = 1.0


func _squash(shape: Vector2) -> void:
	if effects_enabled:
		_visual.scale = shape


func _dust(offset: Vector2 = Vector2.ZERO) -> void:
	if not effects_enabled or not is_inside_tree():
		return
	var feet := position + Vector2(0.0, BODY_SIZE.y * 0.5) + offset
	Fx.burst(get_parent(), feet, DUST_COLOR, 5, 70.0, 0.28, 2.0)


## Leaves a fading copy of the sprite behind: the dash's afterimage.
func _spawn_ghost() -> void:
	if not effects_enabled or not is_inside_tree():
		return
	var ghost := Sprite2D.new()
	ghost.texture = TEXTURE
	ghost.hframes = _sprite.hframes
	ghost.frame = _sprite.frame
	ghost.flip_h = _sprite.flip_h
	ghost.scale = _sprite.scale
	ghost.modulate = GHOST_COLOR
	ghost.position = position + _visual.position + _sprite.position
	ghost.z_index = -1
	get_parent().add_child(ghost)
	var tween := ghost.create_tween()
	tween.tween_property(ghost, ^"modulate:a", 0.0, 0.25)
	tween.tween_callback(ghost.queue_free)
