class_name ExitPortal
extends Area3D
## The exit gate. Shut until [member active] is set (the sector does that when
## the session announces its objective is reached); then player contact emits
## [signal player_entered], including a player who is already standing inside
## when it opens.
##
## It draws itself: a ring, a membrane whose shader brightens as it opens, a
## light and a column of sparks, all driven from the one property.
##
## Physics: layer 4 (triggers), mask 2 (player).

## Emitted when the open gate is touched by the player.
signal player_entered

const INACTIVE_COLOR := Color(0.35, 0.37, 0.44)
const ACTIVE_COLOR := Color(0.3, 1.0, 0.55)
## Radius of the ring, in metres.
const RADIUS := 1.25

## Whether the gate accepts the player. Setting it redraws the gate and, if the
## player is already overlapping, emits [signal player_entered] at once.
@export var active := false:
	set(value):
		var was_active := active
		active = value
		_apply_visual()
		if active and not was_active and is_inside_tree():
			for body in get_overlapping_bodies():
				if body is Player:
					player_entered.emit()
					break

var _ring: MeshInstance3D
var _membrane: MeshInstance3D
var _light: OmniLight3D
var _sparks: GPUParticles3D
var _ring_material: StandardMaterial3D
var _membrane_material: ShaderMaterial


func _ready() -> void:
	Parts.watch_player(self, Parts.LAYER_TRIGGERS)
	add_child(Parts.cylinder_shape(RADIUS - 0.1, 2.6, Vector3(0.0, 1.4, 0.0)))
	_build()
	body_entered.connect(_on_body_entered)
	_apply_visual()


## How open the gate looks, from 0.0 to 1.0: what its membrane shader is given.
func power() -> float:
	return 1.0 if active else 0.0


func _build() -> void:
	_ring_material = SectorLook.emissive(INACTIVE_COLOR, 0.0)
	_ring_material.metallic = 0.7
	var torus := TorusMesh.new()
	torus.inner_radius = RADIUS - 0.14
	torus.outer_radius = RADIUS + 0.14
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = _ring_material
	_ring.position = Vector3(0.0, RADIUS + 0.2, 0.0)
	_ring.rotation.x = PI * 0.5
	add_child(_ring)

	_membrane_material = SectorLook.shader_material("gate")
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * (RADIUS * 2.0)
	_membrane = MeshInstance3D.new()
	_membrane.mesh = quad
	_membrane.material_override = _membrane_material
	_membrane.position = _ring.position
	add_child(_membrane)

	_light = Parts.glow_light(ACTIVE_COLOR, 0.0, 9.0, Vector3(0.0, RADIUS + 0.2, 0.0))
	add_child(_light)

	var spark := SphereMesh.new()
	spark.radius = 0.05
	spark.height = 0.1
	spark.material = SectorLook.emissive(ACTIVE_COLOR, 3.0)
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	motion.emission_ring_axis = Vector3.UP
	motion.emission_ring_radius = RADIUS
	motion.emission_ring_inner_radius = RADIUS * 0.6
	motion.emission_ring_height = 0.1
	motion.direction = Vector3.UP
	motion.spread = 8.0
	motion.initial_velocity_min = 1.5
	motion.initial_velocity_max = 3.5
	motion.gravity = Vector3.ZERO
	_sparks = GPUParticles3D.new()
	_sparks.amount = 40
	_sparks.lifetime = 1.4
	_sparks.process_material = motion
	_sparks.draw_pass_1 = spark
	_sparks.emitting = false
	add_child(_sparks)


func _apply_visual() -> void:
	if _ring_material == null:
		return
	_ring_material.albedo_color = ACTIVE_COLOR if active else INACTIVE_COLOR
	_ring_material.emission = ACTIVE_COLOR
	_ring_material.emission_energy_multiplier = 3.0 if active else 0.0
	_membrane_material.set_shader_parameter(&"power", power())
	_light.light_energy = 3.0 if active else 0.0
	_sparks.emitting = active


func _on_body_entered(body: Node3D) -> void:
	if active and body is Player:
		player_entered.emit()
