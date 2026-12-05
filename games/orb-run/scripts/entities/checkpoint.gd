class_name Checkpoint
extends Area3D
## A beacon the player returns to after a hit.
##
## Touching it emits [signal reached]; whether it becomes the checkpoint in
## force is the session's decision (see [method Game.set_checkpoint]), and the
## sector calls [method set_lit] on whichever one won.
##
## Physics: layer 4 (triggers), mask 2 (player).

## Emitted every time the player walks into the beacon.
signal reached(checkpoint: Checkpoint)

const IDLE_COLOR := Color(0.4, 0.44, 0.52)
## Metres above the floor the player is put back at.
const RESPAWN_LIFT := 0.1

## This checkpoint's number in the sector. 0 is reserved for the spawn.
var index := 1

var _lit := false
var _beam: MeshInstance3D
var _beam_material: StandardMaterial3D
var _light: OmniLight3D


func _ready() -> void:
	Parts.watch_player(self, Parts.LAYER_TRIGGERS)
	add_child(Parts.cylinder_shape(0.9, 2.2, Vector3(0.0, 1.1, 0.0)))
	_beam_material = SectorLook.emissive(IDLE_COLOR, 0.6)
	_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_material.albedo_color.a = 0.35
	_beam_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	add_child(Parts.cylinder(0.75, 0.08, SectorLook.emissive(IDLE_COLOR, 0.4), Vector3(0, 0.04, 0)))
	_beam = Parts.cylinder(0.12, 2.6, _beam_material, Vector3(0.0, 1.3, 0.0))
	add_child(_beam)
	_light = Parts.glow_light(SectorLook.COLOR_CHECKPOINT, 0.0, 6.0, Vector3(0.0, 1.2, 0.0))
	add_child(_light)
	body_entered.connect(_on_body_entered)
	set_lit(_lit)


## Where the player is put back: the beacon's floor, lifted clear of it.
func respawn_position() -> Vector3:
	return global_position + Vector3(0.0, RESPAWN_LIFT, 0.0)


## Shows whether this is the checkpoint in force.
func set_lit(lit: bool) -> void:
	_lit = lit
	if _beam_material == null:
		return
	var color := SectorLook.COLOR_CHECKPOINT if lit else IDLE_COLOR
	_beam_material.albedo_color = Color(color, 0.6 if lit else 0.3)
	_beam_material.emission = color
	_beam_material.emission_energy_multiplier = 3.0 if lit else 0.5
	_light.light_energy = 2.0 if lit else 0.0


func is_lit() -> bool:
	return _lit


func _on_body_entered(body: Node3D) -> void:
	if body is Player:
		reached.emit(self)
