extends GodotGoTest
## The view against the real main scene's board node: pooled tiles reused
## across boards, a chain played back state by state, input locked until it
## lands, and the picture agreeing with the rules at the end of every animation.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const TEST_SLOT := "cascade-test-view"

var _level: Level
var _view: BoardView


func before_each() -> void:
	Game.reset()
	SaveSystem.erase(TEST_SLOT)
	_level = MAIN_SCENE.instantiate() as Level
	_level.open_on_title = false
	_level.hint_delay = 0.0
	_level.score_store = ScoreStore.new(TEST_SLOT)
	add_node(_level)
	_view = _level.board_view
	await tree.process_frame


func after_each() -> void:
	await free_node(_level)
	SaveSystem.erase(TEST_SLOT)
	Game.reset()


func test_it_draws_one_tile_per_filled_cell() -> void:
	var board := _show("aab#\nA1v*")
	assert_eq(_view.tile_count(), 8)
	assert_true(_view.matches_board())
	assert_eq(_view.tile_at(Vector2i(0, 0)).value, 0)
	assert_eq(_view.tile_at(Vector2i(3, 0)).value, Board.STONE)
	assert_eq(_view.tile_at(Vector2i(3, 1)).value, Board.PRISM)
	assert_not_null(_view.tile_at(Vector2i(0, 1)).texture, "an iced tile has art")
	assert_eq(_view.board_size(), Vector2(board.size) * float(_view.cell_size))


func test_cells_and_points_convert_both_ways() -> void:
	_show("aab\naab")
	var centre := _view.cell_to_local(Vector2i(2, 1))
	assert_eq(_view.local_to_cell(centre), Vector2i(2, 1))
	assert_eq(_view.local_to_cell(Vector2(-1.0, 5.0)), Vector2i(-1, 0), "off the board stays off")


func test_every_tile_is_drawn_as_a_whole_multiple_of_its_texture() -> void:
	_show("aab\naab")
	var tile := _view.tile_at(Vector2i(0, 0))
	var scale := tile.base_scale.x
	assert_almost_eq(scale, roundf(scale), 0.0001, "scale %f would smear the pixels" % scale)


func test_the_pool_is_reused_across_every_level() -> void:
	# Level 1 is already drawn; the largest board decides how many tiles exist.
	var most := 0
	for number in range(1, LevelBuilder.level_count() + 1):
		most = maxi(most, LevelBuilder.load_level(number).remaining())
	_level.load_level(LevelBuilder.level_count())
	var created := _view.pool.created()
	for number in range(1, LevelBuilder.level_count() + 1):
		_level.load_level(number)
		assert_eq(_view.tile_count(), _level.board.remaining(), LevelBuilder.level_id(number))
		assert_true(_view.matches_board(), LevelBuilder.level_id(number))
	assert_eq(_view.pool.created(), created, "redressing boards must not allocate")
	assert_true(created >= most)
	assert_eq(_view.pool.in_use(), _view.tile_count(), "nothing leaked out of the pool")


func test_the_pool_has_no_cap() -> void:
	assert_eq(_view.pool.max_size, 0, "a cap would leave real tiles undrawn")


func test_a_pop_plays_as_popping_then_falling_then_idle() -> void:
	var board := _show("ab\nab\naa")
	var states := record(_view.state_machine.transitioned)
	var finished := record(_view.animation_finished)
	board.pop(Vector2i(0, 0))
	assert_eq(_view.state_machine.current, BoardView.STATE_POPPING)
	assert_false(_view.is_idle())
	await _until_idle()
	assert_eq(_names(states), ["popping", "falling", "idle"])
	assert_eq(finished.size(), 1)
	assert_true(_view.matches_board())
	assert_eq(_view.resyncs, 0)


func test_a_chain_plays_every_link_in_order_before_anything_falls() -> void:
	var board := _show("bcbcbcb\na1wcbc*\nbcbcbcb")
	var states := record(_view.state_machine.transitioned)
	var links := record(_view.link_started)
	board.pop(Vector2i(0, 1))
	await _until_idle()
	assert_eq(links.size(), 4)
	var kinds: Array[StringName] = []
	for entry: Array in links:
		assert_eq(entry[0], kinds.size(), "links are announced in order")
		kinds.append((entry[1] as PopResult.Link).kind)
	assert_eq(
		kinds,
		(
			[PopResult.LINK_GROUP, PopResult.LINK_BOMB, PopResult.LINK_LINE, PopResult.LINK_PRISM]
			as Array[StringName]
		)
	)
	assert_eq(_names(states), ["popping", "blasting", "falling", "idle"])
	assert_true(_view.matches_board())
	assert_eq(_view.resyncs, 0)


func test_a_special_set_off_by_hand_starts_in_the_popping_state_too() -> void:
	var board := _show("bcb\nc1c\nbcb")
	var links := record(_view.link_started)
	board.pop(Vector2i(1, 1))
	assert_eq(_view.state_machine.current, BoardView.STATE_POPPING)
	await _until_idle()
	assert_eq(links.size(), 1)
	assert_eq(_view.tile_count(), 0)
	assert_true(_view.matches_board())


