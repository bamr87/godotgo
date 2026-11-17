extends GodotGoTest
## ASCII maps turned into nodes: merged collision, tile pictures chosen by
## neighbours, moving platforms read from their rails, grub patrols, and the
## symbol table.

var _parent: Node2D


func before_each() -> void:
	_parent = Node2D.new()
	add_node(_parent)


func after_each() -> void:
	await free_node(_parent)


func _build(map: String) -> Dictionary:
	return LevelBuilder.build(_parent, TextGrid.parse(map), LevelBuilder.TILE, {})


func test_cell_to_world_is_the_cell_centre() -> void:
	assert_eq(LevelBuilder.cell_to_world(Vector2i(0, 0), 32), Vector2(16, 16))
	assert_eq(LevelBuilder.cell_to_world(Vector2i(3, 2), 32), Vector2(112, 80))


func test_a_row_of_solid_cells_is_one_run() -> void:
	var runs := LevelBuilder.solid_runs(TextGrid.parse("##########"))
	assert_eq(runs, [Rect2i(0, 0, 10, 1)] as Array[Rect2i])


func test_gaps_split_a_row_into_runs() -> void:
	var runs := LevelBuilder.solid_runs(TextGrid.parse("###..##.#"))
	assert_eq(runs, [Rect2i(0, 0, 3, 1), Rect2i(5, 0, 2, 1), Rect2i(8, 0, 1, 1)] as Array[Rect2i])


func test_runs_stacked_exactly_merge_into_one_rectangle() -> void:
	var rects := LevelBuilder.solid_rects(TextGrid.parse("###\n###\n###\n###"))
	assert_eq(rects, [Rect2i(0, 0, 3, 4)] as Array[Rect2i], "a wall is one shape, not four")


func test_runs_of_different_widths_stay_separate() -> void:
	var rects := LevelBuilder.solid_rects(TextGrid.parse("#..\n#..\n###"))
	assert_eq(rects, [Rect2i(0, 0, 1, 2), Rect2i(0, 2, 3, 1)] as Array[Rect2i])


func test_a_gap_between_rows_starts_a_new_rectangle() -> void:
	var rects := LevelBuilder.solid_rects(TextGrid.parse("##\n..\n##"))
	assert_eq(rects.size(), 2, "the same span twice, not touching, is two shapes")


func test_merging_keeps_every_cell_and_adds_none() -> void:
	var grid := TextGrid.parse("#.##.\n####.\n#..##\n#..##")
	var covered := 0
	for rect in LevelBuilder.solid_rects(grid):
		covered += rect.get_area()
		for y in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x):
				assert_eq(grid.cell(x, y), "#", "a rectangle covers a non-solid cell")
	assert_eq(covered, grid.count("#"))


func test_solid_ground_builds_one_body_per_rectangle() -> void:
	var built := _build("....\n####\n####")
	assert_eq(built["solids"].size(), 1)
	var body := built["solids"][0] as StaticBody2D
	assert_eq(body.collision_layer, 1, "layer 1 = world")
	var shape := body.get_child(0) as CollisionShape2D
	assert_eq((shape.shape as RectangleShape2D).size, Vector2(128, 64))
	assert_eq(body.position, Vector2(0, 32))


func test_ground_with_open_air_above_wears_the_cap() -> void:
	var grid := TextGrid.parse(".....\n.###.\n#####\n#####\n#####")
	assert_eq(LevelBuilder.tile_variant(grid, Vector2i(2, 1)), LevelBuilder.TILE_CAP)
	assert_eq(LevelBuilder.tile_variant(grid, Vector2i(0, 2)), LevelBuilder.TILE_CAP)
	assert_eq(LevelBuilder.tile_variant(grid, Vector2i(2, 2)), LevelBuilder.TILE_DEEP)
	assert_eq(LevelBuilder.tile_variant(grid, Vector2i(2, 3)), LevelBuilder.TILE_DEEP)
	assert_eq(LevelBuilder.tile_variant(grid, Vector2i(2, 4)), LevelBuilder.TILE_FILL, "bottom row")
	assert_eq(
		LevelBuilder.tile_variant(grid, Vector2i(0, 3)),
		LevelBuilder.TILE_FILL,
		"at the map's edge one side is open, so it is not buried"
	)


