extends GodotGoTest
## The text format: what each character means, the header, the second picture
## for things standing on special floors, and the trip back to text.


func test_the_basic_symbols() -> void:
	var p := LevelBuilder.parse_text("#####\n#@$*#\n#.+&#\n#####")
	assert_eq(p.size, Vector2i(5, 4))
	assert_true(p.is_wall(Vector2i(0, 0)))
	assert_eq(p.player, Vector2i(1, 1))
	assert_eq(p.crates(), [Vector2i(2, 1), Vector2i(2, 2)] as Array[Vector2i])
	assert_eq(p.targets(), [Vector2i(3, 1), Vector2i(2, 2), Vector2i(3, 2)] as Array[Vector2i])
	assert_eq(p.kind_at(Vector2i(1, 2)), Puzzle.Kind.FLOOR)
	assert_true(p.is_target_satisfied(Vector2i(2, 2)), "+ is a crate already home")


func test_every_floor_symbol_means_what_the_table_says() -> void:
	var p := LevelBuilder.parse_text("~o,*ABC\nxyzXYZ.\n^v<>123\n1.....@")
	var expected := {
		Vector2i(0, 0): [Puzzle.Kind.ICE, 0],
		Vector2i(1, 0): [Puzzle.Kind.PIT, 0],
		Vector2i(2, 0): [Puzzle.Kind.PIT, 0],
		Vector2i(3, 0): [Puzzle.Kind.TARGET, 0],
		Vector2i(4, 0): [Puzzle.Kind.TARGET, 1],
		Vector2i(5, 0): [Puzzle.Kind.TARGET, 2],
		Vector2i(6, 0): [Puzzle.Kind.TARGET, 3],
		Vector2i(0, 1): [Puzzle.Kind.PLATE, 1],
		Vector2i(1, 1): [Puzzle.Kind.PLATE, 2],
		Vector2i(2, 1): [Puzzle.Kind.PLATE, 3],
		Vector2i(3, 1): [Puzzle.Kind.GATE, 1],
		Vector2i(4, 1): [Puzzle.Kind.GATE, 2],
		Vector2i(5, 1): [Puzzle.Kind.GATE, 3],
		Vector2i(6, 1): [Puzzle.Kind.FLOOR, 0],
		Vector2i(0, 2): [Puzzle.Kind.ONE_WAY, 0],
		Vector2i(1, 2): [Puzzle.Kind.ONE_WAY, 1],
		Vector2i(2, 2): [Puzzle.Kind.ONE_WAY, 2],
		Vector2i(3, 2): [Puzzle.Kind.ONE_WAY, 3],
		Vector2i(4, 2): [Puzzle.Kind.TELEPORTER, 1],
		Vector2i(5, 2): [Puzzle.Kind.TELEPORTER, 2],
		Vector2i(6, 2): [Puzzle.Kind.TELEPORTER, 3],
	}
	for cell: Vector2i in expected:
		assert_eq(p.kind_at(cell), expected[cell][0], "kind at %s" % cell)
		assert_eq(p.arg_at(cell), expected[cell][1], "argument at %s" % cell)
	assert_true(p.is_open_pit(Vector2i(1, 0)))
	assert_true(p.is_filled_pit(Vector2i(2, 0)), "a comma is a pit already filled")
	assert_eq(p.teleporter_exit(Vector2i(4, 2)), Vector2i(0, 3), "the two 1s are a pair")
	assert_eq(Puzzle.DIRECTIONS[p.arg_at(Vector2i(3, 2))], Puzzle.RIGHT)


func test_coloured_crates() -> void:
	var p := LevelBuilder.parse_text("@$abc")
	assert_eq(p.crate_colour(Vector2i(1, 0)), 0)
	assert_eq(p.crate_colour(Vector2i(2, 0)), 1)
	assert_eq(p.crate_colour(Vector2i(3, 0)), 2)
	assert_eq(p.crate_colour(Vector2i(4, 0)), 3)
	assert_eq(p.crate_colour(Vector2i(0, 0)), -1)


func test_anything_unknown_is_solid() -> void:
	var p := LevelBuilder.parse_text(" ###\n #@#?\n ###")
	assert_true(p.is_wall(Vector2i(0, 0)), "a space")
	assert_true(p.is_wall(Vector2i(4, 1)), "a question mark")
	assert_true(p.is_wall(Vector2i(4, 2)), "the padding of a short row")
	assert_eq(p.size, Vector2i(5, 3))


func test_only_the_first_mover_counts() -> void:
	var p := LevelBuilder.parse_text("#@.@#")
	assert_eq(p.player, Vector2i(1, 0))
	assert_false(p.has_crate(Vector2i(3, 0)))
	assert_false(p.is_wall(Vector2i(3, 0)), "the second is just floor")


