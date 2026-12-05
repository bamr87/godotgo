extends GodotGoTest
## The proof that a level can be finished: what it accepts, what it refuses,
## that it follows the hero's own tunables, and that every shipped level passes.

## A screen-sized frame every small test map is dropped into: the validator
## refuses anything smaller than the screen.
const WIDTH := 32
const HEIGHT := 18

var _tuning: Dictionary


func before_each() -> void:
	_tuning = LevelValidator.live_tuning()


## Builds a level from [param rows], the bottom rows of a map; sky is added
## above and to the right to fill the frame. Three gems are tucked beside the
## spawn unless the rows place their own, so only the route under test matters.
func _level(rows: Array[String], own_gems: bool = false) -> LevelData:
	var lines: Array[String] = []
	for i in HEIGHT - rows.size():
		lines.append(".".repeat(WIDTH))
	for row in rows:
		lines.append(row + ".".repeat(WIDTH - row.length()))
	var data := LevelData.parse("\n".join(lines), "probe")
	if not own_gems:
		var spawn := data.grid.find_first("@")
		for i in 3:
			data.grid.set_at(spawn + Vector2i(0, -1 - i), "G")
	return data


func _check(rows: Array[String], own_gems: bool = false) -> Dictionary:
	return LevelValidator.validate(_level(rows, own_gems), _tuning)


func _errors(report: Dictionary) -> String:
	return "; ".join(report["errors"])


# --- structure --------------------------------------------------------------


func test_an_empty_map_is_refused() -> void:
	var report := LevelValidator.validate(LevelData.parse(""), _tuning)
	assert_false(report["ok"])
	assert_true(_errors(report).contains("empty"))


func test_a_map_smaller_than_the_screen_is_refused() -> void:
	var report := LevelValidator.validate(LevelData.parse("@GGG.F\n######"), _tuning)
	assert_false(report["ok"])
	assert_true(_errors(report).contains("screen"), _errors(report))


func test_a_level_needs_exactly_one_spawn_one_goal_and_three_gems() -> void:
	assert_true(_errors(_check(["....F", "#####"])).contains("spawn"))
	assert_true(_errors(_check(["@....", "#####"])).contains("goal"))
	assert_true(_errors(_check(["@.F.F", "#####"])).contains("goal"))
	var two_gems := _check(["@GG.F", "#####"], true)
	assert_true(_errors(two_gems).contains("big gems"), _errors(two_gems))


func test_an_unknown_symbol_is_named() -> void:
	var report := _check(["@.X.F", "#####"])
	assert_true(_errors(report).contains("unknown symbol 'X'"), _errors(report))


func test_an_unknown_theme_is_refused() -> void:
	var data := _level(["@...F", "#####"])
	data.theme = "moonbase"
	var report := LevelValidator.validate(data, _tuning)
	assert_true(_errors(report).contains("theme"), _errors(report))


func test_medal_times_must_make_sense() -> void:
	var data := _level(["@...F", "#####"])
	data.gold = 50.0
	data.silver = 30.0
	assert_true(_errors(LevelValidator.validate(data, _tuning)).contains("medal"))


func test_a_door_needs_a_key_somewhere() -> void:
	var report := _check(["@..D.F", "######"])
	assert_true(_errors(report).contains("key"), _errors(report))


func test_a_spring_or_a_grub_in_mid_air_is_refused() -> void:
	assert_true(_errors(_check(["..S...", "@....F", "######"])).contains("spring"))
	assert_true(_errors(_check(["..w...", "@....F", "######"])).contains("grub"))


func test_a_grub_under_a_low_ceiling_is_refused() -> void:
	var report := _check(["..######..", "..........", "@...w....F", "##########"])
	assert_true(_errors(report).contains("ceiling"), _errors(report))


func test_a_platform_with_no_rail_is_refused() -> void:
	var report := _check(["@.HH..F", "##..###"])
	assert_true(_errors(report).contains("rail"), _errors(report))


# --- routes -----------------------------------------------------------------


func test_flat_ground_passes() -> void:
	var report := _check(["@.....F", "#######"])
	assert_true(report["ok"], _errors(report))
	assert_true(report["standing"] >= 7)


func test_the_goal_must_actually_be_reachable() -> void:
	var wall := "....#...."
	var report := _check([wall, wall, wall, wall, wall, wall, "@...#...F", "#########"])
	assert_false(report["ok"], "a wall seven tiles high with nothing to climb it by")
	assert_true(_errors(report).contains("goal flag"), _errors(report))


