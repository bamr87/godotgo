extends GodotGoTest
## Every rule of the board, asserted on pictures: a board is written as ASCII,
## a move is made, and the board is read back as ASCII. No scene, no nodes.

const R := Puzzle.RIGHT
const L := Puzzle.LEFT
const U := Puzzle.UP
const D := Puzzle.DOWN


func board(picture: String) -> Puzzle:
	return LevelBuilder.parse_text(picture)


func picture(puzzle: Puzzle) -> String:
	return LevelBuilder.to_text(puzzle)


# --- walking and pushing ------------------------------------------------------


func test_a_step_moves_the_mover_one_cell() -> void:
	var p := board("#####\n#@..#\n#####")
	assert_true(p.move(R))
	assert_eq(picture(p), "#####\n#.@.#\n#####")
	assert_eq(p.player, Vector2i(2, 1))
	assert_eq(p.move_count(), 1)
	assert_eq(p.push_count(), 0)


func test_a_wall_and_the_board_edge_refuse_a_step() -> void:
	var p := board("@.")
	assert_false(p.move(L), "off the left edge")
	assert_false(p.move(U), "off the top edge")
	assert_true(p.move(R))
	assert_false(p.move(R), "off the right edge")
	assert_eq(p.move_count(), 1, "refused moves are not counted")


func test_only_the_four_directions_are_moves() -> void:
	var p := board("...\n.@.\n...")
	assert_false(p.move(Vector2i(1, 1)), "no diagonals")
	assert_false(p.move(Vector2i.ZERO))
	assert_false(p.move(Vector2i(2, 0)), "no leaps")
	assert_false(p.can_move(Vector2i(1, 1)))
	assert_eq(p.player, Vector2i(1, 1))


func test_walking_into_a_crate_pushes_it() -> void:
	var p := board("#####\n#@$.#\n#####")
	assert_true(p.move(R))
	assert_eq(picture(p), "#####\n#.@$#\n#####")
	assert_eq(p.push_count(), 1)


func test_a_crate_against_a_wall_or_another_crate_cannot_be_pushed() -> void:
	var walled := board("####\n#@$#\n####")
	assert_false(walled.move(R))
	assert_eq(picture(walled), "####\n#@$#\n####")
	var doubled := board("######\n#@$$.#\n######")
	assert_false(doubled.move(R), "one crate at a time")
	assert_eq(picture(doubled), "######\n#@$$.#\n######")


func test_can_move_agrees_with_move_and_changes_nothing() -> void:
	var p := board("#####\n#@$.#\n#####")
	var before := p.snapshot()
	assert_true(p.can_move(R))
	assert_false(p.can_move(L))
	assert_eq(p.snapshot(), before, "asking is not doing")
	assert_eq(p.move_count(), 0)


# --- ice ------------------------------------------------------------------------


func test_the_mover_slides_across_ice_to_the_first_floor() -> void:
	var p := board("#######\n#@~~~.#\n#######")
	assert_true(p.move(R))
	assert_eq(picture(p), "#######\n#.~~~@#\n#######")
	assert_eq(p.move_count(), 1, "a slide is one move however far it goes")


func test_the_mover_on_ice_stops_against_a_wall() -> void:
	var p := board("######\n#@~~~#\n######")
	p.move(R)
	assert_eq(p.player, Vector2i(4, 1))


func test_a_pushed_crate_slides_until_it_leaves_the_ice() -> void:
	var p := board("########\n#@$~~~.#\n########")
	assert_true(p.move(R))
	assert_eq(picture(p), "########\n#.@~~~$#\n########")


func test_a_sliding_crate_stops_against_a_wall_or_another_crate() -> void:
	var walled := board("#######\n#@$~~~#\n#######")
	walled.move(R)
	assert_eq(walled.crates(), [Vector2i(5, 1)] as Array[Vector2i])
	var blocked := board("########\n#@$~~$.#\n########")
	blocked.move(R)
	assert_eq(blocked.crates(), [Vector2i(4, 1), Vector2i(5, 1)] as Array[Vector2i])


