extends GodotGoTest
## Versioned JSON save slots.

const SLOT := "framework_test"


func before_each() -> void:
	_clear()


func after_each() -> void:
	_clear()


func test_store_then_fetch_round_trips() -> void:
	assert_eq(SaveSystem.store(SLOT, {"level": 3, "best": 1200, "name": "hero"}), OK)
	var data := SaveSystem.fetch(SLOT)
	assert_eq(int(data["level"]), 3)
	assert_eq(int(data["best"]), 1200)
	assert_eq(data["name"], "hero")


func test_missing_slot_returns_the_fallback() -> void:
	assert_false(SaveSystem.has_slot(SLOT))
	var data := SaveSystem.fetch(SLOT, {"level": 1})
	assert_eq(int(data["level"]), 1)


func test_has_slot_and_erase() -> void:
	SaveSystem.store(SLOT, {"a": 1})
	assert_true(SaveSystem.has_slot(SLOT))
	assert_eq(SaveSystem.erase(SLOT), OK)
	assert_false(SaveSystem.has_slot(SLOT))
	assert_eq(SaveSystem.erase(SLOT), OK, "erasing a missing slot is not an error")


func test_store_overwrites() -> void:
	SaveSystem.store(SLOT, {"n": 1})
	SaveSystem.store(SLOT, {"n": 2})
	assert_eq(int(SaveSystem.fetch(SLOT)["n"]), 2)


func test_slot_names_are_sanitised() -> void:
	assert_eq(SaveSystem.sanitize("Level 1/../etc"), "level_1____etc")
	assert_eq(SaveSystem.sanitize(""), "default")
	assert_true(SaveSystem.path_for("A B").ends_with("a_b.json"))


func test_envelope_carries_a_version_and_timestamp() -> void:
	SaveSystem.store(SLOT, {"x": 1})
	var raw := FileAccess.get_file_as_string(SaveSystem.path_for(SLOT))
	var envelope: Variant = JSON.parse_string(raw)
	assert_true(envelope is Dictionary)
	assert_eq(int(envelope["version"]), SaveSystem.VERSION)
	assert_true(int(envelope["saved_at"]) > 0)
	assert_true(envelope["data"] is Dictionary)


func test_a_newer_schema_version_is_refused_rather_than_misread() -> void:
	var file := FileAccess.open(SaveSystem.path_for(SLOT), FileAccess.WRITE)
	assert_not_null(file)
	file.store_string(JSON.stringify({"version": SaveSystem.VERSION + 1, "data": {"x": 9}}))
	file.close()
	var data := SaveSystem.fetch(SLOT, {"x": 0})
	assert_eq(int(data["x"]), 0, "future files fall back instead of loading")


func test_corrupt_json_falls_back() -> void:
	var file := FileAccess.open(SaveSystem.path_for(SLOT), FileAccess.WRITE)
	file.store_string("{ this is not json")
	file.close()
	assert_eq(SaveSystem.fetch(SLOT, {"ok": true})["ok"], true)


func test_slots_lists_what_is_on_disk() -> void:
	SaveSystem.store(SLOT, {"a": 1})
	assert_true(SaveSystem.slots().has(SLOT))


func test_store_leaves_no_scratch_file_behind() -> void:
	assert_eq(SaveSystem.store(SLOT, {"a": 1}), OK)
	assert_false(FileAccess.file_exists(_temp_path()), "the scratch file is renamed, not kept")
	assert_eq(int(SaveSystem.fetch(SLOT)["a"]), 1)


func test_a_failed_write_leaves_the_previous_save_intact() -> void:
	assert_eq(SaveSystem.store(SLOT, {"level": 7}), OK)
	# A directory where the scratch file belongs makes the write fail before the
	# slot itself is touched, standing in for a crash or a full disk mid-write.
	assert_eq(DirAccess.make_dir_absolute(_temp_path()), OK)
	assert_ne(SaveSystem.store(SLOT, {"level": 1}), OK, "the failure is reported")
	assert_eq(int(SaveSystem.fetch(SLOT, {"level": 0})["level"]), 7, "the old save survives")


func test_a_stale_scratch_file_is_ignored_and_replaced() -> void:
	assert_eq(SaveSystem.store(SLOT, {"level": 4}), OK)
	var stale := FileAccess.open(_temp_path(), FileAccess.WRITE)
	stale.store_string('{"version": 1, "da')
	stale.close()
	assert_eq(int(SaveSystem.fetch(SLOT)["level"]), 4, "a torn scratch file never shadows the slot")
	assert_false(SaveSystem.slots().has(SLOT + ".json"), "scratch files are not listed as slots")
	assert_eq(SaveSystem.store(SLOT, {"level": 5}), OK)
	assert_false(FileAccess.file_exists(_temp_path()))
	assert_eq(int(SaveSystem.fetch(SLOT)["level"]), 5)


func test_erase_also_removes_a_stale_scratch_file() -> void:
	SaveSystem.store(SLOT, {"a": 1})
	var stale := FileAccess.open(_temp_path(), FileAccess.WRITE)
	stale.store_string("{")
	stale.close()
	assert_eq(SaveSystem.erase(SLOT), OK)
	assert_false(FileAccess.file_exists(_temp_path()))


func _temp_path() -> String:
	return SaveSystem.path_for(SLOT) + SaveSystem.TEMP_SUFFIX


func _clear() -> void:
	if DirAccess.dir_exists_absolute(_temp_path()):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_temp_path()))
	SaveSystem.erase(SLOT)
