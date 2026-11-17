class_name SectorBuilder
extends RefCounted
## Turns a [SectorDef] into nodes: boxes for the ground, a scene or a node for
## everything standing on it.
##
## The builder knows what each symbol looks like and where it goes. It does not
## know any rule: what it returns is a [SectorBuild], a typed list of what it
## made, and the sector scene wires those to the session.

## World height the ground's boxes reach down to. Well under any hazard start,
## so a column always rises out of the hazard instead of floating above it.
const BASE_Y := -16.0
## How far a walkable plate sits above its box, to keep the two from fighting.
const PLATE_LIFT := 0.012
## Metres an orb floats above the floor.
const ORB_LIFT := 1.15
const ORB_SCENE := preload("res://scenes/orb.tscn")
const GATE_SCENE := preload("res://scenes/exit_portal.tscn")

var _def: SectorDef
var _look: SectorLook
var _root: Node3D
var _made: SectorBuild


## Builds [param def] under [param root] with [param look]'s materials.
func build(def: SectorDef, root: Node3D, look: SectorLook) -> SectorBuild:
	_def = def
	_look = look
	_root = root
	_made = SectorBuild.new()
	_made.def = def
	_build_ground()
	_build_movers()
	_build_pickups()
	_build_machinery()
	_build_hazards()
	_made.spawn_position = def.cell_center(def.spawn) + Vector3(0.0, Checkpoint.RESPAWN_LIFT, 0.0)
	_made.spawn_yaw = yaw_for(def.facing)
	return _made


## The Y rotation that faces a body along grid direction [param facing].
static func yaw_for(facing: Vector2i) -> float:
	return atan2(-float(facing.x), -float(facing.y))


## A grid direction as a world direction on the ground.
static func world_direction(grid: Vector2i) -> Vector3:
	return Vector3(float(grid.x), 0.0, float(grid.y))


func _group(group_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = group_name
	_root.add_child(node)
	return node


func _build_ground() -> void:
	var ground := _group("Ground")
	for slab in _def.slabs():
		var rect: Rect2i = slab["rect"]
		var top := float(slab["level"]) * SectorDef.STEP
		var size := Vector3(
			rect.size.x * SectorDef.CELL, top - BASE_Y, rect.size.y * SectorDef.CELL
		)
		var centre := Vector3(
			(rect.position.x + rect.size.x * 0.5) * SectorDef.CELL,
			(top + BASE_Y) * 0.5,
			(rect.position.y + rect.size.y * 0.5) * SectorDef.CELL
		)
		var body := StaticBody3D.new()
		body.collision_layer = Parts.LAYER_WORLD
		body.collision_mask = 0
		body.position = centre
		body.add_child(Parts.box_shape(size))
		body.add_child(Parts.box(size, _look.stone))
		var plate := Parts.plate(
			Vector2(size.x, size.z), _look.panel, Vector3(0.0, size.y * 0.5 + PLATE_LIFT, 0.0)
		)
		plate.set_instance_shader_parameter(&"size_m", Vector2(size.x, size.z))
		plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(plate)
		ground.add_child(body)
		_made.slabs.append(body)


func _build_movers() -> void:
	var movers := _group("Movers")
	for i in _def.movers.size():
		var entry := _def.movers[i]
		var from := _def.cell_center(entry["from"])
		var to := _def.cell_center(entry["to"])
		# Staggered, so two platforms in a row are never both at the far end.
		var phase := Mover.period_for(from, to) * 0.5 * float(i % 2)
		var mover := Mover.create(from, to, phase, _look.metal)
		movers.add_child(mover)
		_made.movers.append(mover)


func _build_pickups() -> void:
	var orbs := _group("Orbs")
	for cell in _def.orbs:
		var orb := ORB_SCENE.instantiate() as Orb
		orb.position = _def.cell_center(cell) + Vector3(0.0, ORB_LIFT, 0.0)
		orbs.add_child(orb)
		_made.orbs.append(orb)
	var gate := GATE_SCENE.instantiate() as ExitPortal
	gate.position = _def.cell_center(_def.gate)
	_root.add_child(gate)
	_made.gate = gate
	var checkpoints := _group("Checkpoints")
	for i in _def.checkpoints.size():
		var checkpoint := Checkpoint.new()
		checkpoint.index = i + 1
		checkpoint.position = _def.cell_center(_def.checkpoints[i])
		checkpoints.add_child(checkpoint)
		_made.checkpoints.append(checkpoint)


func _build_machinery() -> void:
	var pads := _group("Pads")
	for cell in _def.pads + _def.big_pads:
		var pad := JumpPad.new()
		pad.launch_height = _def.pad_height_at(cell)
		pad.material = _look.pad
		pad.position = _def.cell_center(cell)
		pads.add_child(pad)
		_made.pads.append(pad)
	var strips := _group("Strips")
	for cell: Vector2i in _def.boosts:
		var strip := BoostStrip.new()
		strip.direction = world_direction(_def.boosts[cell])
		strip.material = _look.boost
		strip.position = _def.cell_center(cell)
		strips.add_child(strip)
		_made.strips.append(strip)


func _build_hazards() -> void:
	var hazards := _group("Hazards")
	for i in _def.spinners.size():
		var spinner := SpinnerLaser.new()
		spinner.material = _look.beam
		spinner.post_material = _look.metal
		# Alternate direction and starting angle so two in sight are out of step.
		spinner.turn_speed = 1.3 if i % 2 == 0 else -1.3
		spinner.start_angle = float(i) * 1.1
		spinner.position = _def.cell_center(_def.spinners[i])
		hazards.add_child(spinner)
		_made.spinners.append(spinner)
	for cell in _def.shock_panels:
		var panel := ShockPanel.new()
		panel.material = SectorLook.shader_material("beam")
		# A chequerboard of two phases: neighbours are never live together.
		panel.phase = ShockPanel.PERIOD * 0.5 * float((cell.x + cell.y) % 2)
		panel.position = _def.cell_center(cell)
		hazards.add_child(panel)
		_made.panels.append(panel)
	for cell in _def.turrets:
		var turret := Turret.new()
		turret.material = _look.metal
		turret.position = _def.cell_center(cell)
		hazards.add_child(turret)
		_made.turrets.append(turret)