func test_the_top_row_of_the_map_counts_as_open_above() -> void:
	var grid := TextGrid.parse("###\n###")
	assert_eq(LevelBuilder.tile_variant(grid, Vector2i(1, 0)), LevelBuilder.TILE_CAP)


func test_the_tile_layer_draws_every_solid_cell_with_its_variant() -> void:
	var built := _build(".....\n.###.\n#####\n#####\n#####")
	var tiles := built["tiles"] as TileLayer
	assert_eq(tiles.cell_count(), 18)
	assert_eq(tiles.variant_at(Vector2i(2, 1)), LevelBuilder.TILE_CAP)
	assert_eq(tiles.variant_at(Vector2i(2, 3)), LevelBuilder.TILE_DEEP)
	assert_eq(tiles.variant_at(Vector2i(0, 0)), &"", "no ground, no tile")


func test_a_moving_platforms_rail_is_drawn_under_its_middle() -> void:
	var built := _build("HH~~~\n.....\nVV...\n|....\n|....")
	var rails := (built["tiles"] as TileLayer).rails()
	assert_eq(rails.size(), 2)
	assert_eq(rails[0], PackedVector2Array([Vector2(32, 16), Vector2(128, 16)]))
	assert_eq(rails[1], PackedVector2Array([Vector2(32, 80), Vector2(32, 144)]))


func test_the_palette_tints_the_ground() -> void:
	var palette := {"ground": Color(0.5, 0.4, 0.3), "cap": Color(0.2, 0.8, 0.2)}
	var built := LevelBuilder.build(_parent, TextGrid.parse("###"), 32, palette)
	var tiles := built["tiles"] as TileLayer
	assert_eq(tiles.ground_color, Color(0.5, 0.4, 0.3))
	assert_eq(tiles.cap_color, Color(0.2, 0.8, 0.2))


func test_a_run_of_planks_is_one_one_way_body() -> void:
	var built := _build("====")
	assert_eq(built["one_ways"].size(), 1)
	var shape := (built["one_ways"][0] as StaticBody2D).get_child(0) as CollisionShape2D
	assert_true(shape.one_way_collision)
	assert_eq((shape.shape as RectangleShape2D).size.x, 128.0)
	assert_eq(built["solids"].size(), 0, "a plank is not solid ground")


func test_a_platform_slides_along_the_rail_on_its_right() -> void:
	var specs := LevelBuilder.platforms(TextGrid.parse("..HH~~~~.."))
	assert_eq(specs.size(), 1)
	assert_eq(specs[0]["cell"], Vector2i(2, 0))
	assert_eq(specs[0]["width"], 2)
	assert_eq(specs[0]["travel"], Vector2i(4, 0))


func test_a_platform_with_its_rail_on_the_left_slides_left() -> void:
	var specs := LevelBuilder.platforms(TextGrid.parse("~~~HH"))
	assert_eq(specs[0]["travel"], Vector2i(-3, 0))


func test_a_lift_follows_the_rail_under_or_over_it() -> void:
	var down := LevelBuilder.platforms(TextGrid.parse("VV\n|.\n|.\n|."))
	assert_eq(down[0]["travel"], Vector2i(0, 3))
	var up := LevelBuilder.platforms(TextGrid.parse("|.\n|.\nVV"))
	assert_eq(up[0]["travel"], Vector2i(0, -2))


func test_a_platform_without_a_rail_does_not_move() -> void:
	assert_eq(LevelBuilder.platforms(TextGrid.parse(".HH."))[0]["travel"], Vector2i.ZERO)


func test_a_built_platform_carries_its_travel_in_pixels() -> void:
	var built := _build("HH~~~")
	var platform := built["platforms"][0] as MovingPlatform
	assert_eq(platform.travel, Vector2(96, 0))
	assert_almost_eq(platform.duration, 96.0 / LevelBuilder.PLATFORM_SPEED)
	assert_eq(platform.position, Vector2(16, 16))


func test_a_column_of_door_cells_is_one_door() -> void:
	var grid := TextGrid.parse(".D.\n.D.\n...\n.D.")
	assert_eq(LevelBuilder.doors(grid), [Rect2i(1, 0, 1, 2), Rect2i(1, 3, 1, 1)] as Array[Rect2i])
	var built := _build(".D.\n.D.\n###")
	assert_eq(built["doors"].size(), 1)
	assert_eq((built["doors"][0] as Door).position, Vector2(48, 16))


