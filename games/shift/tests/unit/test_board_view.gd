extends GodotGoTest
## The view on its own: sprites where the puzzle says, a move animated and
## then settled, fixtures that follow the position, and no physics anywhere.

const R := Puzzle.RIGHT
const L := Puzzle.LEFT
const SOUND_NAMES: Array[StringName] = [
	&"step", &"push", &"slide", &"bump", &"fall", &"home", &"gate", &"warp"
]

var _view: BoardView
var _bank: SoundBank


func before_each() -> void:
	_view = BoardView.new()
	add_node(_view)
	_bank = SoundBank.new()
	_bank.min_interval = 0.0
	_view.add_child(_bank)
	for sound in SOUND_NAMES:
		_bank.add(sound, AudioStreamWAV.new())
	_view.sounds = _bank


func after_each() -> void:
	await free_node(_view)


func board(picture: String) -> Puzzle:
	var puzzle := LevelBuilder.parse_text(picture)
	_view.show_puzzle(puzzle)
	return puzzle


## Makes a move on the puzzle and plays it, the way [Level] does.
func make(puzzle: Puzzle, direction: Vector2i) -> void:
	assert_true(puzzle.move(direction), "the move was refused")
	_view.play_move(puzzle.last_report)


func settle() -> void:
	for i in 240:
		if not _view.is_busy():
			return
		await tree.process_frame
	fail("the board never settled")


func test_it_draws_the_mover_and_every_crate_where_the_puzzle_has_them() -> void:
	var puzzle := board("######\n#@$a.#\n#.b.c#\n######")
	assert_eq(_view.mover_cell(), puzzle.player)
	assert_eq(_view.crate_cells(), puzzle.crates())
	assert_eq(_view.crate_colour_shown(Vector2i(2, 1)), 0)
	assert_eq(_view.crate_colour_shown(Vector2i(3, 1)), 1)
	assert_eq(_view.crate_colour_shown(Vector2i(2, 2)), 2)
	assert_eq(_view.crate_colour_shown(Vector2i(4, 2)), 3)
	assert_eq(_view.crate_colour_shown(Vector2i(1, 2)), -1)


func test_cell_arithmetic() -> void:
	board("#####\n#@$*#\n#####")
	_view.cell_size = 32
	assert_eq(_view.cell_to_local(Vector2i(2, 1)), Vector2(64, 32))
	assert_eq(_view.cell_center(Vector2i(2, 1)), Vector2(80, 48))
	assert_eq(_view.local_to_cell(Vector2(95, 33)), Vector2i(2, 1))
	assert_eq(_view.local_to_cell(Vector2(-1, 5)), Vector2i(-1, 0))
	assert_eq(_view.board_size(), Vector2(160, 96))


func test_a_new_level_replaces_the_scenery_instead_of_piling_on() -> void:
	board("#####\n#@$*#\n#####")
	assert_eq(_view.scenery_count(), 15, "twelve walls and three floors")
	board("####\n#@.#\n####")
	await tree.process_frame
	assert_eq(_view.scenery_count(), 12)


func test_walls_buried_in_rock_are_not_drawn() -> void:
	board("   ###\n   #@#\n####$#\n#...*#\n######")
	# Thirty cells; the six in the top-left block touch no open cell.
	assert_eq(_view.scenery_count(), 24)


func test_there_is_not_a_physics_node_in_it() -> void:
	var puzzle := Campaign.load_level(24).puzzle
	_view.show_puzzle(puzzle)
	puzzle.play("DR")
	_view.play_move(puzzle.last_report)
	for node in _descendants(_view):
		assert_false(node is CollisionObject2D, "%s is a physics body" % node.name)
		assert_false(node is CollisionShape2D, "%s is a collision shape" % node.name)
		assert_false(node is TileMapLayer, "%s is a tilemap" % node.name)