func test_a_sliding_mover_stops_behind_a_crate_and_does_not_push_it() -> void:
	var p := board("#######\n#@~~$.#\n#######")
	assert_true(p.move(R))
	assert_eq(picture(p), "#######\n#.~@$.#\n#######")
	assert_eq(p.push_count(), 0, "momentum is not a push")
	assert_false(p.last_report["pushed"])
	assert_true(p.move(R), "but from a standstill on the ice it pushes as usual")
	assert_eq(p.crates(), [Vector2i(5, 1)] as Array[Vector2i])


func test_the_mover_follows_a_crate_it_pushed_across_the_ice() -> void:
	# Crate on ice, pushed from the floor: it runs to the wall, the mover slides
	# after it and stops one short.
	var p := board("#######\n#@$~~~#\n#######\n\nunder:\n.......\n..~....\n.......")
	p.move(R)
	assert_eq(p.crates(), [Vector2i(5, 1)] as Array[Vector2i])
	assert_eq(p.player, Vector2i(4, 1))


# --- pits -----------------------------------------------------------------------


func test_an_open_pit_stops_the_mover() -> void:
	var p := board("#####\n#@o.#\n#####")
	assert_false(p.move(R))
	assert_true(p.is_open_pit(Vector2i(2, 1)))


func test_a_crate_pushed_into_a_pit_fills_it_and_is_gone() -> void:
	var p := board("######\n#@$o.#\n######")
	assert_eq(p.crate_count(), 1)
	assert_true(p.move(R))
	assert_eq(picture(p), "######\n#.@,.#\n######")
	assert_eq(p.crate_count(), 0)
	assert_true(p.is_filled_pit(Vector2i(3, 1)))
	assert_false(p.is_open_pit(Vector2i(3, 1)))
	assert_true(p.last_report["crate_fell"])
	assert_true(p.move(R), "and now it is floor")
	assert_eq(p.player, Vector2i(3, 1))


func test_a_second_crate_crosses_a_filled_pit() -> void:
	var p := board("#######\n#@$,.*#\n#######")
	p.play("RRR")
	assert_eq(picture(p), "#######\n#..,@+#\n#######")
	assert_true(p.is_solved())


func test_a_sliding_mover_stops_at_the_lip_of_a_pit() -> void:
	var p := board("#######\n#@~~o.#\n#######")
	p.move(R)
	assert_eq(p.player, Vector2i(3, 1))


func test_a_crate_sliding_on_ice_falls_into_the_pit_at_the_end() -> void:
	var p := board("########\n#@$~~o.#\n########")
	p.move(R)
	assert_eq(picture(p), "########\n#.@~~,.#\n########")
	assert_eq(p.crate_count(), 0)


func test_a_filled_pit_is_not_ice_so_a_sliding_crate_stops_on_it() -> void:
	var p := board("#########\n#@$~~,~.#\n#########")
	p.move(R)
	assert_eq(p.crates(), [Vector2i(5, 1)] as Array[Vector2i])


# --- plates and gates -------------------------------------------------------------


func test_a_closed_gate_stops_the_mover_and_a_crate() -> void:
	var walker := board("######\n#@.X.#\n######")
	walker.move(R)
	assert_false(walker.move(R))
	assert_false(walker.is_gate_open(1))
	var pusher := board("######\n#@$X.#\n######")
	assert_false(pusher.move(R))


func test_a_crate_on_the_plate_holds_the_gate_open() -> void:
	var p := board("######\n#@.X.#\n#..$.#\n######\n\nunder:\n......\n......\n...x..\n......")
	assert_true(p.is_plate_pressed(Vector2i(3, 2)))
	assert_true(p.is_gate_open(1))
	p.play("RRR")
	assert_eq(p.player, Vector2i(4, 1), "straight through")


