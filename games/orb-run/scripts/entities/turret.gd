class_name Turret
extends Node3D
## A sentry: it watches, it locks on, it fires, it waits. The framework's
## [StateMachine] is the whole of its behaviour.
##
## [codeblock]
## idle  --sees the target-->  track  --lock_time-->  (fires)  cooldown
##   ^                           |                                 |
##   +------loses the target-----+<--------cooldown elapsed--------+
## [/codeblock]
##
## The lock is the telegraph: the eye turns from amber to red for
## [member lock_time] seconds before every shot, and the shot is aimed where
## the target [i]was[/i], not where it will be. A player who keeps moving is
## missed; one who stops to think is not.
##
## The turret does not make its own shots. It emits [signal fired] and the
## sector takes one from the pool, which keeps the ceiling on live shots in one
## place.

## Emitted the moment a lock begins.
signal locked(turret: Turret)
## Emitted to fire: [param origin] is the muzzle, [param direction] is unit length.
signal fired(turret: Turret, origin: Vector3, direction: Vector3)

const STATE_IDLE := &"idle"
const STATE_TRACK := &"track"
const STATE_COOLDOWN := &"cooldown"
## Switched off for good: the hazard has reached it.
const STATE_DEAD := &"dead"
## Height of the head above the turret's base, in metres.
const HEAD_HEIGHT := 1.15
## Height above the target's feet that the turret aims at, in metres.
const AIM_HEIGHT := 0.9
const COLOR_IDLE := Color(1.0, 0.7, 0.2)
const COLOR_LOCK := Color(1.0, 0.12, 0.08)

## Furthest the turret can see, in metres.
var sight_range := 16.0
## Seconds between locking on and firing.
var lock_time := 0.9
## Seconds after a shot before the next lock can begin.
var cooldown := 1.6
## Speed of the shot, in m/s. Slow enough to sidestep.
var shot_speed := 9.0
## What the turret watches. Null leaves it idle.
var target: Node3D
## Whether walls block the turret's view. Tests switch it off to exercise the
## states without building a room.
var needs_line_of_sight := true
## The shared machinery material. Set by the builder before the tree.
var material: Material
## The behaviour machine. Public so tests can watch
## [signal StateMachine.transitioned] rather than poll for a state.
var state_machine := StateMachine.new()

var _head: Node3D
var _eye_material: StandardMaterial3D
var _eye_light: OmniLight3D


func _ready() -> void:
	_build()
	state_machine.add_state(STATE_IDLE, _idle_update, _idle_enter)
	state_machine.add_state(STATE_TRACK, _track_update, _track_enter)
	state_machine.add_state(STATE_COOLDOWN, _cooldown_update)
	state_machine.add_state(STATE_DEAD, Callable(), _dead_enter)
	state_machine.start(STATE_IDLE)


func _physics_process(delta: float) -> void:
	state_machine.update(delta)


## The state machine's current state name.
func state() -> StringName:
	return state_machine.current


## Where shots leave from, in world space.
func muzzle_position() -> Vector3:
	return global_position + Vector3(0.0, HEAD_HEIGHT, 0.0)


## The point on the target the turret aims at.
func aim_point() -> Vector3:
	return target.global_position + Vector3(0.0, AIM_HEIGHT, 0.0)


## True when the target exists, is inside [member sight_range] and, if
## [member needs_line_of_sight], no part of the world is in the way.
func can_see_target() -> bool:
	if target == null or not is_instance_valid(target) or not is_inside_tree():
		return false
	var from := muzzle_position()
	var to := aim_point()
	if from.distance_to(to) > sight_range:
		return false
	if not needs_line_of_sight:
		return true
	var query := PhysicsRayQueryParameters3D.create(from, to, Parts.LAYER_WORLD)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## Switches the turret off for the rest of the round.
func shut_down() -> void:
	if state_machine.current != STATE_DEAD:
		state_machine.transition_to(STATE_DEAD)


func is_alive() -> bool:
	return state_machine.current != STATE_DEAD


func _build() -> void:
	# A body, so the turret is something to run round and not through. It stops
	# below the head, which keeps it out of the turret's own line of sight.
	var body := StaticBody3D.new()
	body.collision_layer = Parts.LAYER_WORLD
	body.collision_mask = 0
	body.add_child(Parts.cylinder_shape(0.5, 0.9, Vector3(0.0, 0.45, 0.0)))
	add_child(body)
	add_child(Parts.cylinder(0.6, 0.5, material, Vector3(0.0, 0.25, 0.0)))
	add_child(Parts.cylinder(0.2, 0.6, material, Vector3(0.0, 0.75, 0.0)))
	_head = Node3D.new()
	_head.position.y = HEAD_HEIGHT
	add_child(_head)
	_head.add_child(Parts.box(Vector3(0.75, 0.5, 0.8), material))
	_head.add_child(Parts.box(Vector3(0.18, 0.18, 0.7), material, Vector3(0.0, 0.0, -0.65)))
	_eye_material = SectorLook.emissive(COLOR_IDLE, 2.5)
	_head.add_child(Parts.box(Vector3(0.56, 0.14, 0.04), _eye_material, Vector3(0.0, 0.12, -0.41)))
	_eye_light = Parts.glow_light(COLOR_IDLE, 0.8, 4.5, Vector3(0.0, 0.1, -0.7))
	_head.add_child(_eye_light)


func _set_eye(color: Color, energy: float) -> void:
	_eye_material.albedo_color = color
	_eye_material.emission = color
	_eye_material.emission_energy_multiplier = energy * 3.0
	_eye_light.light_color = color
	_eye_light.light_energy = energy


func _face_target() -> void:
	var to := aim_point()
	if to.distance_squared_to(_head.global_position) > 0.01:
		_head.look_at(to, Vector3.UP)


func _idle_enter() -> void:
	_set_eye(COLOR_IDLE, 0.8)


func _idle_update(delta: float) -> void:
	_head.rotate_y(0.6 * delta)
	if can_see_target():
		state_machine.transition_to(STATE_TRACK)


func _track_enter() -> void:
	_set_eye(COLOR_LOCK, 1.6)
	locked.emit(self)


func _track_update(_delta: float) -> void:
	if not can_see_target():
		state_machine.transition_to(STATE_IDLE)
		return
	_face_target()
	if state_machine.time_in_state >= lock_time:
		var origin := muzzle_position()
		fired.emit(self, origin, origin.direction_to(aim_point()))
		state_machine.transition_to(STATE_COOLDOWN)


func _cooldown_update(_delta: float) -> void:
	if state_machine.time_in_state < cooldown:
		return
	state_machine.transition_to(STATE_TRACK if can_see_target() else STATE_IDLE)


func _dead_enter() -> void:
	_set_eye(Color(0.1, 0.1, 0.12), 0.0)
