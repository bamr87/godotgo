extends GodotGoTest
## The level select on its own: tiles from the campaign, stars and locks from
## the store, a cursor that walks the grid, and choices reported not acted on.

const SLOT := "shift-test-select"

var _select: LevelSelect
var _store: ProgressStore


func before_each() -> void:
	SaveSystem.erase(SLOT)
	_store = ProgressStore.new(SLOT)
	_select = LevelSelect.new()
	add_node(_select)


func after_each() -> void:
	await free_node(_select)
	SaveSystem.erase(SLOT)


func test_it_starts_closed_and_opens_on_the_level_it_is_given() -> void:
	assert_false(_select.is_open())
	_select.open(_store, 6)
	assert_true(_select.is_open())
	assert_eq(_select.cursor, 6)
	_select.open(_store, 99)
	assert_eq(_select.cursor, 24, "clamped to the campaign")


func test_there_is_a_tile_for_every_level() -> void:
	_select.open(_store, 1)
	assert_eq(_tiles().size(), Campaign.level_count())


func test_a_fresh_campaign_has_three_levels_open() -> void:
	_select.open(_store, 1)
	assert_false(_select.is_locked(1))
	assert_false(_select.is_locked(3))
	assert_true(_select.is_locked(4))
	assert_true(_select.is_locked(24))
	assert_eq(_select.stars_text(), "0 / 72 stars")


func test_tiles_show_the_stars_in_the_store() -> void:
	_store.record_completion(Campaign.level_id(1), 7, 3)
	_store.record_completion(Campaign.level_id(2), 40, 1)
	_select.open(_store, 1)
	assert_eq(_select.tile_stars(1), 3)
	assert_eq(_select.tile_stars(2), 1)
	assert_eq(_select.tile_stars(3), 0)
	assert_eq(_select.stars_text(), "4 / 72 stars")
	assert_false(_select.is_locked(5), "two solved, so two more are open")
	assert_true(_select.is_locked(6))


func test_it_is_rebuilt_from_the_store_every_time_it_opens() -> void:
	_select.open(_store, 1)
	_select.close()
	_store.record_completion(Campaign.level_id(1), 7, 3)
	_select.open(_store, 1)
	assert_eq(_select.tile_stars(1), 3)
	assert_eq(_tiles().size(), Campaign.level_count(), "not twice as many tiles")


func test_the_cursor_walks_the_grid_and_stops_at_its_edges() -> void:
	_select.open(_store, 6)
	_select.move_cursor(Puzzle.RIGHT)
	assert_eq(_select.cursor, 7)
	_select.move_cursor(Puzzle.RIGHT)
	_select.move_cursor(Puzzle.RIGHT)
	assert_eq(_select.cursor, 8, "the end of a row is the end")
	_select.move_cursor(Puzzle.DOWN)
	assert_eq(_select.cursor, 12)
	_select.move_cursor(Puzzle.UP)
	_select.move_cursor(Puzzle.UP)
	_select.move_cursor(Puzzle.UP)
	assert_eq(_select.cursor, 4, "the top row is the top")
	for i in 9:
		_select.move_cursor(Puzzle.LEFT)
	assert_eq(_select.cursor, 1)
	for i in 9:
		_select.move_cursor(Puzzle.DOWN)
	assert_eq(_select.cursor, 21, "and the bottom is the bottom")


func test_the_footer_teaches_the_wing_under_the_cursor() -> void:
	_select.open(_store, 1)
	assert_eq(_select.footer_text(), Campaign.wing_lesson(1))
	_select.move_cursor(Puzzle.DOWN)
	assert_true(_select.footer_text().begins_with("Locked"), "level 5 is not open yet")


func test_choosing_an_open_level_reports_it() -> void:
	_select.open(_store, 2)
	var chosen := record(_select.level_chosen)
	assert_true(_select.choose())
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][0], 2)
	assert_true(_select.is_open(), "closing is the caller's decision")


func test_choosing_a_locked_level_is_refused() -> void:
	_select.open(_store, 9)
	var chosen := record(_select.level_chosen)
	assert_false(_select.choose())
	assert_eq(chosen.size(), 0)


func test_backing_out_says_so_once() -> void:
	_select.open(_store, 1)
	var dismissals := record(_select.dismissed)
	_select.dismiss()
	assert_false(_select.is_open())
	assert_eq(dismissals.size(), 1)
	_select.dismiss()
	assert_eq(dismissals.size(), 1, "it is already closed")


func test_close_is_silent() -> void:
	_select.open(_store, 1)
	var dismissals := record(_select.dismissed)
	_select.close()
	assert_false(_select.is_open())
	assert_eq(dismissals.size(), 0)


func test_a_closed_screen_ignores_the_cursor_and_the_choice() -> void:
	_select.open(_store, 2)
	_select.close()
	var chosen := record(_select.level_chosen)
	_select.move_cursor(Puzzle.RIGHT)
	assert_eq(_select.cursor, 2)
	assert_false(_select.choose())
	assert_eq(chosen.size(), 0)


func test_clicking_a_tile_chooses_it() -> void:
	_select.open(_store, 1)
	var chosen := record(_select.level_chosen)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	_tiles()[2].gui_input.emit(click)
	assert_eq(_select.cursor, 3)
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][0], 3)
	_tiles()[10].gui_input.emit(click)
	assert_eq(chosen.size(), 1, "a locked tile takes the cursor but not the choice")
	assert_eq(_select.cursor, 11)


func test_hovering_a_tile_moves_the_cursor_to_it() -> void:
	_select.open(_store, 1)
	_tiles()[1].mouse_entered.emit()
	assert_eq(_select.cursor, 2)


func test_sounds_are_counted_when_a_bank_is_given() -> void:
	var bank := SoundBank.new()
	bank.min_interval = 0.0
	_select.add_child(bank)
	bank.add(&"select", AudioStreamWAV.new())
	bank.add(&"deny", AudioStreamWAV.new())
	_select.sounds = bank
	_select.open(_store, 1)
	_select.move_cursor(Puzzle.RIGHT)
	assert_eq(bank.play_count(&"select"), 1)
	_select.move_cursor(Puzzle.DOWN)
	_select.choose()
	assert_eq(bank.play_count(&"deny"), 1, "level 6 is locked")


func _tiles() -> Array[Panel]:
	var tiles: Array[Panel] = []
	for node in _select.find_children("*", "Panel", true, false):
		tiles.append(node as Panel)
	return tiles