func test_gates_answer_only_to_plates_of_their_own_colour() -> void:
	var p := board("######\n#@.Y.#\n#..$.#\n######\n\nunder:\n......\n......\n...x..\n......")
	assert_true(p.is_gate_open(1))
	assert_false(p.is_gate_open(2))
	p.move(R)
	assert_false(p.move(R), "an x plate does not open a Y gate")


func test_the_mover_standing_on_the_plate_may_step_into_the_gate() -> void:
	# Gates are read when a move starts, so the step off the plate still gets in.
	var p := board("#######\n#.@X..#\n#######\n\nunder:\n.......\n..x....\n.......")
	assert_true(p.is_gate_open(1))
	assert_true(p.move(R))
	assert_eq(p.player, Vector2i(3, 1))
	assert_false(p.is_gate_open(1), "and it has shut around the mover")
	assert_true(p.move(R), "which may always leave")
	assert_false(p.move(L), "but not come back in")


func test_a_crate_pushed_off_the_plate_passes_the_gate_it_was_holding() -> void:
	var p := board("#######\n#@$X..#\n#######\n\nunder:\n.......\n..x....\n.......")
	assert_true(p.move(R), "the gate was open when the push began")
	assert_eq(p.crates(), [Vector2i(3, 1)] as Array[Vector2i])
	assert_eq(p.player, Vector2i(2, 1))
	assert_true(p.is_gate_open(1), "now the mover is the one on the plate")
	assert_true(p.move(R))
	assert_eq(p.crates(), [Vector2i(4, 1)] as Array[Vector2i])
	assert_eq(p.player, Vector2i(3, 1))


func test_a_crate_left_in_a_gate_that_shut_cannot_be_followed() -> void:
	var p := board("#######\n#@$X..#\n#######\n\nunder:\n.......\n.x.....\n.......")
	assert_true(p.move(R), "open at the start: the mover was on the plate")
	assert_eq(p.crates(), [Vector2i(3, 1)] as Array[Vector2i])
	assert_false(p.is_gate_open(1))
	assert_false(p.move(R), "pushing it on means stepping into a closed gate")


func test_a_crate_sliding_onto_a_plate_opens_the_gate_after_the_move() -> void:
	var p := board("########\n#@$~~x.#\n#X.....#\n########")
	assert_false(p.is_gate_open(1))
	p.move(R)
	assert_eq(p.crates(), [Vector2i(5, 1)] as Array[Vector2i], "the plate is not ice")
	assert_true(p.is_plate_pressed(Vector2i(5, 1)))
	assert_true(p.is_gate_open(1))


func test_a_crate_shot_across_ice_lodges_in_a_gate_held_only_as_the_push_began() -> void:
	var p := board("########\n#@$~~X.#\n########\n\nunder:\n........\n.x......\n........")
	assert_true(p.move(R))
	assert_eq(
		p.crates(), [Vector2i(5, 1)] as Array[Vector2i], "in, and no further: a gate is not ice"
	)
	assert_false(p.is_gate_open(1), "and it has shut on the crate")


func test_a_sliding_crate_stops_at_a_closed_gate() -> void:
	var p := board("########\n#@$~~X.#\n########")
	p.move(R)
	assert_eq(p.crates(), [Vector2i(4, 1)] as Array[Vector2i])


# --- one-way tiles ------------------------------------------------------------------


func test_a_one_way_tile_is_entered_only_along_its_arrow() -> void:
	var p := board("######\n#@>..#\n######")
	assert_true(p.move(R))
	assert_true(p.move(R))
	assert_false(p.move(L), "not against the arrow")
	assert_eq(p.player, Vector2i(3, 1))


