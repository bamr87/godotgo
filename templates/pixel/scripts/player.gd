class_name Player
extends CharacterBody2D
## Top-down player for __GAME_TITLE__: 8-way movement from the keyboard, the
## d-pad or the left stick, a dash with a cooldown, and a facing direction that
## snaps to the four cardinals, which is what a retro sprite sheet animates.
##
## Movement maths lives in static functions so tests can check it without
## physics frames. The body draws a placeholder rectangle until real art
## replaces it with an [AnimatedSprite2D].

## Emitted when an attack starts, with the cardinal direction it points.
signal attacked(direction: Vector2i)

## Walking speed in world pixels per second.
@export_range(10.0, 400.0, 1.0) var speed := 80.0
## Dash speed in world pixels per second.
@export_range(10.0, 800.0, 1.0) var dash_speed := 220.0
## Seconds a dash lasts.
@export_range(0.05, 1.0, 0.01) var dash_time := 0.15
## Seconds before the next dash is allowed.
@export_range(0.0, 3.0, 0.05) var dash_cooldown := 0.6
## Placeholder body colour.
@export var color := Color(0.98, 0.82, 0.36)

## The cardinal direction the player last moved or attacked in.
var facing := Vector2i.DOWN

var _dash_left := 0.0
var _cooldown_left := 0.0
var _dash_direction := Vector2.ZERO


## Velocity for a raw input vector: never faster than [param max_speed], so a
## diagonal is no quicker than a straight line.
static func velocity_for(input: Vector2, max_speed: float) -> Vector2:
	return input.limit_length(1.0) * max_speed


## The cardinal that best matches [param direction]; [param current] when there
## is no input. Horizontal wins a perfect diagonal, as most retro games do.
static func cardinal_for(direction: Vector2, current: Vector2i) -> Vector2i:
	if direction.is_zero_approx():
		return current
	if absf(direction.x) >= absf(direction.y):
		return Vector2i.RIGHT if direction.x > 0.0 else Vector2i.LEFT
	return Vector2i.DOWN if direction.y > 0.0 else Vector2i.UP


func _physics_process(delta: float) -> void:
	if not Game.is_playing():
		velocity = Vector2.ZERO
		return
	var input := Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down")
	step(input, delta)
	move_and_slide()


func _unhandled_input(event: InputEvent) -> void:
	if not Game.is_playing():
		return
	if event.is_action_pressed(&"dash"):
		start_dash(Input.get_vector(&"move_left", &"move_right", &"move_up", &"move_down"))
	elif event.is_action_pressed(&"attack"):
		attacked.emit(facing)


## Advances movement by one frame for [param input]; sets [member velocity]
## without moving, so tests can call it directly.
func step(input: Vector2, delta: float) -> void:
	_cooldown_left = maxf(_cooldown_left - delta, 0.0)
	if _dash_left > 0.0:
		_dash_left = maxf(_dash_left - delta, 0.0)
		velocity = _dash_direction * dash_speed
		return
	velocity = velocity_for(input, speed)
	var new_facing := cardinal_for(input, facing)
	if new_facing != facing:
		facing = new_facing
		queue_redraw()


## Starts a dash along [param input], or along [member facing] when there is
## none. Returns false while the cooldown is running.
func start_dash(input: Vector2) -> bool:
	if _cooldown_left > 0.0 or _dash_left > 0.0:
		return false
	_dash_direction = input.normalized() if not input.is_zero_approx() else Vector2(facing)
	_dash_left = dash_time
	_cooldown_left = dash_cooldown
	return true


func is_dashing() -> bool:
	return _dash_left > 0.0


func _draw() -> void:
	draw_rect(Rect2(-5, -7, 10, 14), color)
	draw_rect(Rect2(Vector2(facing) * 4.0 - Vector2(1, 1), Vector2(2, 2)), Color.BLACK)