func test_the_special_a_big_group_leaves_appears_and_lands() -> void:
	var board := _show("ab\nab\nab\nab\nab")
	var made := record(_view.special_created)
	board.pop(Vector2i(0, 0))
	await _until_idle()
	assert_eq(made.size(), 1)
	assert_eq(made[0][0], Vector2i(0, 0), "announced where it appeared")
	assert_eq(made[0][1], Board.make(Board.Kind.BOMB, 0))
	var bomb := _view.tile_at(Vector2i(0, 4))
	assert_not_null(bomb, "and it fell to the floor with the rules")
	assert_eq(bomb.value, Board.make(Board.Kind.BOMB, 0))
	assert_almost_eq(bomb.scale.x, bomb.base_scale.x, 0.0001, "fully arrived")
	assert_eq(bomb.position, _view.cell_to_local(Vector2i(0, 4)))
	assert_true(_view.matches_board())
	assert_eq(_view.resyncs, 0)


func test_cracked_ice_becomes_a_plain_tile_on_screen() -> void:
	var board := _show("Aaa\nbcb")
	board.pop(Vector2i(1, 0))
	await _until_idle()
	var freed := _view.tile_at(Vector2i(0, 0))
	assert_eq(freed.value, 0)
	assert_eq(freed.texture, TileArt.texture_for(0))
	assert_true(_view.matches_board())
	assert_eq(_view.resyncs, 0)


func test_broken_stones_leave_with_the_link_that_broke_them() -> void:
	var board := _show("#aa\nbcb")
	board.pop(Vector2i(1, 0))
	await _until_idle()
	assert_null(_view.tile_at(Vector2i(0, 0)))
	assert_eq(_view.tile_count(), 3)
	assert_eq(_view.resyncs, 0)


func test_tiles_land_exactly_on_their_cells() -> void:
	var board := _show("ab\ncb\nca\naa")
	var landed := record(_view.landed)
	board.pop(Vector2i(0, 3))
	await _until_idle()
	assert_eq(landed.size(), 1)
	for cell: Vector2i in [Vector2i(0, 2), Vector2i(0, 3), Vector2i(1, 2), Vector2i(1, 3)]:
		assert_eq(_view.tile_at(cell).position, _view.cell_to_local(cell), str(cell))


func test_finish_animation_jumps_to_the_settled_board() -> void:
	var board := _show("bcbcbcb\na1wcbc*\nbcbcbcb")
	var finished := record(_view.animation_finished)
	board.pop(Vector2i(0, 1))
	_view.finish_animation()
	assert_true(_view.is_idle())
	assert_eq(finished.size(), 1)
	assert_true(_view.matches_board())
	assert_eq(_view.tile_count(), board.remaining())
	_view.finish_animation()
	assert_eq(finished.size(), 1, "finishing an idle view announces nothing")


func test_a_pop_that_lands_on_a_busy_view_leaves_the_true_board_drawn() -> void:
	# Something drove the board past the input lock. The picture must end up
	# right, whatever it skipped.
	var board := _show("aabb\naabb\nccdd")
	assert_not_null(board.pop(Vector2i(0, 0)))
	assert_false(_view.is_idle())
	assert_not_null(board.pop(Vector2i(2, 0)))
	assert_true(_view.is_idle())
	assert_true(_view.matches_board())
	assert_eq(_view.tile_count(), 4)


func test_with_the_times_at_zero_a_pop_lands_within_a_few_frames() -> void:
	var board := _show("aab\naab")
	_view.pop_time = 0.0
	_view.blast_time = 0.0
	_view.fall_time = 0.0
	board.pop(Vector2i(0, 0))
	for i in 4:
		await tree.process_frame
	assert_true(_view.is_idle())
	assert_true(_view.matches_board())


func test_a_surge_row_slides_in_and_everything_moves_up() -> void:
	var board := _show("...\n...\nabc")
	var states := record(_view.state_machine.transitioned)
	var old := _view.tile_at(Vector2i(0, 2))
	board.push_row(PackedInt32Array([2, 1, 0]))
	assert_eq(_view.state_machine.current, BoardView.STATE_RISING)
	await _until_idle()
	assert_eq(_names(states), ["rising", "idle"])
	assert_eq(_view.tile_at(Vector2i(0, 1)), old, "the same node, one cell up")
	assert_eq(old.position, _view.cell_to_local(Vector2i(0, 1)))
	assert_eq(_view.tile_at(Vector2i(0, 2)).value, 2)
	assert_eq(_view.tile_count(), 6)
	assert_true(_view.matches_board())
	assert_eq(_view.resyncs, 0)