func test_every_arrow_points_the_way_it_is_drawn() -> void:
	var up := board("###\n#.#\n#^#\n#@#\n###")
	assert_true(up.move(U))
	assert_true(up.move(U))
	assert_false(up.move(D))
	var down := board("###\n#@#\n#v#\n#.#\n###")
	assert_true(down.move(D))
	assert_true(down.move(D))
	assert_false(down.move(U))
	var left := board("#####\n#.<@#\n#####")
	assert_true(left.move(L))
	assert_true(left.move(L))
	assert_false(left.move(R))


func test_one_way_tiles_bind_crates_too() -> void:
	var with_arrow := board("######\n#@$>.#\n######")
	assert_true(with_arrow.move(R))
	var against := board("######\n#@$<.#\n######")
	assert_false(against.move(R))


func test_a_slide_stops_in_front_of_a_tile_pointing_the_other_way() -> void:
	var p := board("#######\n#@~~<.#\n#######")
	p.move(R)
	assert_eq(p.player, Vector2i(3, 1))


# --- teleporters --------------------------------------------------------------------


func test_the_mover_stepping_on_a_pad_arrives_at_its_twin() -> void:
	var p := board("#########\n#@1.#.1.#\n#########")
	assert_eq(p.teleporter_exit(Vector2i(2, 1)), Vector2i(6, 1))
	assert_true(p.move(R))
	assert_eq(p.player, Vector2i(6, 1))
	assert_eq(p.last_report["mover_warp"], Vector2i(2, 1))
	assert_true(p.move(R), "and walks on from there")
	assert_true(p.move(L), "back onto the pad, back to the start")
	assert_eq(p.player, Vector2i(2, 1))


func test_a_crate_pushed_onto_a_pad_arrives_at_its_twin() -> void:
	var p := board("#########\n#@$1#.1.#\n#########")
	assert_true(p.move(R))
	assert_eq(picture(p), "#########\n#.@1#.$.#\n#########")
	assert_eq(p.last_report["crate_warp"], Vector2i(3, 1))


func test_a_pad_whose_twin_is_occupied_is_plain_floor() -> void:
	var p := board("#########\n#@$1#.1.#\n#########")
	p.move(R)
	assert_true(p.move(R), "the crate is sitting on the far pad")
	assert_eq(p.player, Vector2i(3, 1), "so the near one took the mover nowhere")
	var crates := board(
		"#########\n#@$1.#$.#\n#########\n\nunder:\n.........\n......1..\n........."
	)
	crates.move(R)
	assert_eq(crates.crates(), [Vector2i(3, 1), Vector2i(6, 1)] as Array[Vector2i])
	crates.move(R)
	assert_eq(crates.crates(), [Vector2i(4, 1), Vector2i(6, 1)] as Array[Vector2i])


func test_a_slide_that_reaches_a_pad_goes_through_it() -> void:
	var p := board("##########\n#@~~1#.1.#\n##########")
	p.move(R)
	assert_eq(p.player, Vector2i(7, 1))


func test_a_crate_cannot_warp_into_the_cell_the_mover_is_stepping_onto() -> void:
	# Two pads side by side: the crate leaves one for the other, whose twin is
	# the cell the mover is taking. Neither goes anywhere.
	var p := board("######\n#@$1.#\n######\n\nunder:\n......\n..1...\n......")
	assert_true(p.move(R))
	assert_eq(picture(p), "######\n#.@$.#\n######")


func test_an_unpaired_pad_is_plain_floor() -> void:
	var p := board("#####\n#@1.#\n#####")
	assert_eq(p.teleporter_exit(Vector2i(2, 1)), Puzzle.NO_CELL)
	assert_true(p.move(R))
	assert_eq(p.player, Vector2i(2, 1))


# --- colours and solving ------------------------------------------------------------


func test_a_coloured_target_takes_only_its_own_crate() -> void:
	var right := board("#####\n#@aA#\n#####")
	right.move(R)
	assert_true(right.is_solved())
	var wrong := board("#####\n#@aB#\n#####")
	wrong.move(R)
	assert_false(wrong.is_solved())
	assert_false(wrong.is_target_satisfied(Vector2i(3, 1)))
	var plain := board("#####\n#@$A#\n#####")
	plain.move(R)
	assert_false(plain.is_solved(), "a plain crate does not satisfy a coloured mark")