func test_a_move_is_animated_and_then_the_board_is_still() -> void:
	var puzzle := board("######\n#@...#\n######")
	var settles := record(_view.settled)
	make(puzzle, R)
	assert_true(_view.is_busy())
	assert_eq(_view.mover_cell(), Vector2i(1, 1), "it starts from where the mover was")
	assert_eq(_view.facing(), R)
	await settle()
	assert_false(_view.is_busy())
	assert_eq(settles.size(), 1)
	assert_eq(_view.mover_cell(), puzzle.player)
	assert_eq(_bank.play_count(&"step"), 1)
	assert_eq(_bank.play_count(&"slide"), 0, "one cell is a step, not a slide")


func test_a_pushed_crate_travels_with_the_move() -> void:
	var puzzle := board("######\n#@$..#\n######")
	make(puzzle, R)
	assert_eq(_view.crate_cells(), [Vector2i(2, 1)] as Array[Vector2i], "not there yet")
	await settle()
	assert_eq(_view.crate_cells(), puzzle.crates())
	assert_eq(_bank.play_count(&"push"), 1)


func test_a_slide_across_ice_says_so() -> void:
	var puzzle := board("########\n#@~~~~.#\n########")
	make(puzzle, R)
	await settle()
	assert_eq(_view.mover_cell(), Vector2i(6, 1))
	assert_eq(_bank.play_count(&"slide"), 1)


func test_a_move_that_arrives_mid_animation_cuts_the_first_short() -> void:
	var puzzle := board("#######\n#@....#\n#######")
	make(puzzle, R)
	make(puzzle, R)
	assert_eq(_view.mover_cell(), Vector2i(2, 1), "the first move was finished at once")
	await settle()
	assert_eq(_view.mover_cell(), Vector2i(3, 1))


func test_sync_snaps_to_the_puzzle_with_no_animation() -> void:
	var puzzle := board("######\n#@$..#\n######")
	make(puzzle, R)
	puzzle.undo()
	_view.sync()
	assert_false(_view.is_busy())
	assert_eq(_view.mover_cell(), Vector2i(1, 1))
	assert_eq(_view.crate_cells(), [Vector2i(2, 1)] as Array[Vector2i])


func test_finish_jumps_a_running_animation_to_its_end() -> void:
	var puzzle := board("######\n#@$..#\n######")
	make(puzzle, R)
	_view.finish()
	assert_false(_view.is_busy())
	assert_eq(_view.mover_cell(), puzzle.player)
	assert_eq(_view.crate_cells(), puzzle.crates())


func test_a_crate_falls_into_a_pit_and_the_pit_shows_filled() -> void:
	var puzzle := board("######\n#@$o.#\n######")
	assert_eq(_view.fixture_frame(Vector2i(3, 1)), 0, "open")
	make(puzzle, R)
	await settle()
	assert_true(_view.crate_cells().is_empty(), "the crate is gone")
	assert_eq(_view.fixture_frame(Vector2i(3, 1)), 1, "filled")
	assert_eq(_bank.play_count(&"fall"), 1)
	assert_true(_view.shake.trauma > 0.0, "it lands with a thump")
	puzzle.undo()
	_view.sync()
	assert_eq(_view.fixture_frame(Vector2i(3, 1)), 0, "and undo opens it again")
	assert_eq(_view.crate_cells(), [Vector2i(2, 1)] as Array[Vector2i])


func test_plates_and_gates_show_the_position() -> void:
	var puzzle := board("########\n#@$x...#\n#.X.Y..#\n########")
	var plate := Vector2i(3, 1)
	var gate := Vector2i(2, 2)
	assert_eq(_view.fixture_frame(plate), 0, "up")
	assert_eq(_view.fixture_frame(gate), 0, "closed")
	assert_eq(_view.fixture_frame(Vector2i(4, 2)), 2, "the Y gate has its own frames")
	make(puzzle, R)
	await settle()
	assert_eq(_view.fixture_frame(plate), 1, "pressed")
	assert_eq(_view.fixture_frame(gate), 1, "open")
	assert_eq(_view.fixture_frame(Vector2i(4, 2)), 2, "the other colour did not move")
	assert_eq(_bank.play_count(&"gate"), 1)
	make(puzzle, R)
	await settle()
	assert_eq(_view.fixture_frame(gate), 1, "the mover is on the plate now")
	assert_eq(_bank.play_count(&"gate"), 1)
	make(puzzle, R)
	await settle()
	assert_eq(_view.fixture_frame(plate), 0, "nothing is on it any more")
	assert_eq(_view.fixture_frame(gate), 0, "so the gate has shut")
	assert_eq(_bank.play_count(&"gate"), 2)