func test_the_header_gives_title_par_and_solution() -> void:
	var text := "title: Two Words\npar: 12\nsolution: rrul\n\n#####\n#@$*#\n#####\n"
	var spec := LevelBuilder.read(text)
	assert_eq(spec.title, "Two Words")
	assert_eq(spec.par, 12)
	assert_eq(spec.solution, "RRUL", "stored upper case whatever the file says")
	assert_eq(spec.puzzle.size, Vector2i(5, 3))
	assert_true(spec.puzzle.is_valid())


func test_a_file_with_no_header_is_just_a_board() -> void:
	var spec := LevelBuilder.read("#####\n#@$*#\n#####")
	assert_eq(spec.title, "")
	assert_eq(spec.par, 0)
	assert_eq(spec.puzzle.size, Vector2i(5, 3))


func test_the_under_picture_puts_things_on_special_floors() -> void:
	var text := "#######\n#@$a..#\n#######\n\nunder:\n#######\n#x~o..#\n#######"
	var p := LevelBuilder.parse_text(text)
	assert_eq(p.kind_at(Vector2i(1, 1)), Puzzle.Kind.PLATE, "under the mover")
	assert_eq(p.kind_at(Vector2i(2, 1)), Puzzle.Kind.ICE, "under the plain crate")
	assert_eq(p.kind_at(Vector2i(3, 1)), Puzzle.Kind.PIT, "under the coloured crate")
	assert_true(p.is_plate_pressed(Vector2i(1, 1)))
	assert_eq(p.crate_colour(Vector2i(3, 1)), 1)


func test_the_under_picture_is_only_read_beneath_things() -> void:
	var p := LevelBuilder.parse_text("#####\n#@.$#\n#####\n\nunder:\n#####\n#.~x#\n#####")
	assert_eq(p.kind_at(Vector2i(2, 1)), Puzzle.Kind.FLOOR, "nothing stands there")
	assert_eq(p.kind_at(Vector2i(3, 1)), Puzzle.Kind.PLATE)


func test_to_text_draws_what_is_on_top() -> void:
	var text := "#######\n#@$a..#\n#######\n\nunder:\n#######\n#x~o..#\n#######"
	assert_eq(LevelBuilder.to_text(LevelBuilder.parse_text(text)), "#######\n#@$a..#\n#######")


func test_to_level_text_adds_the_under_picture_only_when_it_is_needed() -> void:
	var plain := "#####\n#.$*#\n#.+&#\n#####"
	assert_eq(LevelBuilder.to_level_text(LevelBuilder.parse_text(plain)), plain)
	var hidden := LevelBuilder.to_level_text(
		LevelBuilder.parse_text("####\n#@$#\n####\n\nunder:\n....\n..~.\n....")
	)
	assert_true(hidden.contains(LevelBuilder.UNDER_MARKER))
	assert_true(hidden.contains("~"))


func test_a_board_survives_the_round_trip_in_any_position() -> void:
	var text := "#########\n#@$~~o.*#\n#.a1.x.A#\n#.b.1X.B#\n#..>.<..#\n#########"
	var puzzle := LevelBuilder.parse_text(text)
	assert_eq(LevelBuilder.to_level_text(puzzle), text)
	for letters: String in ["", "R", "RDR", "RDRDL", "RDRDLLURR"]:
		var moved := LevelBuilder.parse_text(text)
		moved.play(letters)
		var again := LevelBuilder.parse_text(LevelBuilder.to_level_text(moved))
		assert_eq(again.snapshot(), moved.snapshot(), "after %s" % letters)
		assert_eq(again.size, moved.size)
		for y in moved.size.y:
			for x in moved.size.x:
				var cell := Vector2i(x, y)
				assert_eq(again.kind_at(cell), moved.kind_at(cell), "kind at %s" % cell)
				assert_eq(again.arg_at(cell), moved.arg_at(cell), "argument at %s" % cell)


func test_write_produces_a_file_read_gives_back() -> void:
	var spec := LevelBuilder.read("title: Round\npar: 2\nsolution: RR\n\n######\n#@$.*#\n######")
	var again := LevelBuilder.read(LevelBuilder.write(spec))
	assert_eq(again.title, "Round")
	assert_eq(again.par, 2)
	assert_eq(again.solution, "RR")
	assert_eq(again.puzzle.snapshot(), spec.puzzle.snapshot())


func test_a_missing_file_is_an_invalid_board_not_a_crash() -> void:
	var spec := LevelBuilder.from_file("res://levels/no_such_level.txt")
	assert_false(spec.puzzle.is_valid())
	assert_eq(spec.puzzle.size, Vector2i.ZERO)


func test_windows_line_endings_are_accepted() -> void:
	var spec := LevelBuilder.read(
		"title: Crlf\r\npar: 1\r\nsolution: R\r\n\r\n#####\r\n#@$*#\r\n#####\r\n"
	)
	assert_eq(spec.title, "Crlf")
	assert_eq(spec.puzzle.size, Vector2i(5, 3))
	assert_true(spec.puzzle.is_valid())