func test_a_gap_a_jump_can_cross_passes_and_a_wider_one_fails() -> void:
	var crossable := _check(["@...........F", "####...######"])
	assert_true(crossable["ok"], _errors(crossable))
	var too_wide := _check(["@........................F", "####............##########"])
	assert_false(too_wide["ok"], "twelve cells is beyond a jump and a dash together")


func test_a_gap_too_wide_to_jump_needs_the_dash() -> void:
	var rows: Array[String] = ["@..............F", "####......######"]
	var with_dash := _check(rows)
	assert_true(with_dash["ok"], _errors(with_dash))
	_tuning["dash_speed"] = 0.0
	var without := _check(rows)
	assert_false(without["ok"], "six cells cannot be jumped; only the dash makes it")


func test_a_ledge_three_tiles_up_is_reachable_and_five_is_not() -> void:
	var three := _check(["......F", "....###", "....###", "@...###", "#######"])
	assert_true(three["ok"], _errors(three))
	var five := _check(
		["......F", "....###", "....###", "....###", "....###", "@...###", "#######"]
	)
	assert_false(five["ok"])


func test_a_spring_reaches_what_a_jump_cannot() -> void:
	var report := _check(
		["......F", "....###", "....###", "....###", "....###", "@.S.###", "#######"]
	)
	assert_true(report["ok"], _errors(report))


func test_retuning_the_jump_too_low_breaks_a_level_that_passed() -> void:
	var rows: Array[String] = ["......F", "....###", "....###", "@...###", "#######"]
	assert_true(_check(rows)["ok"])
	_tuning["jump_speed"] = 300.0
	var report := _check(rows)
	assert_false(report["ok"], "a 300 px/s jump cannot climb three tiles")
	assert_true(_errors(report).contains("cannot be reached"))


func test_two_facing_walls_can_be_climbed_and_one_cannot() -> void:
	var chimney := _check(
		[
			"#...#.F",
			"#...###",
			"#...###",
			"#...###",
			"#...###",
			"#...###",
			"#...###",
			"#@..###",
			"#######",
		]
	)
	assert_true(chimney["ok"], _errors(chimney))
	var lone_wall := _check(
		[
			"......F",
			"....###",
			"....###",
			"....###",
			"....###",
			"....###",
			"....###",
			".@..###",
			"#######",
		]
	)
	assert_false(lone_wall["ok"], "with the far wall gone there is nothing to kick back from")


func test_a_plank_is_stood_on_and_jumped_up_through() -> void:
	var report := _check(
		["..F......", ".===.....", ".........", "...===...", ".........", "@........", "#########"]
	)
	assert_true(report["ok"], _errors(report))


func test_spikes_are_never_stood_on_but_can_be_jumped() -> void:
	var hop := _check(["@...^^....F", "###########"])
	assert_true(hop["ok"], _errors(hop))
	var carpet := _check(["@..^^^^^^^^^^^^..F", "##################"])
	assert_false(carpet["ok"], "eleven cells of spikes is further than anything flies")


func test_a_moving_platform_bridges_a_gap() -> void:
	var with_platform := _check(["@..................F", "####HH~~~~~~~..#####"])
	assert_true(with_platform["ok"], _errors(with_platform))
	var without := _check(["@..................F", "####...........#####"])
	assert_false(without["ok"])


func test_a_lift_carries_the_hero_up() -> void:
	var report := _check(
		[
			"........F",
			"......###",
			"...VV.###",
			"...|..###",
			"...|..###",
			"...|..###",
			"...|..###",
			"@..|..###",
			"#########",
		]
	)
	assert_true(report["ok"], _errors(report))


func test_a_door_is_a_wall_until_a_key_has_been_reached() -> void:
	var wall_above := "....#....."
	var key_first := _check([wall_above, wall_above, wall_above, "@.k.D....F", "##########"])
	assert_true(key_first["ok"], _errors(key_first))
	var key_behind := _check([wall_above, wall_above, wall_above, "@...D.k..F", "##########"])
	assert_false(key_behind["ok"], "the only key is on the far side of the only door")
	assert_true(_errors(key_behind).contains("goal flag"), _errors(key_behind))