func test_a_preview_lights_the_group_and_tints_what_the_chain_would_take() -> void:
	var board := _show("ccbcb\na1bcb")
	_view.show_preview(board.preview(Vector2i(0, 1)))
	assert_eq(_view.mark_at(Vector2i(0, 1)), Tile.Mark.GROUP)
	assert_eq(_view.mark_at(Vector2i(1, 1)), Tile.Mark.GROUP)
	assert_eq(_view.mark_at(Vector2i(0, 0)), Tile.Mark.BLAST)
	assert_eq(_view.mark_at(Vector2i(2, 1)), Tile.Mark.BLAST)
	assert_eq(_view.mark_at(Vector2i(3, 0)), Tile.Mark.NONE)
	assert_eq(LevelBuilder.to_text(board), "ccbcb\na1bcb", "previewing changed nothing")
	_view.show_preview(null)
	assert_eq(_view.mark_at(Vector2i(0, 1)), Tile.Mark.NONE)


func test_a_lone_special_previews_as_itself_plus_its_blast() -> void:
	var board := _show("bcb\nc1c\nbcb")
	_view.show_preview(board.preview(Vector2i(1, 1)))
	assert_eq(_view.mark_at(Vector2i(1, 1)), Tile.Mark.GROUP)
	assert_eq(_view.mark_at(Vector2i(0, 0)), Tile.Mark.BLAST)


func test_marks_are_refused_while_tiles_are_moving() -> void:
	var board := _show("aabb\naabb")
	board.pop(Vector2i(0, 0))
	_view.show_preview(board.preview(Vector2i(0, 0)))
	assert_eq(_view.mark_at(Vector2i(2, 0)), Tile.Mark.NONE)
	_view.show_hint(board.group_at(Vector2i(0, 0)))
	assert_eq(_view.mark_at(Vector2i(2, 0)), Tile.Mark.NONE)
	_view.finish_animation()


func test_the_hint_pulses_and_clears_back_to_rest() -> void:
	var board := _show("aabb\naabb")
	_view.show_hint(board.group_at(Vector2i(0, 0)))
	var tile := _view.tile_at(Vector2i(0, 0))
	assert_eq(tile.mark, Tile.Mark.HINT)
	for i in 6:
		await tree.process_frame
	_view.clear_marks()
	assert_eq(tile.mark, Tile.Mark.NONE)
	assert_eq(tile.modulate, Color.WHITE)
	assert_eq(tile.scale, tile.base_scale)


func test_the_cursor_sits_on_its_cell_and_hides_off_the_board() -> void:
	_show("aab\naab")
	var cursor := _view.get_node(^"Cursor") as Sprite2D
	_view.set_cursor(Vector2i(2, 1), true)
	assert_true(cursor.visible)
	assert_eq(cursor.position, _view.cell_to_local(Vector2i(2, 1)))
	_view.set_cursor(Vector2i(9, 9), true)
	assert_false(cursor.visible)
	_view.set_cursor(Vector2i(0, 0), false)
	assert_false(cursor.visible)


func test_a_released_tile_keeps_nothing_of_the_board_it_was_on() -> void:
	var board := _show("aab\naab")
	var tile := _view.tile_at(Vector2i(0, 0))
	_view.show_preview(board.preview(Vector2i(0, 0)))
	board.pop(Vector2i(0, 0))
	_view.finish_animation()
	_show("...\n...")
	assert_eq(tile.value, Board.EMPTY)
	assert_eq(tile.mark, Tile.Mark.NONE)
	assert_null(tile.texture)
	assert_false(tile.visible)
	assert_null(tile.get_parent(), "back in the pool, out of the tree")


func test_every_cell_value_has_art_and_a_colour() -> void:
	for colour in Board.MAX_COLOURS:
		for kind: int in [Board.Kind.TILE, Board.Kind.BOMB, Board.Kind.LINE, Board.Kind.ICE]:
			var value := Board.make(kind, colour)
			assert_not_null(TileArt.texture_for(value), "kind %d colour %d" % [kind, colour])
	assert_not_null(TileArt.texture_for(Board.STONE))
	assert_not_null(TileArt.texture_for(Board.PRISM))
	assert_null(TileArt.texture_for(Board.EMPTY))
	assert_null(TileArt.texture_for(Board.make(Board.Kind.TILE, 9)), "no art, no crash")
	assert_eq(TileArt.colour_for(2), TileArt.COLOURS[2])
	assert_eq(TileArt.colour_for(Board.STONE), TileArt.STONE_COLOUR)
	assert_eq(TileArt.special_name(Board.Kind.LINE), "LINE")
	assert_eq(TileArt.special_name(Board.Kind.TILE), "")


## Puts an inline board on screen in place of the level the scene opened with.
func _show(text: String) -> Board:
	var board := LevelBuilder.from_text(text)
	_level.board = board
	_view.render(board)
	return board


func _until_idle() -> void:
	for i in 600:
		await tree.process_frame
		if _view.is_idle():
			return
	fail("the view never came to rest")


func _names(transitions: Array) -> Array:
	var names := []
	for entry: Array in transitions:
		names.append(String(entry[1]))
	return names