func test_a_plain_target_takes_any_crate() -> void:
	var p := board("#####\n#@b*#\n#####")
	p.move(R)
	assert_true(p.is_solved())
	assert_eq(p.crate_colour(Vector2i(3, 1)), 2)


func test_solving_needs_every_target_and_counts_them_as_it_goes() -> void:
	var p := board("#######\n#*$@$*#\n#######")
	assert_eq(p.target_count(), 2)
	assert_eq(p.targets_satisfied(), 0)
	p.move(L)
	assert_eq(p.targets_satisfied(), 1)
	assert_false(p.is_solved())
	p.play("RR")
	assert_eq(p.targets_satisfied(), 2)
	assert_true(p.is_solved())


func test_a_board_with_no_targets_is_never_solved() -> void:
	assert_false(board("####\n#@$#\n####").is_solved())


func test_spare_crates_do_not_stop_a_board_being_solved() -> void:
	var p := board("######\n#$@$*#\n######")
	p.move(R)
	assert_true(p.is_solved(), "one mark, two crates, one home")


func test_solved_is_announced_once_and_again_after_an_undo() -> void:
	var p := board("#####\n#@$*#\n#####")
	var announced := record(p.solved)
	p.move(R)
	assert_eq(announced.size(), 1)
	p.undo()
	p.redo()
	assert_eq(announced.size(), 2, "undoing past the win re-arms it")


func test_a_board_authored_solved_does_not_announce_itself() -> void:
	var p := board("######\n#@.+.#\n######")
	var announced := record(p.solved)
	assert_true(p.is_solved())
	p.move(R)
	assert_eq(announced.size(), 0)


# --- history ------------------------------------------------------------------------


func test_undo_and_redo_restore_the_board_exactly_after_every_kind_of_move() -> void:
	var cases := {
		"walk and push": ["######\n#@.$.#\n######", "RR"],
		"mover slide": ["#######\n#@~~~.#\n#######", "RL"],
		"crate slide": ["########\n#@$~~~.#\n########", "RR"],
		"pit": ["#######\n#@$o$.#\n#######", "RRR"],
		"gate": ["#######\n#@$X..#\n#######\n\nunder:\n.......\n..x....\n.......", "RRR"],
		"one way": ["######\n#@$>.#\n######", "RR"],
		"mover warp": ["#########\n#@1.#.1.#\n#########", "RRL"],
		"crate warp": ["#########\n#@$1#.1.#\n#########", "RR"],
		"colours": ["######\n#@a.A#\n#.b.B#\n######", "RRDL"],
	}
	for label: String in cases:
		var p := board(cases[label][0])
		var letters: String = cases[label][1]
		var states: Array[PackedByteArray] = [p.snapshot()]
		var pictures: PackedStringArray = [LevelBuilder.to_level_text(p)]
		for letter in letters:
			p.play(letter)
			states.append(p.snapshot())
			pictures.append(LevelBuilder.to_level_text(p))
		assert_eq(p.move_count(), states.size() - 1, "%s: a move in it was refused" % label)
		for i in range(states.size() - 2, -1, -1):
			assert_true(p.undo(), label)
			assert_eq(p.snapshot(), states[i], "%s: undo to move %d" % [label, i])
			assert_eq(LevelBuilder.to_level_text(p), pictures[i], label)
			assert_eq(p.move_count(), i)
		assert_false(p.undo(), "%s: nothing left to undo" % label)
		for i in range(1, states.size()):
			assert_true(p.redo(), label)
			assert_eq(p.snapshot(), states[i], "%s: redo to move %d" % [label, i])
			assert_eq(LevelBuilder.to_level_text(p), pictures[i], label)
		assert_false(p.redo(), "%s: nothing left to redo" % label)


