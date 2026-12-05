class_name Player
extends CharacterBody2D
## Top-down player for Gem Grove: 8-way movement from the keyboard, the
## d-pad or the left stick, a dash with a cooldown, and a facing direction that
## snaps to the four cardinals, which is what a retro sprite sheet animates.
##
## Movement maths lives in static functions so tests can check it without
## physics frames. The hero's walk cycles come from the sprite sheet the art
## pipeline packs (Pyxel frames, keyed and packed by LibreSprite).

## Emitted when an attack starts, with the cardinal direction it points.
signal attacked(direction: Vector2i)

## The hero sheet and its LibreSprite frame data.
const SHEET := preload("res://assets/sprites/hero.png")
const SHEET_DATA := "res://assets/sprites/hero.json"
## Walk animation per facing, and the filename prefix of its frames.
const WALKS := {
	&"walk_down": "hero_down_",
	&"walk_up": "hero_up_",
	&"walk_right": "hero_right_",
	&"walk_left": "hero_left_",
}

## Walking speed in world pixels per second.
@export_range(10.0, 400.0, 1.0) var speed := 80.0
## Dash speed in world pixels per second.
@export_range(10.0, 800.0, 1.0) var dash_speed := 220.0
## Seconds a dash lasts.
@export_range(0.05, 1.0, 0.01) var dash_time := 0.15
## Seconds before the next dash is allowed.
@export_range(0.0, 3.0, 0.05) var dash_cooldown := 0.6

## The cardinal direction the player last moved or attacked in.
var facing := Vector2i.DOWN

var _dash_left := 0.0
var _cooldown_left := 0.0
var _dash_direction := Vector2.ZERO
var _sprite: AnimatedSprite2D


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


## The walk animation for a facing direction.
static func walk_for(direction: Vector2i) -> StringName:
	match direction:
		Vector2i.UP:
			return &"walk_up"
		Vector2i.LEFT:
			return &"walk_left"
		Vector2i.RIGHT:
			return &"walk_right"
	return &"walk_down"


func _ready() -> void:
	_sprite = SpriteSheet.sprite(SpriteSheet.frames(SHEET_DATA, SHEET, WALKS), walk_for(facing))
	_sprite.name = "Sprite"
	_sprite.position = Vector2(0, -2)
	add_child(_sprite)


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
	facing = cardinal_for(input, facing)
	_animate()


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


## The animation currently showing; empty before the sprite exists.
func animation() -> StringName:
	return _sprite.animation if _sprite else &""


func _animate() -> void:
	if _sprite == null:
		return
	var anim := walk_for(facing)
	if _sprite.animation != anim:
		_sprite.play(anim)
	if velocity.is_zero_approx():
		_sprite.pause()
		_sprite.frame = 0
	elif not _sprite.is_playing():
		_sprite.play(anim)
