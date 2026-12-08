extends GodotGoTest
## Per-level records in a SaveSystem slot: each figure improves on its own,
## levels unlock in order, and the file survives being reopened.

const SLOT := "leap_test_records"
const IDS: Array[String] = ["one", "two", "three"]

var _real_slot := ""


func before_each() -> void:
	_real_slot = Records.slot_name
	Records.slot_name = SLOT
	Records.erase()
	Game.reset()


func after_each() -> void:
	Records.erase()
	Records.slot_name = _real_slot


func test_the_suite_never_touches_the_players_slot() -> void:
	assert_ne(SLOT, _real_slot)
	assert_eq(_real_slot, "leap_records")


func test_a_level_never_finished_has_an_empty_record() -> void:
	var entry := Records.new().entry("one")
	assert_false(entry["completed"])
	assert_eq(entry["time"], 0.0)
	assert_eq(entry["medal"], Game.MEDAL_NONE)
	assert_eq(entry["gems"], [] as Array[int])
	assert_eq(entry["deaths"], -1, "no figure yet, which is not the same as zero deaths")


func test_the_first_finish_records_everything() -> void:
	var records := Records.new()
	var improved := records.submit("one", 31.5, [2, 0], 1, Game.MEDAL_SILVER)
	assert_true(improved["first_clear"])
	assert_true(improved["new_time"])
	assert_true(improved["new_medal"])
	assert_eq(improved["new_gems"], 2)
	var entry := records.entry("one")
	assert_true(entry["completed"])
	assert_almost_eq(entry["time"], 31.5)
	assert_eq(entry["medal"], Game.MEDAL_SILVER)
	assert_eq(entry["gems"], [0, 2] as Array[int], "kept sorted")
	assert_eq(entry["deaths"], 1)


func test_a_slower_run_does_not_replace_a_faster_one() -> void:
	var records := Records.new()
	records.submit("one", 20.0, [], 0, Game.MEDAL_GOLD)
	var improved := records.submit("one", 45.0, [], 2, Game.MEDAL_BRONZE)
	assert_false(improved["first_clear"])
	assert_false(improved["new_time"])
	assert_false(improved["new_medal"])
	assert_false(improved["new_deaths"])
	var entry := records.entry("one")
	assert_almost_eq(entry["time"], 20.0)
	assert_eq(entry["medal"], Game.MEDAL_GOLD)
	assert_eq(entry["deaths"], 0)


func test_each_figure_improves_on_its_own() -> void:
	var records := Records.new()
	records.submit("one", 20.0, [0], 3, Game.MEDAL_GOLD)
	# Slower, but it found a new gem and lost fewer hearts.
	var improved := records.submit("one", 50.0, [1], 1, Game.MEDAL_BRONZE)
	assert_false(improved["new_time"])
	assert_eq(improved["new_gems"], 1)
	assert_true(improved["new_deaths"])
	var entry := records.entry("one")
	assert_almost_eq(entry["time"], 20.0, 0.0001, "the fast time stands")
	assert_eq(entry["gems"], [0, 1] as Array[int], "gems add up across runs")
	assert_eq(entry["deaths"], 1)
	assert_eq(entry["medal"], Game.MEDAL_GOLD)


func test_a_gem_counts_once_however_often_it_is_found() -> void:
	var records := Records.new()
	records.submit("one", 20.0, [1], 0, Game.MEDAL_GOLD)
	var improved := records.submit("one", 20.0, [1], 0, Game.MEDAL_GOLD)
	assert_eq(improved["new_gems"], 0)
	assert_eq(records.entry("one")["gems"], [1] as Array[int])


func test_levels_unlock_in_order() -> void:
	var records := Records.new()
	assert_true(records.is_unlocked(0, IDS), "the first level is always open")
	assert_false(records.is_unlocked(1, IDS))
	assert_false(records.is_unlocked(2, IDS))
	records.submit("one", 30.0, [], 0, Game.MEDAL_BRONZE)
	assert_true(records.is_unlocked(1, IDS))
	assert_false(records.is_unlocked(2, IDS), "finishing one opens the next, not all of them")
	assert_false(records.is_unlocked(3, IDS), "there is no fourth level to open")


func test_next_unbeaten_is_the_first_level_not_finished() -> void:
	var records := Records.new()
	assert_eq(records.next_unbeaten(IDS), 0)
	records.submit("one", 30.0, [], 0, Game.MEDAL_BRONZE)
	assert_eq(records.next_unbeaten(IDS), 1)
	records.submit("two", 30.0, [], 0, Game.MEDAL_BRONZE)
	records.submit("three", 30.0, [], 0, Game.MEDAL_BRONZE)
	assert_eq(records.next_unbeaten(IDS), 2, "with everything finished it stays on the last")


func test_gems_are_totalled_across_levels() -> void:
	var records := Records.new()
	records.submit("one", 30.0, [0, 1, 2], 0, Game.MEDAL_BRONZE)
	records.submit("two", 30.0, [1], 0, Game.MEDAL_BRONZE)
	assert_eq(records.total_gems(IDS), 4)


func test_records_survive_being_reopened() -> void:
	Records.new().submit("one", 27.25, [0, 2], 1, Game.MEDAL_SILVER)
	assert_true(SaveSystem.has_slot(SLOT))
	var reopened := Records.new()
	var entry := reopened.entry("one")
	assert_true(entry["completed"])
	assert_almost_eq(entry["time"], 27.25)
	assert_eq(entry["medal"], Game.MEDAL_SILVER)
	assert_eq(
		entry["gems"], [0, 2] as Array[int], "JSON turns ints into floats; they come back as ints"
	)
	assert_eq(entry["deaths"], 1)
	assert_true(reopened.is_unlocked(1, IDS))


func test_erasing_starts_over() -> void:
	Records.new().submit("one", 27.0, [], 0, Game.MEDAL_GOLD)
	Records.erase()
	assert_false(SaveSystem.has_slot(SLOT))
	assert_false(Records.new().is_completed("one"))


func test_a_corrupt_slot_is_treated_as_no_records() -> void:
	SaveSystem.store(SLOT, {"levels": "not a dictionary"})
	var records := Records.new()
	assert_false(records.is_completed("one"))
	assert_eq(records.next_unbeaten(IDS), 0)
