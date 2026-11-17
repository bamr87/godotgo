class_name EnemyBullet
extends Area2D
## A pooled enemy projectile: slow, bright and dodgeable.
##
## The mirror image of [Bullet]. It flies in a straight line until it meets the
## ship, a wall, the arena edge or the end of its life, reports which, and
## waits for the arena to return it to its [ObjectPool]. The pool's cap is a
## ceiling on how dense a boss pattern can ever get.
##
## A ship that is dashing or still blinking from the last hit is not struck:
## the bullet carries on through it, which is what makes a dash a way out of a
## ring rather than a way to pop it.
##
## Physics: layer 7 (enemy_bullets), mask 1 + 2 (world, player).

## Emitted when the bullet struck a vulnerable ship. It has done no damage
## itself: what a hit costs is the session's rule.
signal hit(bullet: EnemyBullet, target: Node2D)
## Emitted when the bullet ran out of life, left the arena or hit a wall.
signal expired(bullet: EnemyBullet)

## Travel speed in pixels per second. Overridden by [method launch].
@export_range(20.0, 1500.0, 5.0) var speed := 210.0
## Seconds before an unobstructed bullet gives up.
@export_range(0.1, 20.0, 0.1) var lifetime := 6.0
## Hull points a hit costs.
@export_range(1, 5, 1) var damage := 1

## Rectangle the bullet may travel in; an empty one disables the check.
var bounds := Rect2()

var _direction := Vector2.RIGHT
var _time_left := 0.0
var _spent := true


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _spent:
		return
	global_position += _direction * speed * delta
	rotation += delta * 6.0
	_time_left = maxf(_time_left - delta, 0.0)
	if _time_left <= 0.0 or not _in_bounds():
		_spend()
		expired.emit(self)


## Aims the bullet and starts its life. Add it to the tree first.
func launch(from: Vector2, direction: Vector2, arena: Rect2, travel_speed: float = -1.0) -> void:
	bounds = arena
	global_position = from
	if direction.length_squared() > 0.0:
		_direction = direction.normalized()
	if travel_speed > 0.0:
		speed = travel_speed
	_time_left = lifetime
	_spent = false
	visible = true


## The direction [method launch] locked in, as a unit vector.
func direction() -> Vector2:
	return _direction


## True once the bullet has hit or expired and is waiting to be released.
func is_spent() -> bool:
	return _spent


## Called by [ObjectPool] on the way out of the pool.
func pool_acquired() -> void:
	_time_left = lifetime
	_spent = false
	visible = true


## Called by [ObjectPool] on the way back in.
func pool_released() -> void:
	_spent = true
	visible = false
	_time_left = 0.0


func _in_bounds() -> bool:
	return not bounds.has_area() or bounds.has_point(global_position)


func _spend() -> void:
	_spent = true
	visible = false


func _on_body_entered(body: Node2D) -> void:
	if _spent:
		return
	var ship := body as Ship
	if ship == null:
		_spend()
		expired.emit(self)
		return
	if ship.is_invulnerable():
		return
	_spend()
	hit.emit(self, ship)
