extends GodotGoTest
## Saved results per sector: best time, best medal and what is unlocked, in a
## slot that is never the player's.

const TEST_SLOT := "orb_run_test_progress"

var _store: ProgressStore


func before_each() -> void:
	ProgressStore.slot_name = TEST_SLOT
	SaveSystem.erase(TEST_SLOT)
	_store = ProgressStore.new()


func after_each() -> void:
	SaveSystem.erase(TEST_SLOT)
	ProgressStore.slot_name = ProgressStore.DEFAULT_SLOT


func test_a_fresh_store_has_only_the_first_sector_open() -> void:
	assert_true(_store.is_unlocked(0))
	assert_false(_store.is_unlocked(1))
	assert_false(_store.is_complete(0))
	assert_eq(_store.best_time_left(0), 0.0)
	assert_eq(_store.medal_for(0), Game.Medal.NONE)
	assert_eq(_store.next_unbeaten(4), 0)
	assert_eq(_store.completed(4), 0)


func test_finishing_a_sector_records_it_and_unlocks_the_next() -> void:
	assert_true(_store.record(0, 22.5, Game.Medal.SILVER))
	assert_true(_store.is_complete(0))
	assert_almost_eq(_store.best_time_left(0), 22.5)
	assert_eq(_store.medal_for(0), Game.Medal.SILVER)
	assert_true(_store.is_unlocked(1))
	assert_false(_store.is_unlocked(2), "one sector at a time")
	assert_eq(_store.next_unbeaten(4), 1)
	assert_eq(_store.completed(4), 1)


func test_a_better_run_replaces_a_worse_one() -> void:
	_store.record(0, 10.0, Game.Medal.BRONZE)
	assert_true(_store.record(0, 31.0, Game.Medal.GOLD))
	assert_almost_eq(_store.best_time_left(0), 31.0)
	assert_eq(_store.medal_for(0), Game.Medal.GOLD)


func test_a_worse_run_changes_nothing() -> void:
	_store.record(0, 31.0, Game.Medal.GOLD)
	assert_false(_store.record(0, 12.0, Game.Medal.BRONZE))
	assert_almost_eq(_store.best_time_left(0), 31.0)
	assert_eq(_store.medal_for(0), Game.Medal.GOLD)


func test_records_survive_a_new_store() -> void:
	_store.record(0, 18.0, Game.Medal.SILVER)
	_store.record(1, 5.5, Game.Medal.BRONZE)
	var again := ProgressStore.new()
	assert_almost_eq(again.best_time_left(0), 18.0)
	assert_eq(again.medal_for(1), Game.Medal.BRONZE)
	assert_true(again.is_unlocked(2))


func test_it_writes_the_test_slot_and_not_the_players() -> void:
	var player_slot_before := SaveSystem.fetch(ProgressStore.DEFAULT_SLOT, {})
	_store.record(0, 18.0, Game.Medal.SILVER)
	assert_true(SaveSystem.has_slot(TEST_SLOT))
	assert_eq(SaveSystem.fetch(ProgressStore.DEFAULT_SLOT, {}), player_slot_before)


func test_when_everything_is_beaten_the_first_sector_comes_round_again() -> void:
	for sector in 3:
		_store.record(sector, 10.0, Game.Medal.BRONZE)
	assert_eq(_store.next_unbeaten(3), 0)
	assert_eq(_store.completed(3), 3)


func test_clear_forgets_everything_and_removes_the_slot() -> void:
	_store.record(0, 18.0, Game.Medal.SILVER)
	_store.clear()
	assert_false(_store.is_complete(0))
	assert_false(SaveSystem.has_slot(TEST_SLOT))


func test_a_malformed_slot_is_treated_as_empty() -> void:
	SaveSystem.store(TEST_SLOT, {"sectors": "not a dictionary"})
	var store := ProgressStore.new()
	assert_false(store.is_complete(0))
	SaveSystem.store(TEST_SLOT, {"sectors": {"0": 7}})
	store.reload()
	assert_false(store.is_complete(0), "an entry that is not a record is skipped")