func test_a_crystal_chain_carries_a_dash_across_a_gap_too_wide_for_one() -> void:
	var rows: Array[String] = [
		"........d...d.............",
		"..........................",
		"..........................",
		"@.........................",
		"####............##########",
	]
	var with_crystals := _level(rows)
	with_crystals.grid.set_at(Vector2i(25, HEIGHT - 2), "F")
	var report := LevelValidator.validate(with_crystals, _tuning)
	assert_true(report["ok"], _errors(report))
	var bare := _level(rows)
	bare.grid.set_at(Vector2i(25, HEIGHT - 2), "F")
	for cell in bare.grid.find_all("d"):
		bare.grid.set_at(cell, ".")
	assert_false(LevelValidator.validate(bare, _tuning)["ok"], "twelve cells with no crystals")


func test_every_gem_key_and_checkpoint_must_be_reachable_too() -> void:
	var rows: Array[String] = [
		"G.........",
		"..........",
		"..........",
		"..........",
		"..........",
		"@GG...c..F",
		"##########"
	]
	var report := _check(rows, true)
	assert_false(report["ok"], "one gem floats five tiles up with nothing under it")
	assert_true(_errors(report).contains("big gem at (0, %d)" % (HEIGHT - 7)), _errors(report))
	assert_eq(report["reached"]["G"], 2)
	assert_eq(report["totals"]["G"], 3)
	assert_eq(report["reached"]["c"], 1)


func test_coins_out_of_reach_only_warn() -> void:
	var report := _check(
		[
			"o.........",
			"..........",
			"..........",
			"..........",
			"..........",
			"..........",
			"..........",
			"@........F",
			"##########"
		]
	)
	assert_true(report["ok"], _errors(report))
	assert_eq(report["warnings"].size(), 1)
	assert_true(str(report["warnings"][0]).contains("o"))


# --- the model against the real hero ----------------------------------------


func test_the_model_never_promises_more_than_the_hero_has() -> void:
	var hero := Hero.new()
	var analytic := hero.jump_speed * hero.jump_speed / (2.0 * float(_tuning["gravity"]))
	assert_true(LevelValidator.jump_rise(_tuning) <= analytic, "the model jumps no higher")
	# Real reach: time in the air at full speed. The model must fall short of it.
	var up := hero.jump_speed / float(_tuning["gravity"])
	var down := sqrt(2.0 * analytic / (float(_tuning["gravity"]) * hero.fall_gravity_scale))
	var real_reach := hero.speed * (up + down)
	var model_reach := LevelValidator.jump_reach_cells(_tuning) * LevelBuilder.TILE
	assert_true(model_reach <= real_reach, "model %f px, hero %f px" % [model_reach, real_reach])
	assert_true(model_reach >= real_reach * 0.7, "but not so short that it is useless")
	hero.free()


func test_the_live_tuning_is_the_heros_and_the_springs() -> void:
	var hero := Hero.new()
	var spring := Spring.new()
	assert_eq(_tuning["jump_speed"], hero.jump_speed)
	assert_eq(_tuning["speed"], hero.speed)
	assert_eq(_tuning["spring_speed"], spring.launch_speed)
	assert_eq(_tuning["tile"], float(LevelBuilder.TILE))
	hero.free()
	spring.free()


# --- the shipped levels -----------------------------------------------------


func test_every_shipped_level_is_proven_finishable() -> void:
	assert_eq(LevelCatalog.size(), 6)
	for id in LevelCatalog.IDS:
		var data := LevelCatalog.load_level(id)
		var report := LevelValidator.validate(data, _tuning)
		assert_true(report["ok"], "%s: %s" % [id, _errors(report)])
		assert_eq(report["reached"]["G"], 3, "%s: all three gems" % id)
		assert_eq(report["reached"]["F"], 1, "%s: the flag" % id)
		assert_eq(report["reached"]["c"], report["totals"]["c"], "%s: every checkpoint" % id)
		assert_eq(report["reached"]["k"], report["totals"]["k"], "%s: every key" % id)
		assert_eq(report["warnings"].size(), 0, "%s: %s" % [id, report["warnings"]])


func test_a_shipped_level_fails_when_the_jump_is_retuned_too_low() -> void:
	_tuning["jump_speed"] = 330.0
	var report := LevelValidator.validate(LevelCatalog.load_level("level_1"), _tuning)
	assert_false(report["ok"], "level 1's planks are two tiles apart; this jump clears one")


func test_a_shipped_level_fails_when_edited_into_impossibility() -> void:
	var data := LevelCatalog.load_level("level_5")
	for cell in data.grid.find_all("S"):
		data.grid.set_at(cell, ".")
	var report := LevelValidator.validate(data, _tuning)
	assert_false(report["ok"], "without its springs the key tower cannot be climbed")
	assert_true(_errors(report).contains("key"), _errors(report))
