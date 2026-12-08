class_name LevelCamera
extends Camera2D
## The camera that follows the hero: it eases after them, looks a little ahead
## in the direction they face, never shows anything outside the level, and
## shakes when something lands a hit.
##
## Where it wants to be is [method desired_position], a pure function, and the
## shake is the framework's [Shake], so both can be asserted without a frame
## being drawn.

## How far ahead of the hero the camera looks, in pixels.
@export_range(0.0, 300.0, 1.0) var look_ahead := 72.0
## How quickly the look-ahead swings round when the hero turns. Higher is faster.
@export_range(0.1, 30.0, 0.1) var look_speed := 2.6
## How quickly the camera closes on where it wants to be. Higher is tighter.
@export_range(0.1, 60.0, 0.1) var follow_speed := 9.0
## How far above the hero's centre the camera aims, so more of what is
## overhead is in view than of what is underfoot.
@export_range(-200.0, 200.0, 1.0) var lift := 28.0

## The hero being followed. Null leaves the camera where it is.
var target: Hero
## The hit shake. Add trauma to it; the camera applies and decays it.
var shake := Shake.new(11)

var _look := 0.0


func _init() -> void:
	process_callback = Camera2D.CAMERA2D_PROCESS_PHYSICS
	# Roll is part of the shake, and a Camera2D ignores rotation by default.
	ignore_rotation = false
	shake.max_offset = Vector2(12.0, 9.0)
	shake.max_roll = 0.025


func _physics_process(delta: float) -> void:
	shake.update(delta)
	offset = shake.offset()
	rotation = shake.roll()
	if target == null or not is_instance_valid(target):
		return
	_look = lerpf(_look, target.facing * look_ahead, 1.0 - exp(-look_speed * delta))
	var wanted := desired_position(target.global_position, _look, lift)
	global_position = global_position.lerp(wanted, 1.0 - exp(-follow_speed * delta))


## Where the camera aims for a hero at [param hero_position], looking
## [param look] pixels ahead and [param lift_amount] pixels up.
static func desired_position(hero_position: Vector2, look: float, lift_amount: float) -> Vector2:
	return hero_position + Vector2(look, -lift_amount)


## Stops the view leaving [param bounds], the level's rectangle in world space.
func set_bounds(bounds: Rect2) -> void:
	limit_left = int(bounds.position.x)
	limit_top = int(bounds.position.y)
	limit_right = int(bounds.end.x)
	limit_bottom = int(bounds.end.y)


## The rectangle the view is confined to.
func bounds() -> Rect2:
	var corner := Vector2(limit_left, limit_top)
	return Rect2(corner, Vector2(limit_right, limit_bottom) - corner)


## Jumps straight to the target with no easing, for a spawn or a respawn.
func snap_to_target() -> void:
	if target == null or not is_instance_valid(target):
		return
	_look = target.facing * look_ahead
	global_position = desired_position(target.global_position, _look, lift)
	reset_smoothing()
