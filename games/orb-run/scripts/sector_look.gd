class_name SectorLook
extends RefCounted
## The materials one sector is drawn with, made once and shared.
##
## Sharing is what makes the alarm cheap: every walkable plate uses the same
## panel material, so turning the whole sector from cyan to red is one uniform.
## The two Material Maker exports come through the framework's
## [MaterialMakerLoader] and are duplicated with triplanar mapping switched on,
## because the course is built from boxes of every size and a box's own UVs
## would stretch the texture differently on each.

const SHADER_DIR := "res://materials/shaders"
const STARTER_DIR := "res://materials/starter"
const METAL_DIR := "res://materials/metal"
## Metres one repeat of a Material Maker texture covers.
const TEXTURE_METRES := 3.0
const COLOR_PAD := Color(0.55, 1.0, 0.3)
const COLOR_BOOST := Color(1.0, 0.72, 0.2)
const COLOR_HAZARD := Color(1.0, 0.12, 0.08)
const COLOR_CHECKPOINT := Color(0.35, 0.75, 1.0)

## Sides of the ground: the "starter" Material Maker export, world-mapped.
var stone: StandardMaterial3D
## Machinery: the "metal" Material Maker export, world-mapped.
var metal: StandardMaterial3D
## Walkable tops, shared by every plate.
var panel: ShaderMaterial
## The hazard plane.
var hazard: ShaderMaterial
## Jump pads.
var pad: ShaderMaterial
## Boost strips.
var boost: ShaderMaterial
## Laser bars, shots and live panels.
var beam: ShaderMaterial
## The backdrop skyline.
var tower: ShaderMaterial


func _init() -> void:
	stone = _world_mapped(MaterialMakerLoader.load_material(STARTER_DIR, "starter_pbr"))
	stone.albedo_color = Color(0.62, 0.66, 0.74)
	metal = _world_mapped(MaterialMakerLoader.load_material(METAL_DIR, "metal"))
	panel = shader_material("panel")
	hazard = shader_material("hazard")
	pad = shader_material("pad")
	pad.set_shader_parameter(&"color", COLOR_PAD)
	boost = shader_material("pad")
	boost.set_shader_parameter(&"color", COLOR_BOOST)
	boost.set_shader_parameter(&"radial", false)
	boost.set_shader_parameter(&"speed", 2.6)
	beam = shader_material("beam")
	tower = shader_material("tower")


## A new material from [code]materials/shaders/<stem>.gdshader[/code].
static func shader_material(stem: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("%s/%s.gdshader" % [SHADER_DIR, stem])
	return material


## A flat, lit, glowing material in [param color]: trims, eyes, beacons.
static func emissive(color: Color, energy: float = 2.0) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	material.roughness = 0.4
	return material


## Sets how far the sector has gone critical, from 0.0 to 1.0, on everything
## that shows it.
func set_alarm(amount: float) -> void:
	panel.set_shader_parameter(&"alarm", amount)
	tower.set_shader_parameter(&"alarm", amount)
	hazard.set_shader_parameter(&"heat", amount)


func _world_mapped(source: StandardMaterial3D) -> StandardMaterial3D:
	var material := source.duplicate() as StandardMaterial3D
	material.uv1_triplanar = true
	material.uv1_world_triplanar = true
	material.uv1_scale = Vector3.ONE / TEXTURE_METRES
	return material