func test_a_crate_at_home_wears_its_corners() -> void:
	var puzzle := board("#######\n#@$*..#\n#######")
	assert_false(_view.shows_home(Vector2i(2, 1)))
	make(puzzle, R)
	await settle()
	assert_true(_view.shows_home(Vector2i(3, 1)))
	assert_eq(_bank.play_count(&"home"), 1)
	make(puzzle, R)
	await settle()
	assert_false(_view.shows_home(Vector2i(4, 1)), "pushed off again")
	assert_eq(_bank.play_count(&"home"), 1)


func test_the_wrong_colour_on_a_mark_is_not_shown_as_home() -> void:
	var puzzle := board("######\n#@bA.#\n######")
	make(puzzle, R)
	await settle()
	assert_false(_view.shows_home(Vector2i(3, 1)))
	assert_eq(_bank.play_count(&"home"), 0)


func test_the_mover_comes_out_of_the_far_pad() -> void:
	var puzzle := board("#########\n#@1.#.1.#\n#########")
	make(puzzle, R)
	await settle()
	assert_eq(_view.mover_cell(), Vector2i(6, 1))
	assert_eq(_bank.play_count(&"warp"), 1)


func test_a_refused_move_nudges_the_mover_and_changes_nothing() -> void:
	var puzzle := board("####\n#@.#\n####")
	assert_false(puzzle.move(L))
	_view.bump(L)
	assert_eq(_view.facing(), L, "it at least turns to face the wall")
	assert_eq(_bank.play_count(&"bump"), 1)
	await tree.create_timer(0.2).timeout
	assert_eq(_view.mover_cell(), Vector2i(1, 1))
	assert_false(_view.is_busy(), "a nudge does not lock the board")


func test_the_hint_arrow_points_and_clears() -> void:
	board("####\n#@.#\n####")
	assert_eq(_view.hint_direction(), Vector2i.ZERO)
	_view.show_hint(R)
	assert_eq(_view.hint_direction(), R)
	_view.show_hint(Vector2i(1, 1))
	assert_eq(_view.hint_direction(), R, "a direction that is not a move is ignored")
	_view.clear_hint()
	assert_eq(_view.hint_direction(), Vector2i.ZERO)


func test_a_new_level_clears_the_last_ones_hint() -> void:
	board("####\n#@.#\n####")
	_view.show_hint(R)
	board("####\n#.@#\n####")
	assert_eq(_view.hint_direction(), Vector2i.ZERO)


func test_celebrating_bursts_on_every_target_and_shakes_once() -> void:
	board("######\n#@+.+#\n######")
	var before := _count_particles()
	_view.celebrate()
	assert_eq(_count_particles() - before, 2)
	assert_almost_eq(_view.shake.trauma, 0.4)


func test_the_shake_moves_the_board_around_its_resting_place_and_dies_away() -> void:
	board("####\n#@.#\n####")
	_view.rest_position = Vector2(300, 200)
	_view.shake.add(1.0)
	await tree.process_frame
	await tree.process_frame
	assert_true(_view.position.distance_to(Vector2(300, 200)) <= 20.0)
	_view.shake.stop()
	await tree.process_frame
	assert_eq(_view.position, Vector2(300, 200), "exactly back where it belongs")


func test_the_view_works_with_no_sound_bank() -> void:
	_view.sounds = null
	var puzzle := board("######\n#@$o.#\n######")
	make(puzzle, R)
	await settle()
	assert_eq(_view.fixture_frame(Vector2i(3, 1)), 1)


func _count_particles() -> int:
	var count := 0
	for node in _descendants(_view):
		if node is CPUParticles2D:
			count += 1
	return count


func _descendants(root: Node) -> Array[Node]:
	var found: Array[Node] = []
	for child in root.get_children():
		found.append(child)
		found.append_array(_descendants(child))
	return found
