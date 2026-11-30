class_name Props
extends RefCounted
## Builds the small things that stand in a room - a scroll, a chest, a flask -
## out of primitive meshes, one recipe per file [code]kind[/code].
##
## Nothing here is modelled or imported: a prop is a handful of boxes, cylinders
## and spheres with flat colours, which is all a readable silhouette needs and
## keeps every room cheap enough to rebuild whenever the directory changes.

const STONE := Color(0.66, 0.64, 0.61)
const PARCHMENT := Color(0.87, 0.79, 0.6)
const WOOD := Color(0.42, 0.28, 0.16)
const GOLD := Color(0.95, 0.76, 0.24)
const IRON := Color(0.3, 0.32, 0.36)
const LEATHER := Color(0.45, 0.2, 0.16)
const GLASS_RED := Color(0.85, 0.16, 0.2)
const SIGIL_BLUE := Color(0.45, 0.8, 1.0)
const SCRIPT_GREEN := Color(0.4, 0.9, 0.5)
## Tint of a hidden thing that [code]ls -a[/code] has revealed.
const GHOST := Color(0.6, 0.75, 1.0)

## Label colours, after the colours [code]ls[/code] uses in most terminals.
const LABEL_FILE := Color(0.92, 0.92, 0.9)
const LABEL_DIR := Color(0.5, 0.72, 1.0)
const LABEL_PROGRAM := Color(0.5, 0.95, 0.55)
const LABEL_HIDDEN := Color(0.66, 0.74, 0.9)
const LABEL_MONSTER := Color(1.0, 0.5, 0.45)

## Height of a pedestal's top, where a prop's base sits.
const PEDESTAL_HEIGHT := 0.9


## A flat-coloured material. [param glow] above zero makes it emissive, and
## [param ghost] makes it translucent and blue, for revealed hidden things.
static func material(color: Color, glow := 0.0, ghost := false) -> StandardMaterial3D:
	var surface := StandardMaterial3D.new()
	surface.albedo_color = color.lerp(GHOST, 0.5) if ghost else color
	surface.roughness = 0.8
	if ghost:
		surface.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		surface.albedo_color.a = 0.6
	if glow > 0.0 or ghost:
		surface.emission_enabled = true
		surface.emission = surface.albedo_color
		surface.emission_energy_multiplier = maxf(glow, 0.5)
	return surface


## Adds a mesh to [param parent] and returns its instance. Rotation is in degrees.
static func part(
	parent: Node3D,
	shape: Mesh,
	surface: Material,
	position := Vector3.ZERO,
	rotation_degrees := Vector3.ZERO,
) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = shape
	instance.material_override = surface
	instance.position = position
	instance.rotation_degrees = rotation_degrees
	parent.add_child(instance)
	return instance


static func box(size: Vector3) -> BoxMesh:
	var shape := BoxMesh.new()
	shape.size = size
	return shape


static func cylinder(radius: float, height: float, top_radius := -1.0) -> CylinderMesh:
	var shape := CylinderMesh.new()
	shape.bottom_radius = radius
	shape.top_radius = radius if top_radius < 0.0 else top_radius
	shape.height = height
	shape.radial_segments = 12
	return shape


static func sphere(radius: float) -> SphereMesh:
	var shape := SphereMesh.new()
	shape.radius = radius
	shape.height = radius * 2.0
	shape.radial_segments = 12
	shape.rings = 6
	return shape


## A name floating in the air, always turned to face the camera.
static func label(text: String, color: Color, height: float) -> Label3D:
	var tag := Label3D.new()
	tag.text = text
	tag.modulate = color
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 56
	tag.outline_size = 14
	tag.pixel_size = 0.0055
	tag.position.y = height
	return tag


## The stone pedestal a file stands on.
static func pedestal(ghost: bool) -> Node3D:
	var root := Node3D.new()
	var stone := material(STONE, 0.0, ghost)
	part(root, cylinder(0.42, 0.12), stone, Vector3(0, 0.06, 0))
	part(root, cylinder(0.28, PEDESTAL_HEIGHT - 0.2), stone, Vector3(0, PEDESTAL_HEIGHT * 0.5, 0))
	part(root, cylinder(0.4, 0.1), stone, Vector3(0, PEDESTAL_HEIGHT - 0.05, 0))
	return root