func test_a_grub_patrols_to_the_ledge_and_to_the_wall() -> void:
	var grid := TextGrid.parse("........\n..w...#.\n.######.")
	assert_eq(LevelBuilder.patrol_span(grid, Vector2i(2, 1)), Vector2i(1, 5))


func test_a_grub_turns_back_at_spikes_and_springs() -> void:
	var grid := TextGrid.parse(".^.w.S.\n#######")
	assert_eq(LevelBuilder.patrol_span(grid, Vector2i(3, 0)), Vector2i(2, 4))


func test_a_grub_never_strays_past_its_reach() -> void:
	var grid := TextGrid.parse(".".repeat(21) + "\n" + "#".repeat(21))
	grid.set_at(Vector2i(10, 0), "w")
	var span := LevelBuilder.patrol_span(grid, Vector2i(10, 0))
	assert_eq(span, Vector2i(10 - LevelBuilder.PATROL_REACH, 10 + LevelBuilder.PATROL_REACH))


func test_a_built_grub_is_given_its_patrol_in_world_space() -> void:
	var built := _build("........\n..w...#.\n.######.")
	var grub := built["enemies"][0] as Enemy
	assert_eq(grub.kind, Enemy.Kind.WALKER)
	assert_eq(grub.patrol, Vector2(48, 176), "the centres of columns 1 and 5")
	assert_true(grub.origin.y > 48.0, "it sits low in its cell, on the floor")


func test_every_symbol_builds_the_right_thing() -> void:
	var built := _build("@.oGkh.^v.S.d.c.F.w.f.C\n#######################")
	assert_eq(built["spawn"], Vector2(16, 16))
	assert_eq(built["pickups"].size(), 4)
	var kinds: Array[Pickup.Kind] = []
	for pickup: Pickup in built["pickups"]:
		kinds.append(pickup.kind)
	assert_eq(
		kinds,
		(
			[Pickup.Kind.COIN, Pickup.Kind.GEM, Pickup.Kind.KEY, Pickup.Kind.HEART]
			as Array[Pickup.Kind]
		)
	)
	assert_eq(built["hazards"].size(), 2)
	assert_false((built["hazards"][0] as Hazard).pointing_down)
	assert_true((built["hazards"][1] as Hazard).pointing_down)
	assert_eq(built["springs"].size(), 1)
	assert_eq(built["crystals"].size(), 1)
	assert_eq(built["checkpoints"].size(), 1)
	assert_not_null(built["goal"])
	assert_eq(built["enemies"].size(), 2)
	assert_eq((built["enemies"][1] as Enemy).kind, Enemy.Kind.FLYER)
	assert_eq(built["crumbles"].size(), 1)


func test_gems_and_checkpoints_are_numbered_in_reading_order() -> void:
	var built := _build("G.c.G\n.....\nc.G..")
	var gems: Array[int] = []
	for pickup: Pickup in built["pickups"]:
		gems.append(pickup.index)
	assert_eq(gems, [0, 1, 2] as Array[int])
	var flags: Array[int] = []
	for checkpoint: Checkpoint in built["checkpoints"]:
		flags.append(checkpoint.index)
	assert_eq(flags, [0, 1] as Array[int])


func test_things_are_placed_at_their_cell_centres() -> void:
	var built := _build("..o\n...\nF..")
	assert_eq((built["pickups"][0] as Pickup).position, Vector2(80, 16))
	assert_eq((built["goal"] as GoalFlag).position, Vector2(16, 80))


func test_a_map_without_a_spawn_reports_the_origin() -> void:
	assert_eq(_build("###")["spawn"], Vector2.ZERO)


func test_unknown_symbols_are_listed_once_each() -> void:
	var unknown := LevelBuilder.unknown_symbols(TextGrid.parse("#.X.X\n?..@."))
	assert_eq(unknown, ["X", "?"] as PackedStringArray)
	assert_eq(LevelBuilder.unknown_symbols(TextGrid.parse("#=CDHV~|S^voGkhdcFwf@. ")).size(), 0)


func test_every_symbol_in_the_table_is_distinct() -> void:
	var seen := {}
	for symbol in LevelBuilder.SYMBOLS:
		assert_false(seen.has(symbol), "'%s' is listed twice" % symbol)
		seen[symbol] = true
