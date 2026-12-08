class_name Shard
extends Node2D
## A pooled experience shard: pops out of a dead enemy, lies where it lands,
## and flies to the ship once the ship is close enough.
##
## There is no physics body here. A shard is a sprite and a distance check,
## because a hundred of them on the floor should cost a hundred subtractions
## rather than a hundred broad-phase entries. It reports [signal collected] and
## the arena banks the experience and returns it to the pool.

## Emitted once, when the shard reaches the ship.
signal collected(shard: Shard)

## Distance from the ship at which the shard counts as picked up.
@export_range(2.0, 80.0, 1.0) var collect_radius := 16.0
## Top speed while flying to the ship, in pixels per second.
@export_range(50.0, 2000.0, 10.0) var homing_speed := 560.0
## How quickly the pop-out velocity dies away, per second.
@export_range(0.5, 30.0, 0.5) var drag := 6.0

## Experience this shard is worth.
var value := 1
## The ship. Null leaves the shard lying where it is.
var target: Node2D
## Distance at which the shard starts to home. The arena keeps this in step
## with the build's magnet.
var magnet_radius := 80.0
## While true the shard homes from any distance: the end-of-wave sweep.
var vacuum := false

var _velocity := Vector2.ZERO
var _homing := false
var _live := false
var _age := 0.0

@onready var _sprite: Sprite2D = $Sprite2D


func _physics_process(delta: float) -> void:
	if not _live:
		return
	_age += delta
	_sprite.scale = Vector2.ONE * (1.0 + 0.15 * sin(_age * 9.0))
	if target != null and is_instance_valid(target):
		var offset := target.global_position - global_position
		var distance := offset.length()
		if distance <= collect_radius:
			_live = false
			collected.emit(self)
			return
		if vacuum or distance <= magnet_radius:
			_homing = true
		if _homing:
			# Once pulled it stays pulled: a shard that started towards the ship
			# should not stall because the ship then outran the magnet.
			var wanted := offset / distance * homing_speed
			_velocity = _velocity.move_toward(wanted, homing_speed * 6.0 * delta)
			global_position += _velocity * delta
			return
	_velocity = _velocity.move_toward(Vector2.ZERO, _velocity.length() * drag * delta + delta)
	global_position += _velocity * delta


## Puts the shard on the floor at [param at], worth [param worth], sliding
## away with [param pop] velocity. Add it to the tree first.
func drop(at: Vector2, worth: int, pop: Vector2 = Vector2.ZERO) -> void:
	global_position = at
	value = maxi(worth, 1)
	_velocity = pop
	_homing = false
	vacuum = false
	_age = 0.0
	_live = true
	visible = true


## True while the shard is on the field and uncollected.
func is_live() -> bool:
	return _live


## True once the shard has started flying to the ship.
func is_homing() -> bool:
	return _homing


## Called by [ObjectPool] on the way out of the pool.
func pool_acquired() -> void:
	visible = true


## Called by [ObjectPool] on the way back in.
func pool_released() -> void:
	_live = false
	_homing = false
	vacuum = false
	visible = false
	_velocity = Vector2.ZERO
