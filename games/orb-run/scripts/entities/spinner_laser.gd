class_name SpinnerLaser
extends Node3D
## A laser bar that sweeps a circle at shin height.
##
## The bar passes any spot on its circle twice a turn. It is low enough to
## jump, and that is the intended answer: wait, jump, keep moving.
## [method angle_at] is the whole motion as maths, so a test can ask where the
## bar is without waiting for it.
##
## Physics: the bar is an [Area3D] on layer 5 (hazards), mask 2 (player).

## Emitted when the bar touches the player.
signal hit(kind: StringName)

## Half the length of the bar, in metres.
const ARM := 3.0
## Height of the bar above the floor, in metres.
const BAR_HEIGHT := 0.55
## Thickness of the bar, in metres.
const BAR_SIZE := 0.16

## Radians per second. Negative sweeps the other way.
var turn_speed := 1.3
## Radians the bar starts at.
var start_angle := 0.0
## The shared beam material. Set by the builder before the tree.
var material: Material
## The shared machinery material for the post.
var post_material: Material

var _time := 0.0
var _arm: Area3D


func _ready() -> void:
	add_child(Parts.cylinder(0.22, BAR_HEIGHT + 0.25, post_material, Vector3(0, 0.4, 0)))
	_arm = Area3D.new()
	Parts.watch_player(_arm, Parts.LAYER_HAZARDS)
	_arm.position.y = BAR_HEIGHT
	_arm.add_child(Parts.box_shape(Vector3(ARM * 2.0, BAR_SIZE * 2.0, BAR_SIZE * 2.0)))
	_arm.add_child(Parts.box(Vector3(ARM * 2.0, BAR_SIZE, BAR_SIZE), material))
	_arm.add_child(Parts.glow_light(SectorLook.COLOR_HAZARD, 1.4, 4.0))
	add_child(_arm)
	_arm.body_entered.connect(_on_body_entered)
	_arm.rotation.y = angle_at(0.0)


func _physics_process(delta: float) -> void:
	_time += delta
	_arm.rotation.y = angle_at(_time)


## The bar's angle [param seconds] after it started turning.
func angle_at(seconds: float) -> float:
	return wrapf(start_angle + turn_speed * seconds, 0.0, TAU)


## The bar's current angle in radians.
func angle() -> float:
	return _arm.rotation.y


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		hit.emit(Game.HIT_LASER)
