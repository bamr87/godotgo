class_name MovingPlatform
extends AnimatableBody2D
## A platform that slides between its start position and an offset, carrying
## anything standing on it.
##
## [member AnimatableBody2D.sync_to_physics] is what makes the hero ride it
## instead of sliding off, so the node is moved in [method _physics_process].
## Where it is at any moment is [method position_at], a pure function of time,
## so its path is asserted as maths rather than by watching it move.
##
## It can be jumped up through: the collision is one-way, like the fixed plank
## platforms. Physics: layer 1 (world).

const TEXTURE := preload("res://assets/textures/girder.png")
const TILE := 32.0
## Thickness of the part that can be stood on, in pixels.
const THICKNESS := 14.0

## Travel from the starting position, in pixels.
@export var travel := Vector2(128, 0)
## Seconds for one leg of the journey.
@export_range(0.1, 20.0, 0.1) var duration := 2.0
## Fraction of the cycle already elapsed at startup, so several platforms can be
## staggered without scripting.
@export_range(0.0, 1.0, 0.05) var phase := 0.0

var _origin := Vector2.ZERO
var _time := 0.0


## [param cells_wide] is the platform's width in map cells. Its origin is the
## centre of its leftmost cell.
func _init(cells_wide: int = 2) -> void:
	collision_layer = 1
	collision_mask = 0
	sync_to_physics = true
	var wide := maxi(cells_wide, 1)
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(wide * TILE, THICKNESS)
	shape.shape = box
	shape.position = Vector2((wide - 1) * TILE * 0.5, -TILE * 0.5 + THICKNESS * 0.5)
	shape.one_way_collision = true
	add_child(shape)
	for i in wide:
		var sprite := Sprite2D.new()
		sprite.texture = TEXTURE
		sprite.scale = Vector2(2.0, 2.0)
		sprite.position = Vector2(i * TILE, 0.0)
		add_child(sprite)


func _ready() -> void:
	_origin = position
	_time = phase * duration * 2.0


func _physics_process(delta: float) -> void:
	_time += delta
	position = position_at(_time)


## The platform's position at [param time] seconds into the cycle. Exposed so
## the motion can be asserted without running the physics server.
func position_at(time: float) -> Vector2:
	var cycle := duration * 2.0
	var t := fmod(time, cycle) / duration
	var eased := t if t <= 1.0 else 2.0 - t
	return _origin + travel * smoothstep(0.0, 1.0, eased)


## Restarts the cycle around a new origin.
##
## With [member AnimatableBody2D.sync_to_physics] on, the physics server owns the
## transform, so the written position only becomes visible on the next physics
## frame. [method position_at] reflects the new origin immediately.
func reset_origin(to: Vector2) -> void:
	_origin = to
	position = to
	_time = phase * duration * 2.0
