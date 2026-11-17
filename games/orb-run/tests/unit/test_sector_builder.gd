extends GodotGoTest
## Text to nodes: what the builder makes from a sector file, where it puts it
## and what it is drawn with.

const EVERYTHING := "res://tests/fixtures/everything.txt"
const TINY := "res://tests/fixtures/tiny.txt"

var _root: Node3D
var _look: SectorLook
var _def: SectorDef
var _built: SectorBuild


func before_each() -> void:
	Game.reset()
	_root = Node3D.new()
	add_node(_root)
	_look = SectorLook.new()
	_def = SectorDef.from_file(EVERYTHING)
	_built = SectorBuilder.new().build(_def, _root, _look)


func after_each() -> void:
	await free_node(_root)
	Game.reset()


func test_it_makes_one_of_everything_the_text_asks_for() -> void:
	assert_eq(_built.def, _def)
	assert_eq(_built.orbs.size(), 3)
	assert_eq(_built.checkpoints.size(), 1)
	assert_eq(_built.pads.size(), 2)
	assert_eq(_built.strips.size(), 4)
	assert_eq(_built.movers.size(), 1)
	assert_eq(_built.spinners.size(), 1)
	assert_eq(_built.panels.size(), 1)
	assert_eq(_built.turrets.size(), 1)
	assert_not_null(_built.gate)
	assert_eq(_built.slabs.size(), _def.slabs().size())


func test_the_ground_is_boxes_on_the_world_layer_reaching_down_out_of_sight() -> void:
	var tiny_root := Node3D.new()
	add_node(tiny_root)
	var built := SectorBuilder.new().build(SectorDef.from_file(TINY), tiny_root, _look)
	var slab := built.slabs[0]
	assert_eq(slab.collision_layer, 1, "layer 1 = world")
	var shape := (slab.get_child(0) as CollisionShape3D).shape as BoxShape3D
	# The first slab is 3 x 2 cells at level 1: 6 m by 4 m, its top at y = 1.
	assert_eq(shape.size, Vector3(6.0, 1.0 - SectorBuilder.BASE_Y, 4.0))
	assert_almost_eq(slab.position.y + shape.size.y * 0.5, 1.0)
	assert_eq(Vector2(slab.position.x, slab.position.z), Vector2(3.0, 2.0))
	assert_true(SectorBuilder.BASE_Y < built.def.hazard_start - 4.0, "below any hazard")
	await free_node(tiny_root)


func test_ground_is_drawn_with_both_material_maker_exports() -> void:
	var slab := _built.slabs[0]
	var sides := slab.get_child(1) as MeshInstance3D
	var stone := sides.material_override as StandardMaterial3D
	assert_eq(stone, _look.stone)
	assert_true(stone.albedo_texture.resource_path.ends_with("starter_pbr_albedo.png"))
	assert_true(stone.uv1_triplanar, "boxes of every size share one world-mapped texture")
	var platform := _built.movers[0].get_child(1) as MeshInstance3D
	var metal := platform.material_override as StandardMaterial3D
	assert_eq(metal, _look.metal)
	assert_true(metal.albedo_texture.resource_path.ends_with("metal_albedo.png"))
	assert_not_null(metal.roughness_texture, "the packed ORM map came through the loader")


func test_every_walkable_top_shares_one_panel_material_and_knows_its_own_size() -> void:
	for slab in _built.slabs:
		var plate := slab.get_child(2) as MeshInstance3D
		assert_eq(plate.material_override, _look.panel)
		var size: Vector2 = plate.get_instance_shader_parameter(&"size_m")
		assert_eq(size, (plate.mesh as PlaneMesh).size)
		assert_true(plate.position.y > 0.0, "lifted clear of the box under it")


func test_the_alarm_is_one_uniform_on_the_shared_materials() -> void:
	_look.set_alarm(0.75)
	assert_almost_eq(_look.panel.get_shader_parameter(&"alarm"), 0.75)
	assert_almost_eq(_look.hazard.get_shader_parameter(&"heat"), 0.75)
	assert_almost_eq(_look.tower.get_shader_parameter(&"alarm"), 0.75)


func test_orbs_float_above_their_cells_and_the_gate_stands_on_its_own() -> void:
	var first := _def.cell_center(_def.orbs[0])
	assert_eq(_built.orbs[0].position, first + Vector3(0.0, SectorBuilder.ORB_LIFT, 0.0))
	assert_eq(_built.gate.position, _def.cell_center(_def.gate))
	assert_false(_built.gate.active, "a gate is built shut")


func test_checkpoints_are_numbered_from_one_because_zero_is_the_spawn() -> void:
	assert_eq(_built.checkpoints[0].index, 1)
	assert_eq(_built.checkpoints[0].position, _def.cell_center(_def.checkpoints[0]))


func test_the_player_spawns_on_the_spawn_cell_facing_the_header_direction() -> void:
	var expected := _def.cell_center(_def.spawn) + Vector3(0.0, Checkpoint.RESPAWN_LIFT, 0.0)
	assert_eq(_built.spawn_position, expected)
	# The fixture faces south, which is +Z: a half turn from the default -Z.
	assert_almost_eq(absf(_built.spawn_yaw), PI)
	assert_almost_eq(SectorBuilder.yaw_for(Vector2i(0, -1)), 0.0)
	assert_almost_eq(SectorBuilder.yaw_for(Vector2i(1, 0)), -PI * 0.5)
	assert_almost_eq(SectorBuilder.yaw_for(Vector2i(-1, 0)), PI * 0.5)


func test_a_big_pad_is_built_to_throw_higher() -> void:
	var heights: Array[float] = []
	for pad in _built.pads:
		heights.append(pad.launch_height)
	heights.sort()
	assert_eq(heights, [5.0, 5.0 * SectorDef.BIG_PAD_FACTOR] as Array[float])


func test_boost_strips_push_the_way_their_arrows_point() -> void:
	var pushes: Dictionary[Vector2i, Vector3] = {}
	for strip in _built.strips:
		pushes[_def.cell_at(strip.position)] = strip.direction
	assert_eq(pushes[Vector2i(2, 0)], Vector3(1, 0, 0))
	assert_eq(pushes[Vector2i(2, 4)], Vector3(-1, 0, 0))
	assert_eq(pushes[Vector2i(7, 3)], Vector3(0, 0, 1))
	assert_eq(pushes[Vector2i(6, 4)], Vector3(0, 0, -1))


func test_a_platform_runs_between_the_tops_of_its_two_cells() -> void:
	var mover := _built.movers[0]
	assert_eq(mover.from, _def.cell_center(Vector2i(3, 2)))
	assert_eq(mover.to, _def.cell_center(Vector2i(4, 2)))
	assert_eq(mover.to.y - mover.from.y, 1.0, "it climbs a level on the way")


func test_hazards_stand_on_their_cells() -> void:
	assert_eq(_built.spinners[0].position, _def.cell_center(Vector2i(6, 2)))
	assert_eq(_built.panels[0].position, _def.cell_center(Vector2i(3, 1)))
	assert_eq(_built.turrets[0].position, _def.cell_center(Vector2i(6, 0)))
