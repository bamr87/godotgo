extends GodotGoTest
## The best-runs table. Every test uses its own slot, never the player's.

const SLOT := "swarm_test_score_store"

var _store: ScoreStore


func before_each() -> void:
	SaveSystem.erase(SLOT)
	_store = ScoreStore.new(SLOT)


func after_each() -> void:
	SaveSystem.erase(SLOT)


func test_the_game_and_the_tests_use_different_slots() -> void:
	assert_ne(SLOT, ScoreStore.DEFAULT_SLOT)
	assert_eq(ScoreStore.new().slot, ScoreStore.DEFAULT_SLOT)


func test_an_empty_table_has_no_runs_and_no_best() -> void:
	assert_eq(_store.top().size(), 0)
	assert_eq(_store.best_score(), 0)


func test_the_first_run_is_the_best_run() -> void:
	assert_eq(_store.submit(_run(500, 3)), 1)
	assert_eq(_store.best_score(), 500)
	assert_eq(_store.top().size(), 1)


func test_runs_are_kept_best_first_and_a_run_is_told_its_place() -> void:
	assert_eq(_store.submit(_run(500, 3)), 1)
	assert_eq(_store.submit(_run(900, 5)), 1)
	assert_eq(_store.submit(_run(700, 4)), 2)
	assert_eq(_store.submit(_run(100, 1)), 4)
	var scores: Array = []
	for entry in _store.top():
		scores.append(entry["score"])
	assert_eq(scores, [900, 700, 500, 100])


func test_only_the_best_five_are_kept() -> void:
	for score in [100, 200, 300, 400, 500, 600, 700]:
		_store.submit(_run(score, 1))
	var runs := _store.top()
	assert_eq(runs.size(), ScoreStore.MAX_ENTRIES)
	assert_eq(runs[0]["score"], 700)
	assert_eq(runs[4]["score"], 300)


func test_a_run_that_does_not_place_is_not_written() -> void:
	for score in [500, 600, 700, 800, 900]:
		_store.submit(_run(score, 1))
	assert_eq(_store.submit(_run(10, 1)), 0)
	assert_eq(_store.top().size(), 5)
	assert_eq(_store.top()[4]["score"], 500)


func test_between_equal_scores_the_run_that_got_further_wins() -> void:
	_store.submit(_run(400, 2))
	assert_eq(_store.submit(_run(400, 6)), 1)
	assert_eq(_store.top()[0]["wave"], 6)
	assert_eq(_store.submit(_run(400, 2)), 3, "an equal run goes below the ones already there")


func test_a_table_survives_being_reopened() -> void:
	_store.submit(_run(1234, 7))
	var reopened := ScoreStore.new(SLOT)
	assert_eq(reopened.best_score(), 1234)
	assert_eq(reopened.top()[0]["wave"], 7)
	assert_eq(reopened.top()[0]["won"], false)
	assert_eq(reopened.top()[0]["seconds"], 30, "a saved row keeps how long the run took")
	assert_eq(reopened.top()[0]["kills"], 28)


func test_a_summary_becomes_a_row_with_defaults_for_what_is_missing() -> void:
	var entry := ScoreStore.entry_from({"score": 42.0, "elapsed": 61.9, "won": true})
	assert_eq(entry["score"], 42)
	assert_eq(entry["seconds"], 61)
	assert_eq(entry["won"], true)
	assert_eq(entry["wave"], 0)
	assert_eq(entry["level"], 1)
	assert_eq(entry["kills"], 0)


func test_damaged_rows_are_dropped_rather_than_trusted() -> void:
	SaveSystem.store(SLOT, {"runs": [{"score": 300, "wave": 2}, "nonsense", 7, {"score": 900}]})
	var runs := _store.top()
	assert_eq(runs.size(), 2)
	assert_eq(runs[0]["score"], 900)
	assert_eq(runs[1]["score"], 300)


func test_a_table_that_is_not_a_list_reads_as_empty() -> void:
	SaveSystem.store(SLOT, {"runs": "nonsense"})
	assert_eq(_store.top().size(), 0)
	assert_eq(_store.submit(_run(5, 1)), 1, "and can be written over")


func test_clear_forgets_everything() -> void:
	_store.submit(_run(500, 3))
	_store.clear()
	assert_eq(_store.top().size(), 0)
	assert_false(SaveSystem.has_slot(SLOT))


func _run(score: int, wave: int) -> Dictionary:
	return {"score": score, "wave": wave, "level": wave, "kills": wave * 4, "elapsed": 30.0}