func test_undo_brings_a_crate_back_out_of_a_pit() -> void:
	var p := board("######\n#@$o.#\n######")
	p.move(R)
	assert_true(p.undo())
	assert_eq(picture(p), "######\n#@$o.#\n######")
	assert_eq(p.crate_count(), 1)
	assert_true(p.is_open_pit(Vector2i(3, 1)))


func test_a_new_move_after_an_undo_discards_the_redo() -> void:
	var p := board("######\n#@...#\n#....#\n######")
	p.play("RR")
	p.undo()
	assert_true(p.can_redo())
	p.move(D)
	assert_false(p.can_redo())
	assert_false(p.redo())
	assert_eq(p.moves_text(), "RD")


func test_counts_follow_undo_and_redo() -> void:
	var p := board("#######\n#@.$..#\n#######")
	p.play("RRR")
	assert_eq(p.move_count(), 3)
	assert_eq(p.push_count(), 2)
	p.undo()
	assert_eq(p.move_count(), 2)
	assert_eq(p.push_count(), 1)
	p.undo()
	p.undo()
	assert_eq(p.push_count(), 0)
	assert_false(p.can_undo())
	p.redo()
	p.redo()
	assert_eq(p.push_count(), 1)


func test_reset_rewinds_to_the_start_and_keeps_the_moves_as_redo() -> void:
	var p := board("######\n#@$o.#\n######")
	var start := p.snapshot()
	p.play("RR")
	p.reset()
	assert_eq(p.snapshot(), start)
	assert_eq(p.move_count(), 0)
	assert_true(p.can_redo(), "a restart pressed by accident can be walked forward again")
	p.redo()
	p.redo()
	assert_eq(p.moves_text(), "RR")
	assert_eq(p.player, Vector2i(3, 1))


func test_history_signals() -> void:
	var p := board("######\n#@$..#\n######")
	var moves := record(p.moved)
	var rewinds := record(p.rewound)
	p.move(R)
	assert_eq(moves.size(), 1)
	assert_eq(moves[0][0], R)
	assert_eq(moves[0][1], true, "it pushed")
	p.move(L)
	assert_eq(moves[1][1], false)
	p.undo()
	p.redo()
	p.reset()
	assert_eq(rewinds.size(), 3)
	assert_eq(moves.size(), 2, "rewinding is not moving")


func test_moves_are_written_down_as_letters_and_can_be_played_back() -> void:
	var p := board("#####\n#@..#\n#...#\n#####")
	assert_eq(p.play("rdlu"), 4, "case does not matter")
	assert_eq(p.moves_text(), "RDLU")
	assert_eq(p.play("RRRR"), 2, "it stops at the first move that is refused")
	assert_eq(p.play("R?R"), 0)
	assert_eq(p.play("L!L"), 1, "and at the first letter that is not a move")


# --- reports, validity, dead boards ---------------------------------------------------


func test_a_push_report_says_where_everything_went() -> void:
	var p := board("######\n#@$*.#\n######")
	p.move(R)
	var report := p.last_report
	assert_eq(report["direction"], R)
	assert_eq(report["mover_from"], Vector2i(1, 1))
	assert_eq(report["mover_to"], Vector2i(2, 1))
	assert_eq(report["mover_warp"], Puzzle.NO_CELL)
	assert_eq(report["crate_from"], Vector2i(2, 1))
	assert_eq(report["crate_to"], Vector2i(3, 1))
	assert_eq(report["crate_colour"], 0)
	assert_true(report["crate_home"])
	assert_false(report["crate_fell"])
	p.move(R)
	assert_false(p.last_report["crate_home"], "pushed off the mark again")


func test_a_walk_report_has_no_crate_in_it() -> void:
	var p := board("####\n#@.#\n####")
	p.move(R)
	assert_false(p.last_report["pushed"])
	assert_false(p.last_report.has("crate_to"))


