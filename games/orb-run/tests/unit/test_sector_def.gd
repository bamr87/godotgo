extends GodotGoTest
## The sector text format: what parses, what is refused and why, and the plain
## geometry everything else is built from.

const TINY := "res://tests/fixtures/tiny.txt"
const EVERYTHING := "res://tests/fixtures/everything.txt"


func test_a_sector_file_parses_into_plain_data() -> void:
	var def := SectorDef.from_file(TINY)
	assert_true(def.is_valid(), "; ".join(def.errors))
	assert_eq(def.name, "Tiny")
	assert_eq(def.intro, "A fixture.")
	assert_eq(def.time_limit, 30.0)
	assert_eq(def.gold, 20.0)
	assert_eq(def.silver, 10.0)
	assert_eq(def.facing, Vector2i(1, 0))
	assert_eq(def.hazard_start, -4.0)
	assert_eq(def.hazard_speed, 0.5)
	assert_eq(def.hazard_delay, 1.0)
	assert_eq(def.pad_height, 4.0)
	assert_eq(Vector2i(def.width, def.depth), Vector2i(5, 3))
	assert_eq(def.spawn, Vector2i(0, 0))
	assert_eq(def.gate, Vector2i(4, 2))
	assert_eq(def.orbs, [Vector2i(2, 0)] as Array[Vector2i])
	assert_eq(def.checkpoints, [Vector2i(1, 2)] as Array[Vector2i])


func test_heights_are_levels_and_a_dot_is_void() -> void:
	var def := SectorDef.from_file(TINY)
	assert_eq(def.level_at(Vector2i(0, 0)), 1)
	assert_eq(def.level_at(Vector2i(4, 2)), 3)
	assert_eq(def.level_at(Vector2i(3, 0)), SectorDef.VOID)
	assert_eq(def.level_at(Vector2i(9, 9)), SectorDef.VOID, "outside the grid is void too")
	assert_true(def.is_ground(Vector2i(0, 0)))
	assert_false(def.is_ground(Vector2i(3, 0)))
	assert_false(def.in_bounds(Vector2i(-1, 0)))


func test_letters_carry_heights_above_nine() -> void:
	var def := SectorDef.parse("time: 9\ngold: 5\nsilver: 2\n[height]\n9az\n[entities]\nSoG")
	assert_true(def.is_valid(), "; ".join(def.errors))
	assert_eq(def.level_at(Vector2i(0, 0)), 9)
	assert_eq(def.level_at(Vector2i(1, 0)), 10)
	assert_eq(def.level_at(Vector2i(2, 0)), 35)
	assert_eq(SectorDef.height_symbol(10), "a")
	assert_eq(SectorDef.height_symbol(-1), ".")


func test_cells_map_to_world_positions_and_back() -> void:
	var def := SectorDef.from_file(TINY)
	assert_eq(def.cell_center(Vector2i(0, 0)), Vector3(1.0, 1.0, 1.0))
	assert_eq(def.cell_center(Vector2i(4, 2)), Vector3(9.0, 3.0, 5.0))
	assert_eq(def.top_y(Vector2i(4, 0)), 2.0)
	assert_eq(def.cell_at(Vector3(9.3, 0.0, 5.9)), Vector2i(4, 2))
	assert_eq(def.world_size(), Vector2(10.0, 6.0))


func test_every_entity_symbol_is_understood() -> void:
	var def := SectorDef.from_file(EVERYTHING)
	assert_true(def.is_valid(), "; ".join(def.errors))
	assert_eq(def.orbs.size(), 3)
	assert_eq(def.pads, [Vector2i(1, 1)] as Array[Vector2i])
	assert_eq(def.big_pads, [Vector2i(1, 3)] as Array[Vector2i])
	assert_eq(def.turrets, [Vector2i(6, 0)] as Array[Vector2i])
	assert_eq(def.spinners, [Vector2i(6, 2)] as Array[Vector2i])
	assert_eq(def.shock_panels, [Vector2i(3, 1)] as Array[Vector2i])
	assert_eq(def.boosts.size(), 4)
	assert_eq(def.boosts[Vector2i(2, 0)], Vector2i(1, 0), "> pushes east")
	assert_eq(def.boosts[Vector2i(2, 4)], Vector2i(-1, 0), "< pushes west")
	assert_eq(def.boosts[Vector2i(7, 3)], Vector2i(0, 1), "v pushes south")
	assert_eq(def.boosts[Vector2i(6, 4)], Vector2i(0, -1), "^ pushes north, up the page")
	assert_eq(def.facing, Vector2i(0, 1))


