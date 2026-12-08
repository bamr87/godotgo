class_name Enemy
extends Area2D
## A grub that patrols a ledge or a wisp that flies a figure of eight. Landing
## on either from above squashes it and bounces the hero; touching it any other
## way costs a heart.
##
## An enemy never uses physics to move. Where it is at any moment is
## [method position_at], a pure function of time, so its whole path can be
## asserted without running a frame. The stomp rule is the static
## [method is_stomp], for the same reason.
##
## Physics: layer 5 (hazards), mask 2 (player).

## Emitted when the hero touches a living enemy. The level decides, with
## [method is_stomp], whether that was a stomp or a hit.
signal touched(enemy: Enemy, hero: Hero)
## Emitted once, when the enemy is squashed.
signal defeated(enemy: Enemy)

enum Kind { WALKER, FLYER }

const TEXTURES: Dictionary[Kind, Texture2D] = {
	Kind.WALKER: preload("res://assets/textures/grub.png"),
	Kind.FLYER: preload("res://assets/textures/wisp.png"),
}
const HIT_SIZE := Vector2(24.0, 16.0)
## How far below the enemy's centre the hero's feet may be and still count as
## landing on top of it.
const STOMP_ALLOWANCE := 6.0

## Walking speed of a grub in pixels per second.
@export_range(0.0, 400.0, 1.0) var walk_speed := 46.0
## Seconds a wisp takes to fly its loop once.
@export_range(0.5, 20.0, 0.1) var loop_time := 3.6
## How far a wisp swings to either side of where it was placed, and how far it
## bobs, in pixels.
@export var flight := Vector2(72.0, 14.0)
## Seconds the squashed body is shown before it frees itself.
@export_range(0.05, 2.0, 0.05) var squash_time := 0.35

## What this enemy is.
var kind := Kind.WALKER
## Where the enemy was placed. A grub's patrol and a wisp's loop are both
## measured from here.
var origin := Vector2.ZERO
## World X of the left and right ends of a grub's patrol.
var patrol := Vector2.ZERO

var _sprite: Sprite2D
var _shape: CollisionShape2D
var _time := 0.0
var _alive := true


func _init(enemy_kind: Kind = Kind.WALKER) -> void:
	kind = enemy_kind
	collision_layer = LeapTrigger.LAYER_HAZARDS
	collision_mask = LeapTrigger.LAYER_PLAYER
	monitorable = false
	_shape = CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = HIT_SIZE
	_shape.shape = box
	add_child(_shape)
	_sprite = Sprite2D.new()
	_sprite.texture = TEXTURES[kind]
	_sprite.hframes = 3 if kind == Kind.WALKER else 2
	_sprite.scale = Vector2(2.0, 2.0)
	add_child(_sprite)


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if not _alive:
		return
	_time += delta
	var before := position.x
	position = position_at(_time)
	_sprite.frame = int(_time * 6.0) % 2
	if not is_equal_approx(position.x, before):
		_sprite.flip_h = position.x < before


## Fixes where the enemy lives. [param left] and [param right] are the world X
## ends of a grub's patrol; a wisp ignores them.
func place(at: Vector2, left: float = 0.0, right: float = 0.0) -> void:
	origin = at
	patrol = Vector2(minf(left, at.x), maxf(right, at.x))
	position = at
	_time = 0.0


## Where the enemy is [param time] seconds after it was placed.
##
## A grub starts at its origin walking right, turns at each end of its patrol
## and never leaves it. A wisp flies a figure of eight around its origin.
func position_at(time: float) -> Vector2:
	if kind == Kind.FLYER:
		var angle := TAU * time / loop_time
		return origin + Vector2(sin(angle) * flight.x, sin(angle * 2.0) * flight.y)
	var length := patrol.y - patrol.x
	if length <= 0.0:
		return origin
	var travelled := fposmod(origin.x - patrol.x + walk_speed * time, length * 2.0)
	var along := travelled if travelled <= length else length * 2.0 - travelled
	return Vector2(patrol.x + along, origin.y)


func is_alive() -> bool:
	return _alive


## True when a hero whose feet are at [param hero_feet_y], moving vertically at
## [param hero_velocity_y], has landed on an enemy centred at
## [param enemy_y]: it must be falling, and its feet must be above the
## enemy's middle (with [constant STOMP_ALLOWANCE] of forgiveness).
static func is_stomp(hero_feet_y: float, hero_velocity_y: float, enemy_y: float) -> bool:
	return hero_velocity_y > 0.0 and hero_feet_y <= enemy_y + STOMP_ALLOWANCE


## Squashes the enemy: it stops moving, stops hurting and fades away.
func squash() -> void:
	if not _alive:
		return
	_alive = false
	_shape.set_deferred(&"disabled", true)
	if kind == Kind.WALKER:
		_sprite.frame = 2
	else:
		_sprite.scale = Vector2(2.4, 0.8)
	defeated.emit(self)
	if not is_inside_tree():
		queue_free()
		return
	var tween := create_tween()
	tween.tween_interval(squash_time * 0.5)
	tween.tween_property(_sprite, ^"modulate:a", 0.0, squash_time * 0.5)
	tween.tween_callback(queue_free)


func _on_body_entered(body: Node2D) -> void:
	if _alive and body is Hero:
		touched.emit(self, body as Hero)