func test_validity() -> void:
	assert_true(board("#####\n#@$*#\n#####").is_valid())
	assert_false(board("#####\n#.$*#\n#####").is_valid(), "no mover")
	assert_false(board("#####\n#@$.#\n#####").is_valid(), "no target")
	assert_false(board("######\n#@$**#\n######").is_valid(), "two marks, one crate")
	assert_false(board("#####\n#@bA#\n#####").is_valid(), "the wrong colour of crate")
	assert_true(board("######\n#@$$*#\n######").is_valid(), "spare crates are fine")
	assert_false(board("######\n#@$*1#\n######").is_valid(), "a pad with no twin")
	assert_false(board("").is_valid())


func test_a_crate_wedged_in_a_corner_off_its_mark_kills_the_board() -> void:
	var p := board("#####\n#@$.#\n#..*#\n#####")
	assert_false(p.is_dead())
	p.move(R)
	assert_true(p.is_dead(), "the only crate is in a corner it can never leave")
	p.undo()
	assert_false(p.is_dead())


func test_a_wedged_crate_does_not_matter_while_a_spare_can_still_get_home() -> void:
	var p := board("######\n#@$..#\n#.$.*#\n#....#\n######")
	p.play("RR")
	assert_eq(p.crates()[0], Vector2i(4, 1), "the first crate is in the corner")
	assert_false(p.is_dead(), "the second can still do the job")


func test_a_crate_frozen_on_its_own_mark_is_home_not_dead() -> void:
	var p := board("####\n#@$*\n####")
	p.move(R)
	assert_true(p.is_solved())
	assert_false(p.is_dead())
	var two := board("######\n#@$.*#\n#.$.*#\n#....#\n######")
	two.play("RR")
	assert_true(two.is_target_satisfied(Vector2i(4, 1)))
	assert_false(two.is_dead(), "one home for good, one still to place")


func test_the_wrong_colour_frozen_on_a_mark_ruins_that_mark() -> void:
	var p := board("######\n#@b.A#\n#.a..#\n#....#\n######")
	assert_false(p.is_dead())
	p.play("RR")
	assert_true(p.is_dead(), "A is under a crate that will never move and is not an a")


func test_spending_the_last_crate_on_a_pit_kills_the_board() -> void:
	var p := board("######\n#@$o*#\n######")
	p.move(R)
	assert_true(p.is_dead(), "the bridge is built and nothing is left to cross it")


func test_a_solved_board_is_never_dead() -> void:
	var p := board("####\n#@$*\n####")
	p.move(R)
	assert_false(p.is_dead())


# --- copies -------------------------------------------------------------------------


func test_a_clone_starts_in_the_same_position_and_goes_its_own_way() -> void:
	var p := board("######\n#@$o.#\n######")
	var copy := p.clone()
	assert_eq(copy.snapshot(), p.snapshot())
	copy.move(R)
	assert_ne(copy.snapshot(), p.snapshot())
	assert_eq(picture(p), "######\n#@$o.#\n######", "the original did not move")
	assert_eq(copy.move_count(), 1)
	assert_eq(p.move_count(), 0)


func test_step_is_the_move_without_the_bookkeeping() -> void:
	var p := board("######\n#@$..#\n######")
	var moves := record(p.moved)
	assert_eq(p.step(3), Puzzle.PUSHED)
	assert_eq(p.step(2), Puzzle.WALKED)
	assert_eq(p.step(0), Puzzle.REFUSED)
	assert_eq(moves.size(), 0)
	assert_eq(p.move_count(), 0)


func test_restore_ignores_a_snapshot_from_a_different_board() -> void:
	var p := board("####\n#@.#\n####")
	var before := p.snapshot()
	p.restore(PackedByteArray([1, 2, 3]))
	assert_eq(p.snapshot(), before)
