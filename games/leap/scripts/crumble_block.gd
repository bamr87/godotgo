class_name CrumbleBlock
extends StaticBody2D
## A block that holds for a moment after it is stood on, then falls away and
## grows back.
##
## Its three phases are a framework [StateMachine]: [constant STATE_SOLID],
## [constant STATE_SHAKING] and [constant STATE_FALLEN]. The timing is the
## state's [member StateMachine.time_in_state], so [method advance] can step a
## block through its whole cycle in a test without waiting for it.
##
## Physics: layer 1 (world). A sensor on top of it watches layer 2 (player).

## Emitted when the block gives way.
signal crumbled(block: CrumbleBlock)
## Emitted when the block is solid again.
signal restored(block: CrumbleBlock)

## Whole and standing: it will hold until something steps on it.
const STATE_SOLID := &"solid"
## Stood on and about to go: still solid, visibly shaking.
const STATE_SHAKING := &"shaking"
## Gone: nothing to stand on until it grows back.
const STATE_FALLEN := &"fallen"
const TEXTURE := preload("res://assets/textures/crumble.png")
const SIZE := 32.0

## Seconds the block holds after it is first stood on.
@export_range(0.05, 5.0, 0.05) var crumble_delay := 0.45
## Seconds a fallen block takes to grow back.
@export_range(0.1, 20.0, 0.1) var restore_delay := 2.4

## The phase machine. Public so tests can watch its transitions.
var state_machine := StateMachine.new()

var _shape: CollisionShape2D
var _sprite: Sprite2D
var _sensor: Area2D
var _body_guard: Area2D


func _init() -> void:
	collision_layer = 1
	collision_mask = 0
	_shape = CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = Vector2(SIZE, SIZE)
	_shape.shape = box
	add_child(_shape)
	_sprite = Sprite2D.new()
	_sprite.texture = TEXTURE
	_sprite.scale = Vector2(2.0, 2.0)
	add_child(_sprite)
	# A thin strip just above the top face: whatever is in it is standing here.
	_sensor = _make_area(Vector2(SIZE - 6.0, 6.0), Vector2(0.0, -SIZE * 0.5 - 3.0))
	# The block's own volume, so it never grows back around the hero.
	_body_guard = _make_area(Vector2(SIZE - 2.0, SIZE - 2.0), Vector2.ZERO)
	state_machine.add_state(STATE_SOLID, Callable(), _on_solid)
	state_machine.add_state(STATE_SHAKING, _shaking_update)
	state_machine.add_state(STATE_FALLEN, _fallen_update, _on_fallen)
	state_machine.start(STATE_SOLID)


func _ready() -> void:
	_sensor.body_entered.connect(_on_sensor_entered)


func _physics_process(delta: float) -> void:
	advance(delta)


## The phase's name: one of the STATE constants.
func state() -> StringName:
	return state_machine.current


## True while the block can be stood on.
func is_solid() -> bool:
	return state() != STATE_FALLEN


## Starts the block shaking, as if it had just been stepped on. Does nothing
## unless it is whole.
func step_on() -> void:
	if state() == STATE_SOLID:
		state_machine.transition_to(STATE_SHAKING)


## Moves the block's clock on by [param delta] seconds.
func advance(delta: float) -> void:
	state_machine.update(delta)


func _make_area(size: Vector2, offset: Vector2) -> Area2D:
	var area := Area2D.new()
	area.collision_layer = 0
	area.collision_mask = LeapTrigger.LAYER_PLAYER
	area.monitorable = false
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = size
	shape.shape = box
	shape.position = offset
	area.add_child(shape)
	add_child(area)
	return area


func _on_solid() -> void:
	_shape.set_deferred(&"disabled", false)
	_sprite.position = Vector2.ZERO
	_sprite.modulate.a = 1.0
	restored.emit(self)


func _shaking_update(_delta: float) -> void:
	var elapsed := state_machine.time_in_state
	_sprite.position.x = sin(elapsed * 70.0) * 1.5
	if elapsed >= crumble_delay:
		state_machine.transition_to(STATE_FALLEN)


func _on_fallen() -> void:
	_shape.set_deferred(&"disabled", true)
	_sprite.position.x = 0.0
	crumbled.emit(self)


func _fallen_update(_delta: float) -> void:
	var elapsed := state_machine.time_in_state
	# The picture drops away and fades over the first third of a second.
	var fall := minf(elapsed / 0.35, 1.0)
	_sprite.position.y = fall * fall * 40.0
	_sprite.modulate.a = 1.0 - fall
	if elapsed < restore_delay:
		return
	if is_inside_tree() and _body_guard.has_overlapping_bodies():
		return
	state_machine.transition_to(STATE_SOLID)


func _on_sensor_entered(body: Node2D) -> void:
	if body is Hero:
		step_on()
