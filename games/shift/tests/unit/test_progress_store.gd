extends GodotGoTest
## Saved progress: a record only ever improves, survives a restart of the game
## and never touches the player's real slot from a test.

const SLOT := "shift-test-progress"

var _store: ProgressStore


func before_each() -> void:
	SaveSystem.erase(SLOT)
	_store = ProgressStore.new(SLOT)


func after_each() -> void:
	SaveSystem.erase(SLOT)


func test_a_fresh_store_knows_nothing() -> void:
	assert_eq(_store.best_moves("level_01"), 0)
	assert_eq(_store.stars("level_01"), 0)
	assert_false(_store.is_completed("level_01"))
	assert_false(_store.has_record("level_01"))
	assert_eq(_store.completed_count(), 0)


func test_the_tests_do_not_use_the_players_slot() -> void:
	assert_ne(SLOT, ProgressStore.SLOT)
	assert_eq(_store.slot, SLOT)
	assert_eq(ProgressStore.new().slot, ProgressStore.SLOT)


func test_a_first_solve_is_recorded_as_a_best() -> void:
	assert_true(_store.record_completion("level_01", 12, 2))
	assert_eq(_store.best_moves("level_01"), 12)
	assert_eq(_store.stars("level_01"), 2)
	assert_true(_store.is_completed("level_01"))
	assert_eq(_store.completed_count(), 1)


func test_a_better_solve_replaces_a_worse_one() -> void:
	_store.record_completion("level_01", 20, 1)
	assert_true(_store.record_completion("level_01", 12, 3))
	assert_eq(_store.best_moves("level_01"), 12)
	assert_eq(_store.stars("level_01"), 3)


func test_a_worse_solve_changes_nothing() -> void:
	_store.record_completion("level_01", 12, 3)
	assert_false(_store.record_completion("level_01", 30, 1))
	assert_eq(_store.best_moves("level_01"), 12)
	assert_eq(_store.stars("level_01"), 3, "stars never go down either")
	assert_false(_store.record_completion("level_01", 12, 3), "equalling a best is not beating it")


func test_levels_are_recorded_separately() -> void:
	_store.record_completion("level_01", 12, 3)
	_store.record_completion("level_02", 40, 1)
	assert_eq(_store.best_moves("level_02"), 40)
	assert_eq(_store.best_moves("level_01"), 12)
	assert_eq(_store.completed_count(), 2)


func test_progress_survives_a_new_store_on_the_same_slot() -> void:
	_store.record_completion("level_03", 27, 3)
	var reopened := ProgressStore.new(SLOT)
	assert_eq(reopened.best_moves("level_03"), 27)
	assert_eq(reopened.stars("level_03"), 3)
	assert_true(reopened.is_completed("level_03"))
	assert_true(SaveSystem.has_slot(SLOT))


func test_a_solve_always_records_at_least_one_move_and_one_star() -> void:
	_store.record_completion("level_01", 0, 0)
	assert_eq(_store.best_moves("level_01"), 1, "0 is the 'never solved' sentinel")
	assert_eq(_store.stars("level_01"), 1)
	_store.record_completion("level_02", 5, 9)
	assert_eq(_store.stars("level_02"), 3, "and never more than three")


func test_erasing_forgets_everything() -> void:
	_store.record_completion("level_01", 12, 3)
	assert_eq(_store.erase_progress(), OK)
	assert_eq(_store.completed_count(), 0)
	assert_false(SaveSystem.has_slot(SLOT))
	assert_eq(ProgressStore.new(SLOT).best_moves("level_01"), 0)


func test_a_malformed_slot_loads_as_empty_instead_of_failing() -> void:
	SaveSystem.store(SLOT, {"levels": "not a dictionary"})
	assert_eq(ProgressStore.new(SLOT).completed_count(), 0)
	SaveSystem.store(SLOT, {"levels": {"level_01": 7, "level_02": {"best_moves": 9.0}}})
	var store := ProgressStore.new(SLOT)
	assert_false(store.has_record("level_01"), "an entry that is not a record is skipped")
	assert_eq(store.best_moves("level_02"), 9, "a float from JSON is read as a count")
	assert_false(store.is_completed("level_02"))


func test_out_of_range_values_in_a_file_are_clamped() -> void:
	SaveSystem.store(
		SLOT, {"levels": {"level_01": {"best_moves": -4, "stars": 12, "completed": true}}}
	)
	var store := ProgressStore.new(SLOT)
	assert_eq(store.best_moves("level_01"), 0)
	assert_eq(store.stars("level_01"), 3)
