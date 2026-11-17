extends GodotGoTest
## Level files: the header beside the map, the catalog of shipped levels, the
## themes that dress them, and the export preset that has to name them.


func test_the_header_is_read_and_the_rest_is_the_map() -> void:
	var text := ":name Test Run\n:theme frost\n:gold 12.5\n:silver 30\n"
	text += ":hint Mind the gap.\n\n@..F\n####\n"
	var data := LevelData.parse(text, "probe")
	assert_eq(data.id, "probe")
	assert_eq(data.name, "Test Run")
	assert_eq(data.theme, "frost")
	assert_almost_eq(data.gold, 12.5)
	assert_almost_eq(data.silver, 30.0)
	assert_eq(data.hint, "Mind the gap.")
	assert_eq(data.grid.width, 4)
	assert_eq(data.grid.height, 2)
	assert_eq(data.grid.to_text(), "@..F\n####")


func test_a_map_with_no_header_gets_the_defaults() -> void:
	var data := LevelData.parse("@.F\n###")
	assert_eq(data.name, "Untitled")
	assert_eq(data.theme, LevelThemes.DEFAULT)
	assert_true(data.gold > 0.0 and data.silver >= data.gold)
	assert_eq(data.grid.height, 2)


func test_an_unknown_header_key_is_ignored() -> void:
	var data := LevelData.parse(":author somebody\n:name Kept\n\n@.F\n###")
	assert_eq(data.name, "Kept")
	assert_eq(data.grid.height, 2, "the unknown line is not mistaken for a row of the map")


func test_count_counts_a_symbol() -> void:
	var data := LevelData.parse("o.o.o\n#####")
	assert_eq(data.count("o"), 3)
	assert_eq(data.count("G"), 0)


func test_a_missing_file_gives_an_empty_level() -> void:
	var data := LevelData.from_file("res://levels/nope.txt", "nope")
	assert_eq(data.id, "nope")
	assert_eq(data.grid.width, 0)


func test_the_catalog_lists_six_levels_that_all_load() -> void:
	assert_eq(LevelCatalog.size(), 6)
	var names := {}
	for i in LevelCatalog.size():
		var id := LevelCatalog.id_at(i)
		assert_true(FileAccess.file_exists(LevelCatalog.path_for(id)), "%s has no file" % id)
		var data := LevelCatalog.load_index(i)
		assert_eq(data.id, id)
		assert_true(data.grid.width >= 30 and data.grid.height >= 17, "%s is too small" % id)
		assert_ne(data.name, "Untitled", "%s has no name" % id)
		assert_false(names.has(data.name), "two levels are called %s" % data.name)
		names[data.name] = true
		assert_false(data.hint.is_empty(), "%s has no hint" % id)
		assert_true(data.silver > data.gold and data.gold > 0.0, "%s medal times" % id)


func test_the_catalog_clamps_an_index_out_of_range() -> void:
	assert_eq(LevelCatalog.id_at(-3), LevelCatalog.IDS[0])
	assert_eq(LevelCatalog.id_at(99), LevelCatalog.IDS[LevelCatalog.size() - 1])


func test_every_level_uses_a_real_theme_and_each_uses_its_own() -> void:
	var used := {}
	for id in LevelCatalog.IDS:
		var data := LevelCatalog.load_level(id)
		assert_true(LevelThemes.has(data.theme), "%s names the theme %s" % [id, data.theme])
		assert_false(used.has(data.theme), "%s reuses the theme %s" % [id, data.theme])
		used[data.theme] = true


func test_every_theme_has_every_colour_role() -> void:
	for theme_name in LevelThemes.names():
		var palette := LevelThemes.palette(theme_name)
		for role: String in ["sky_top", "sky_bottom", "far", "near", "cloud", "ground", "cap"]:
			assert_true(palette.has(role), "%s has no %s" % [theme_name, role])
			assert_is(palette[role], TYPE_COLOR, "%s.%s" % [theme_name, role])


func test_an_unknown_theme_falls_back_to_the_default() -> void:
	assert_false(LevelThemes.has("moonbase"))
	assert_eq(LevelThemes.palette("moonbase"), LevelThemes.palette(LevelThemes.DEFAULT))


func test_each_level_introduces_what_its_name_promises() -> void:
	var features := {
		"level_2": "SHV",
		"level_3": "C",
		"level_4": "d",
		"level_5": "kD",
		"level_6": "kDdCSH",
	}
	for id: String in features:
		var data := LevelCatalog.load_level(id)
		for symbol in features[id] as String:
			assert_true(data.count(symbol) > 0, "%s should contain '%s'" % [id, symbol])
	assert_eq(LevelCatalog.load_level("level_1").count("d"), 0, "the first level needs no dash")


func test_the_export_presets_name_the_level_files() -> void:
	# A .txt file is not an imported resource, so a preset that does not name
	# it ships a game with no levels in it.
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	assert_true(presets.contains('include_filter="levels/*.txt"'))
