class_name LeapTrigger
extends Area2D
## Base for Leap's trigger volumes: pickups, spikes, springs, checkpoints and
## the goal flag.
##
## The shared part is the difference between "fire once, then stop caring" and
## "fire every time". A coin must not pay out twice while its pop animation
## plays; a spike must hurt again after the hero respawns and walks back into
## it. [member one_shot] is that switch and nothing else about a trigger
## depends on it.
##
## Subclasses build their own shape and sprite in [code]_init()[/code] with the
## two helpers here, so every element is complete from [code].new()[/code] and
## a level needs no scene file per symbol.

## Emitted when the hero enters, with this node as the argument.
signal triggered(source: LeapTrigger)

## Physics layer bits, named as in project.godot.
const LAYER_PLAYER := 2
const LAYER_PICKUPS := 4
const LAYER_TRIGGERS := 8
const LAYER_HAZARDS := 16

## When true the trigger pays out once and then stays spent (coins, the goal).
## When false every entry fires again, which is what a spike needs after the
## hero respawns and walks back into it.
@export var one_shot := true

var _fired := false


func _ready() -> void:
	body_entered.connect(_on_body_entered)


## True once the trigger has fired and not been re-armed.
func is_fired() -> bool:
	return _fired


## Fires the trigger regardless of physics contact. Used by tests and tools.
## A spent one-shot trigger ignores it.
func fire() -> void:
	if _fired and one_shot:
		return
	_fired = true
	triggered.emit(self)
	_on_fired()


## Makes a spent one-shot trigger usable again.
func rearm() -> void:
	_fired = false


## Overridden by subclasses to play their own reaction.
func _on_fired() -> void:
	pass


## Puts the trigger on [param layer], watching only the player.
func _watch_player(layer: int) -> void:
	collision_layer = layer
	collision_mask = LAYER_PLAYER
	monitorable = false


## Adds a box collision shape of [param size], centred on [param offset].
func _add_box(size: Vector2, offset: Vector2 = Vector2.ZERO) -> CollisionShape2D:
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = size
	shape.shape = box
	shape.position = offset
	add_child(shape)
	return shape


## Adds a sprite showing [param texture] at twice its size, which is the scale
## every 16-pixel tile in the game is drawn at.
func _add_sprite(texture: Texture2D, hframes: int = 1) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.hframes = hframes
	sprite.scale = Vector2(2.0, 2.0)
	add_child(sprite)
	return sprite


func _on_body_entered(body: Node2D) -> void:
	if body is Hero:
		fire()
