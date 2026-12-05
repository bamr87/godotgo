class_name Parts
extends RefCounted
## Small builders for the boxes, cylinders and trigger volumes the sector's
## machinery is assembled from in code.
##
## Every entity here is a handful of primitives, and writing them in code keeps
## each one in a single file with its behaviour instead of split across a scene
## and a script that have to be kept in step by hand.

## Physics layer bits, named as in project.godot's [code][layer_names][/code].
const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_PICKUPS := 4
const LAYER_TRIGGERS := 8
const LAYER_HAZARDS := 16


## A box mesh instance of [param size] with [param material], centred at [param at].
static func box(size: Vector3, material: Material, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _instance(mesh, material, at)


## An upright cylinder mesh instance.
static func cylinder(
	radius: float, height: float, material: Material, at: Vector3 = Vector3.ZERO
) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 24
	return _instance(mesh, material, at)


## A sphere mesh instance.
static func sphere(radius: float, material: Material, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return _instance(mesh, material, at)


## A flat plate facing up, [param size] metres on X and Z.
static func plate(size: Vector2, material: Material, at: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mesh := PlaneMesh.new()
	mesh.size = size
	return _instance(mesh, material, at)


## A box collision shape of [param size], centred at [param at].
static func box_shape(size: Vector3, at: Vector3 = Vector3.ZERO) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	return _collider(shape, at)


## An upright cylinder collision shape.
static func cylinder_shape(
	radius: float, height: float, at: Vector3 = Vector3.ZERO
) -> CollisionShape3D:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	return _collider(shape, at)


## A sphere collision shape.
static func sphere_shape(radius: float, at: Vector3 = Vector3.ZERO) -> CollisionShape3D:
	var shape := SphereShape3D.new()
	shape.radius = radius
	return _collider(shape, at)


## An omni light with no shadow: a pool of colour round something that glows.
static func glow_light(
	color: Color, energy: float, reach: float, at: Vector3 = Vector3.ZERO
) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	light.shadow_enabled = false
	light.position = at
	return light


## Makes [param area] a volume that notices the player and nothing else, on
## physics layer [param layer].
static func watch_player(area: Area3D, layer: int) -> void:
	area.collision_layer = layer
	area.collision_mask = LAYER_PLAYER
	area.monitorable = false


static func _instance(mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = at
	return instance


static func _collider(shape: Shape3D, at: Vector3) -> CollisionShape3D:
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position = at
	return collider
