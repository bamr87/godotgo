class_name Door
extends StaticBody2D
## A locked door: solid until the hero touches it while holding a key.
##
## The door does not look at the session. It reports the touch and the level
## asks the session whether a key can be spent, so "a door needs a key" stays a
## rule and not a scene detail. A column of door cells in a map becomes one
## door of that height.
##
## Physics: layer 1 (world). A sensor around it watches layer 2 (player).

## Emitted each time the hero touches the closed door.
signal touched(door: Door)
## Emitted once, when the door opens.
signal opened(door: Door)

const TEXTURE := preload("res://assets/textures/door.png")
const TILE := 32.0

var _shape: CollisionShape2D
var _sprites: Node2D
var _open := false
var _sensor: Area2D


## [param cells_tall] is how many map cells the door covers. The door's origin
## is the centre of its top cell.
func _init(cells_tall: int = 1) -> void:
	collision_layer = 1
	collision_mask = 0
	var tall := maxi(cells_tall, 1)
	var size := Vector2(TILE, TILE * tall)
	var centre := Vector2(0.0, (tall - 1) * TILE * 0.5)
	_shape = CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = size
	_shape.shape = box
	_shape.position = centre
	add_child(_shape)
	_sprites = Node2D.new()
	add_child(_sprites)
	for i in tall:
		var sprite := Sprite2D.new()
		sprite.texture = TEXTURE
		sprite.scale = Vector2(2.0, 2.0)
		sprite.position = Vector2(0.0, i * TILE)
		_sprites.add_child(sprite)
	_sensor = Area2D.new()
	_sensor.collision_layer = 0
	_sensor.collision_mask = LeapTrigger.LAYER_PLAYER
	_sensor.monitorable = false
	var reach := CollisionShape2D.new()
	var reach_box := RectangleShape2D.new()
	reach_box.size = size + Vector2(12.0, 0.0)
	reach.shape = reach_box
	reach.position = centre
	_sensor.add_child(reach)
	add_child(_sensor)


func _ready() -> void:
	_sensor.body_entered.connect(_on_sensor_entered)


func is_open() -> bool:
	return _open


## Opens the door for good: it stops blocking and fades out.
func open() -> void:
	if _open:
		return
	_open = true
	_shape.set_deferred(&"disabled", true)
	_sensor.set_deferred(&"monitoring", false)
	opened.emit(self)
	if not is_inside_tree():
		_sprites.visible = false
		return
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_sprites, ^"modulate:a", 0.0, 0.3)
	tween.tween_property(_sprites, ^"position:y", -10.0, 0.3)


## Reports a touch as if the hero had walked into the door.
func touch() -> void:
	if not _open:
		touched.emit(self)


func _on_sensor_entered(body: Node2D) -> void:
	if body is Hero:
		touch()