## The prop for a file of [param kind], with its base at the origin. An unknown
## kind gets a sheet of paper, or a green crystal when it is [param runnable].
static func build(kind: String, runnable: bool, ghost: bool) -> Node3D:
	var root := Node3D.new()
	match kind:
		"scroll":
			var paper := material(PARCHMENT, 0.15, ghost)
			part(root, cylinder(0.07, 0.52), paper, Vector3(0, 0.07, 0), Vector3(0, 0, 90))
			part(root, sphere(0.085), material(WOOD, 0.0, ghost), Vector3(0.28, 0.07, 0))
			part(root, sphere(0.085), material(WOOD, 0.0, ghost), Vector3(-0.28, 0.07, 0))
		"treasure":
			part(
				root, box(Vector3(0.62, 0.3, 0.42)), material(WOOD, 0.0, ghost), Vector3(0, 0.15, 0)
			)
			part(
				root,
				box(Vector3(0.66, 0.12, 0.46)),
				material(GOLD, 0.6, ghost),
				Vector3(0, 0.36, 0)
			)
			part(
				root,
				box(Vector3(0.1, 0.14, 0.05)),
				material(IRON, 0.0, ghost),
				Vector3(0, 0.26, 0.22)
			)
		"potion":
			part(root, sphere(0.17), material(GLASS_RED, 1.2, ghost), Vector3(0, 0.17, 0))
			part(root, cylinder(0.05, 0.16), material(GLASS_RED, 0.6, ghost), Vector3(0, 0.38, 0))
			part(root, cylinder(0.065, 0.05), material(WOOD, 0.0, ghost), Vector3(0, 0.48, 0))
		"tome":
			part(
				root,
				box(Vector3(0.6, 0.18, 0.76)),
				material(LEATHER, 0.0, ghost),
				Vector3(0, 0.09, 0)
			)
			part(
				root,
				box(Vector3(0.54, 0.14, 0.72)),
				material(PARCHMENT, 0.1, ghost),
				Vector3(0.03, 0.09, 0)
			)
		"book":
			part(
				root,
				box(Vector3(0.36, 0.1, 0.5)),
				material(WOOD.lerp(LEATHER, 0.5), 0.0, ghost),
				Vector3(0, 0.05, 0),
				Vector3(0, 20, 0)
			)
		"ledger":
			part(
				root,
				box(Vector3(0.44, 0.04, 0.6)),
				material(PARCHMENT, 0.1, ghost),
				Vector3(0, 0.02, 0)
			)
			part(
				root,
				box(Vector3(0.44, 0.04, 0.6)),
				material(PARCHMENT, 0.1, ghost),
				Vector3(0.05, 0.06, 0.03)
			)
		"lectern":
			part(root, cylinder(0.07, 0.5), material(WOOD, 0.0, ghost), Vector3(0, 0.25, 0))
			part(
				root,
				box(Vector3(0.7, 0.06, 0.5)),
				material(WOOD, 0.0, ghost),
				Vector3(0, 0.54, 0),
				Vector3(25, 0, 0)
			)
			part(root, sphere(0.06), material(GOLD, 1.5, ghost), Vector3(0, 0.66, -0.12))
		"sigil":
			var ring := TorusMesh.new()
			ring.inner_radius = 0.13
			ring.outer_radius = 0.2
			part(
				root, ring, material(SIGIL_BLUE, 2.2, ghost), Vector3(0, 0.28, 0), Vector3(90, 0, 0)
			)
		"crown":
			part(root, cylinder(0.2, 0.14), material(GOLD, 1.6, ghost), Vector3(0, 0.1, 0))
			for point in 5:
				var angle := TAU * point / 5.0
				var spike := Vector3(0.18 * cos(angle), 0.24, 0.18 * sin(angle))
				part(root, cylinder(0.04, 0.16, 0.0), material(GOLD, 1.6, ghost), spike)
		"barrel":
			part(root, cylinder(0.26, 0.5), material(WOOD, 0.0, ghost), Vector3(0, 0.25, 0))
			part(root, cylinder(0.27, 0.05), material(IRON, 0.0, ghost), Vector3(0, 0.12, 0))
			part(root, cylinder(0.27, 0.05), material(IRON, 0.0, ghost), Vector3(0, 0.38, 0))
		"shield":
			part(
				root,
				cylinder(0.3, 0.06),
				material(WOOD, 0.0, ghost),
				Vector3(0, 0.32, 0),
				Vector3(80, 0, 0)
			)
			part(root, sphere(0.08), material(IRON, 0.0, ghost), Vector3(0, 0.33, 0.05))
		_:
			if runnable:
				var crystal := PrismMesh.new()
				crystal.size = Vector3(0.3, 0.42, 0.3)
				part(root, crystal, material(SCRIPT_GREEN, 1.4, ghost), Vector3(0, 0.21, 0))
			else:
				var paper := material(PARCHMENT, 0.1, ghost)
				part(
					root,
					box(Vector3(0.34, 0.02, 0.46)),
					paper,
					Vector3(0, 0.01, 0),
					Vector3(0, 12, 0)
				)
	return root
