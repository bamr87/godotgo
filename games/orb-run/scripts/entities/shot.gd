class_name Shot
extends Area3D
## One turret shot: a slow, bright ball that flies straight until it touches
## the player, hits the world or runs out of time.
##
## Shots come from an [ObjectPool] and go back to it, so a sector with four
## turrets firing for two minutes allocates no more shots than its first few
## seconds did. The shot reports what ended it and the sector releases it; it
## never frees itself.
##
## The player is found by the area; the world is found by casting a ray along
## each step, because an [Area3D] is not told about static bodies by every
## physics engine, and a ray also cannot tunnel through a thin wall.
##
## Physics: layer 5 (hazards), mask 2 (player); the ray tests layer 1 (world).

## Emitted when the shot touches the player.
signal hit_player(shot: Shot)
## Emitted when the shot ends any other way: a wall, or its time running out.
signal expired(shot: Shot)

## Radius of the ball, in metres.
const RADIUS := 0.22

var _velocity := Vector3.ZERO
var _time_left := 0.0
var _spent := true


func _ready() -> void:
	Parts.watch_player(self, Parts.LAYER_HAZARDS)
	add_child(Parts.sphere_shape(RADIUS))
	var material := SectorLook.shader_material("beam")
	material.set_shader_parameter(&"color", Color(1.0, 0.45, 0.12))
	add_child(Parts.sphere(RADIUS, material))
	add_child(Parts.glow_light(Color(1.0, 0.45, 0.12), 1.5, 4.0))
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	if _spent:
		return
	var step := _velocity * delta
	var query := PhysicsRayQueryParameters3D.create(
		global_position, global_position + step, Parts.LAYER_WORLD
	)
	if not get_world_3d().direct_space_state.intersect_ray(query).is_empty():
		_finish(false)
		return
	position += step
	_time_left -= delta
	if _time_left <= 0.0:
		_finish(false)


## Fires the shot from [param origin] with [param velocity], to live at most
## [param lifetime] seconds. The shot must already be in the tree.
func launch(origin: Vector3, velocity: Vector3, lifetime: float) -> void:
	global_position = origin
	_velocity = velocity
	_time_left = lifetime
	_spent = false


## True once the shot has ended and is waiting to be released.
func is_spent() -> bool:
	return _spent


## The shot's velocity in m/s.
func velocity() -> Vector3:
	return _velocity


## Called by the pool when the shot is handed out.
func pool_acquired() -> void:
	_spent = true
	_velocity = Vector3.ZERO


## Called by the pool when the shot is taken back.
func pool_released() -> void:
	_spent = true
	_velocity = Vector3.ZERO


func _finish(on_player: bool) -> void:
	if _spent:
		return
	_spent = true
	if on_player:
		hit_player.emit(self)
	else:
		expired.emit(self)


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		_finish(true)
