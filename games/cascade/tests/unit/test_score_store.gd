extends GodotGoTest
## Saved progress: per-level bests and stars, what unlocks, and the Surge
## table. Every test uses its own slot and erases it; the player's is never
## touched.

const TEST_SLOT := "cascade-test-progress"

var _store: ScoreStore


func before_each() -> void:
	SaveSystem.erase(TEST_SLOT)
	_store = ScoreStore.new(TEST_SLOT)


func after_each() -> void:
	SaveSystem.erase(TEST_SLOT)


func test_the_game_and_the_tests_use_different_slots() -> void:
	assert_ne(TEST_SLOT, ScoreStore.SLOT)
	assert_eq(ScoreStore.new().slot, ScoreStore.SLOT)


func test_a_fresh_store_has_nothing_in_it() -> void:
	assert_false(_store.has_record("first_drop"))
	assert_eq(_store.best_score("first_drop"), 0)
	assert_eq(_store.stars("first_drop"), 0)
	assert_eq(_store.total_stars(), 0)
	assert_eq(_store.played_count(), 0)
	assert_eq(_store.surge_best(), 0)
	assert_eq(_store.surge_scores().size(), 0)


func test_the_first_win_is_a_best_and_a_worse_one_does_not_replace_it() -> void:
	assert_true(_store.record_level("first_drop", 520, 2, 1))
	assert_false(_store.record_level("first_drop", 400, 1, 3))
	assert_eq(_store.best_score("first_drop"), 520)
	assert_eq(_store.stars("first_drop"), 2)
	assert_eq(_store.best_chain("first_drop"), 3, "each figure keeps its own best")
	assert_true(_store.record_level("first_drop", 900, 3, 2))
	assert_eq(_store.best_score("first_drop"), 900)
	assert_eq(_store.stars("first_drop"), 3)
	assert_eq(_store.best_chain("first_drop"), 3)


func test_a_lost_round_is_on_record_but_earns_and_overwrites_nothing() -> void:
	assert_true(_store.record_level("quarry", 800, 0, 2), "the first ending is always news")
	assert_true(_store.has_record("quarry"))
	assert_eq(_store.best_score("quarry"), 0, "a lost round's score is not a result")
	assert_eq(_store.stars("quarry"), 0)
	_store.record_level("quarry", 300, 1, 1)
	assert_false(_store.record_level("quarry", 5000, 0, 1))
	assert_eq(_store.best_score("quarry"), 300)
	assert_eq(_store.stars("quarry"), 1)


func test_stars_are_capped_at_three() -> void:
	_store.record_level("first_drop", 10, 9, 1)
	assert_eq(_store.stars("first_drop"), 3)


func test_progress_survives_a_reload() -> void:
	_store.record_level("first_drop", 520, 2, 4)
	_store.record_surge(4200, 31, 5, 777)
	var reloaded := ScoreStore.new(TEST_SLOT)
	assert_eq(reloaded.best_score("first_drop"), 520)
	assert_eq(reloaded.stars("first_drop"), 2)
	assert_eq(reloaded.best_chain("first_drop"), 4)
	assert_eq(reloaded.surge_best(), 4200)
	assert_eq(reloaded.surge_scores()[0][ScoreStore.KEY_SEED], 777)


func test_a_level_unlocks_when_the_one_before_has_a_star() -> void:
	assert_true(_store.is_unlocked(1), "the first is always open")
	assert_false(_store.is_unlocked(2))
	_store.record_level(LevelBuilder.level_id(1), 100, 0, 1)
	assert_false(_store.is_unlocked(2), "losing it does not open the next")
	_store.record_level(LevelBuilder.level_id(1), 100, 1, 1)
	assert_true(_store.is_unlocked(2))
	assert_false(_store.is_unlocked(3))
	assert_false(_store.is_unlocked(LevelBuilder.level_count() + 1), "there is no such level")


func test_a_level_with_a_star_of_its_own_is_never_locked() -> void:
	_store.record_level(LevelBuilder.level_id(4), 100, 2, 1)
	assert_true(_store.is_unlocked(4), "it has been beaten, so it can be replayed")
	assert_true(_store.is_unlocked(5))
	assert_false(_store.is_unlocked(3))


func test_journey_resumes_at_the_first_level_without_a_star() -> void:
	assert_eq(_store.next_unbeaten(), 1)
	_store.record_level(LevelBuilder.level_id(1), 100, 2, 1)
	_store.record_level(LevelBuilder.level_id(2), 100, 1, 1)
	assert_eq(_store.next_unbeaten(), 3)
	for number in range(1, LevelBuilder.level_count() + 1):
		_store.record_level(LevelBuilder.level_id(number), 100, 1, 1)
	assert_eq(_store.next_unbeaten(), LevelBuilder.level_count())
	assert_eq(_store.total_stars(), LevelBuilder.level_count() + 1)


func test_the_surge_table_is_best_first_and_says_where_a_run_placed() -> void:
	assert_eq(_store.record_surge(1000, 10, 2, 1), 1)
	assert_eq(_store.record_surge(3000, 30, 4, 2), 1)
	assert_eq(_store.record_surge(2000, 20, 3, 3), 2)
	var table := _store.surge_scores()
	assert_eq(table.size(), 3)
	assert_eq(table[0][ScoreStore.KEY_SCORE], 3000)
	assert_eq(table[1][ScoreStore.KEY_SCORE], 2000)
	assert_eq(table[2][ScoreStore.KEY_ROWS], 10)
	assert_eq(_store.surge_best(), 3000)


func test_the_surge_table_keeps_only_the_top_runs() -> void:
	for i in ScoreStore.SURGE_ENTRIES:
		_store.record_surge(1000 + i * 100, 10, 1, i)
	assert_eq(_store.record_surge(50, 1, 1, 99), 0, "too low for the table")
	assert_eq(_store.surge_scores().size(), ScoreStore.SURGE_ENTRIES)
	assert_eq(_store.record_surge(9999, 50, 6, 100), 1)
	assert_eq(_store.surge_scores().size(), ScoreStore.SURGE_ENTRIES)
	assert_eq(_store.surge_scores()[ScoreStore.SURGE_ENTRIES - 1][ScoreStore.KEY_SCORE], 1100)


func test_the_table_handed_out_is_a_copy() -> void:
	_store.record_surge(1000, 10, 2, 1)
	_store.surge_scores()[0][ScoreStore.KEY_SCORE] = 5
	assert_eq(_store.surge_best(), 1000)


func test_garbage_in_the_slot_is_read_as_no_progress() -> void:
	SaveSystem.store(TEST_SLOT, {"levels": "nonsense", "surge": {"not": "a list"}})
	var reloaded := ScoreStore.new(TEST_SLOT)
	assert_eq(reloaded.played_count(), 0)
	assert_eq(reloaded.surge_scores().size(), 0)
	SaveSystem.store(TEST_SLOT, {"levels": {"a": 5, "b": {"stars": 99, "best_score": -4}}})
	reloaded = ScoreStore.new(TEST_SLOT)
	assert_false(reloaded.has_record("a"))
	assert_eq(reloaded.stars("b"), 3, "clamped")
	assert_eq(reloaded.best_score("b"), 0, "clamped")


func test_erasing_forgets_everything_on_disk_and_in_memory() -> void:
	_store.record_level("first_drop", 520, 2, 1)
	_store.record_surge(1000, 10, 2, 1)
	assert_eq(_store.erase_scores(), OK)
	assert_eq(_store.played_count(), 0)
	assert_eq(_store.surge_best(), 0)
	assert_false(SaveSystem.has_slot(TEST_SLOT))