func test_a_big_pad_throws_higher_than_a_pad() -> void:
	var def := SectorDef.from_file(EVERYTHING)
	assert_eq(def.pad_height_at(Vector2i(1, 1)), 5.0)
	assert_eq(def.pad_height_at(Vector2i(1, 3)), 5.0 * SectorDef.BIG_PAD_FACTOR)
	assert_eq(def.pad_height_at(Vector2i(0, 0)), 0.0, "no pad, no throw")


func test_a_digit_pair_is_one_moving_platform_and_not_ground() -> void:
	var def := SectorDef.from_file(EVERYTHING)
	assert_eq(def.movers.size(), 1)
	assert_eq(def.movers[0]["id"], "1")
	assert_eq(def.movers[0]["from"], Vector2i(3, 2))
	assert_eq(def.movers[0]["to"], Vector2i(4, 2))
	assert_true(def.is_mover_end(Vector2i(3, 2)))
	assert_false(def.is_ground(Vector2i(3, 2)), "the platform is the floor there, not a column")
	assert_true(def.is_standable(Vector2i(3, 2)))


func test_the_grids_round_trip_through_text() -> void:
	var def := SectorDef.from_file(EVERYTHING)
	var again := SectorDef.parse("time: 90\ngold: 60\nsilver: 40\n" + def.to_text())
	assert_true(again.is_valid(), "; ".join(again.errors))
	assert_eq(again.to_text(), def.to_text())
	assert_true(def.to_text().contains("S.>.o.T..."), def.to_text())


func test_flat_ground_merges_into_few_slabs() -> void:
	var def := SectorDef.from_file(TINY)
	var slabs := def.slabs()
	# 11 ground cells: one 3x2 slab and a 2x1 at level 1, a 1x2 at level 2 and
	# the gate's single cell at level 3.
	assert_eq(slabs.size(), 4)
	assert_eq(slabs[0]["rect"], Rect2i(0, 0, 3, 2))
	assert_eq(slabs[0]["level"], 1)
	assert_eq(slabs[1]["rect"], Rect2i(4, 0, 1, 2))
	assert_eq(slabs[1]["level"], 2)
	var covered := 0
	for slab in slabs:
		covered += (slab["rect"] as Rect2i).get_area()
	assert_eq(covered, 11, "every ground cell is in exactly one slab")


func test_slabs_never_cover_a_platform_end_or_the_void() -> void:
	var def := SectorDef.from_file(EVERYTHING)
	for slab in def.slabs():
		var rect: Rect2i = slab["rect"]
		for x in range(rect.position.x, rect.end.x):
			for z in range(rect.position.y, rect.end.y):
				assert_true(def.is_ground(Vector2i(x, z)), "slab covers %d,%d" % [x, z])
				assert_eq(def.level_at(Vector2i(x, z)), slab["level"])


func test_a_missing_file_is_an_error_not_a_crash() -> void:
	var def := SectorDef.from_file("res://sectors/nope.txt")
	assert_false(def.is_valid())
	assert_true(def.errors[0].contains("no such sector file"))


func test_structural_mistakes_are_named() -> void:
	var cases := {
		"time: 9\ngold: 5\nsilver: 2\n[entities]\nS": "no [height] section",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n11": "no [entities] section",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n111\n[entities]\n.oG": "no spawn",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n111\n[entities]\nSo.": "no gate",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n111\n[entities]\nS.G": "no orbs",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n1111\n[entities]\nSSoG": "more than one spawn",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n11.1\n[entities]\nSooG": "no ground under it",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n11?1\n[entities]\nSo.G": "unknown height ?",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n1111\n[entities]\nSo#G": "unknown entity #",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n1111\n[entities]\nSo1G": "needs exactly two ends",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n1.1.11\n[entities]\nS1o1.G":
		"needs a height under it",
		"time: 9\ngold: 5\nsilver: 2\n[height]\n11\n[entities]\nSoG": "[entities] is 3x1",
		"time: 9\ngold: 9\nsilver: 2\n[height]\n111\n[entities]\nSoG": "medal times",
		"time: x\ngold: 5\nsilver: 2\n[height]\n111\n[entities]\nSoG": "time must be a number",
		"speed: 3\ntime: 9\ngold: 5\nsilver: 2\n[height]\n111\n[entities]\nSoG":
		"unknown header key",
		"facing: up\ntime: 9\ngold: 5\nsilver: 2\n[height]\n111\n[entities]\nSoG": "facing must be",
	}
	for text: String in cases:
		var def := SectorDef.parse(text)
		assert_false(def.is_valid(), "should be refused: %s" % text)
		var found := false
		for error in def.errors:
			found = found or error.contains(cases[text])
		assert_true(found, "expected '%s' in %s" % [cases[text], def.errors])
