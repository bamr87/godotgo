extends GodotGoTest
## Specials, chains and blockers, each on the smallest board that shows the
## rule. Symbols: 1-5 a bomb, v-z a line clearer, * a prism, # stone, A-E ice.


func test_a_group_of_five_leaves_a_bomb_where_it_was_popped() -> void:
	var board := LevelBuilder.from_text("aaaaa\nbcbcb")
	var result := board.pop(Vector2i(2, 0))
	assert_eq(result.group_size, 5)
	assert_eq(result.score, 20)
	assert_true(result.made_special())
	assert_eq(result.created, Board.make(Board.Kind.BOMB, 0), "the bomb keeps the group's colour")
	assert_eq(result.created_cell, Vector2i(2, 0))
	assert_eq(LevelBuilder.to_text(board), "..1..\nbcbcb")
	assert_eq(result.net_removed(), 4, "five went and one came back")


func test_a_group_of_seven_leaves_a_line_clearer() -> void:
	var board := LevelBuilder.from_text("aaaaaaa\nbcbcbcb")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.created, Board.make(Board.Kind.LINE, 0))
	assert_eq(LevelBuilder.to_text(board), "v......\nbcbcbcb")


func test_a_group_of_nine_leaves_a_prism_which_has_no_colour() -> void:
	var board := LevelBuilder.from_text("aaaaaaaaa\nbcbcbcbcb")
	var result := board.pop(Vector2i(4, 0))
	assert_eq(result.created, Board.PRISM)
	assert_eq(LevelBuilder.to_text(board), "....*....\nbcbcbcbcb")


func test_a_group_of_four_leaves_nothing() -> void:
	var board := LevelBuilder.from_text("aaaa\nbcbc")
	var result := board.pop(Vector2i(0, 0))
	assert_false(result.made_special())
	assert_eq(result.created_cell, Vector2i(-1, -1))
	assert_eq(LevelBuilder.to_text(board), "....\nbcbc")


func test_the_special_falls_like_any_tile() -> void:
	var board := LevelBuilder.from_text("a\na\na\na\na")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.created_cell, Vector2i(0, 0), "recorded where it appeared")
	assert_eq(result.moves[Vector2i(0, 0)], Vector2i(0, 4), "and told where it landed")
	assert_eq(LevelBuilder.to_text(board), ".\n.\n.\n.\n1")


func test_a_bomb_clears_the_three_by_three_around_it() -> void:
	var board := LevelBuilder.from_text("bcbcb\ncbcbc\nbc1cb\ncbcbc\nbcbcb")
	assert_eq(board.blast_shape(Vector2i(2, 2)).size(), 9)
	var result := board.pop(Vector2i(2, 2))
	assert_eq(result.group_size, 0, "a lone special is not a group")
	assert_eq(result.chain(), 1)
	var link := result.links[0]
	assert_eq(link.kind, PopResult.LINK_BOMB)
	assert_eq(link.origin, Vector2i(2, 2))
	assert_eq(link.cells.size(), 9)
	assert_eq(link.multiplier, 1, "set off by hand, a blast is the first link")
	assert_eq(result.score, 90)
	assert_false(result.made_special())
	assert_eq(LevelBuilder.to_text(board), "b...b\nc...c\nb...b\nccbcc\nbcbcb")


func test_a_bomb_in_a_corner_only_reaches_what_is_on_the_board() -> void:
	var board := LevelBuilder.from_text("1b\ncb")
	assert_eq(board.blast_shape(Vector2i(0, 0)).size(), 4)


func test_a_line_clearer_takes_its_row_and_its_column() -> void:
	var board := LevelBuilder.from_text("bcbcb\ncbxbc\nbcbcb")
	assert_eq(board.blast_shape(Vector2i(2, 1)).size(), 7)
	var result := board.pop(Vector2i(2, 1))
	assert_eq(result.links[0].kind, PopResult.LINK_LINE)
	assert_eq(result.tiles, 7)
	assert_eq(result.score, 70)
	assert_eq(LevelBuilder.to_text(board), ".....\nbccb.\nbccb.")


func test_a_prism_takes_every_tile_of_the_commonest_colour() -> void:
	var board := LevelBuilder.from_text("bb*\nbab")
	assert_eq(board.dominant_colour(), 1)
	var result := board.pop(Vector2i(2, 0))
	var link := result.links[0]
	assert_eq(link.kind, PopResult.LINK_PRISM)
	assert_eq(link.colour, 1, "the link says which colour it took")
	assert_eq(result.tiles, 5, "the prism and four b")
	assert_eq(result.by_colour[1], 4)
	assert_eq(result.score, 50)
	assert_eq(LevelBuilder.to_text(board), "...\na..")


func test_a_prism_breaks_a_tie_towards_the_first_colour() -> void:
	var board := LevelBuilder.from_text("ab*ba\nabcba")
	assert_eq(board.dominant_colour(), 0)
	board.pop(Vector2i(2, 0))
	assert_eq(LevelBuilder.to_text(board), "b.b..\nbcb..")


func test_a_prism_with_no_colour_left_takes_only_itself() -> void:
	var board := LevelBuilder.from_text("*#")
	assert_eq(board.dominant_colour(), Board.EMPTY)
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.tiles, 1)
	assert_eq(LevelBuilder.to_text(board), "#.")


func test_bombs_and_lines_join_groups_of_their_colour_and_a_prism_joins_none() -> void:
	assert_eq(LevelBuilder.from_text("a1").group_at(Vector2i(0, 0)).size(), 2)
	assert_eq(LevelBuilder.from_text("av").group_at(Vector2i(1, 0)).size(), 2)
	assert_eq(LevelBuilder.from_text("a2").group_at(Vector2i(0, 0)).size(), 1, "wrong colour")
	var board := LevelBuilder.from_text("a*")
	assert_eq(board.group_at(Vector2i(0, 0)).size(), 1)
	assert_eq(board.group_at(Vector2i(1, 0)), [Vector2i(1, 0)] as Array[Vector2i])


func test_a_special_can_always_be_set_off_alone() -> void:
	for text: String in ["1b", "vb", "*b"]:
		var board := LevelBuilder.from_text(text)
		assert_true(board.can_pop(Vector2i(0, 0)), text)
		assert_false(board.is_stuck(), "a board with a special on it is never stuck")


func test_a_special_caught_in_a_group_goes_off_as_the_next_link() -> void:
	var board := LevelBuilder.from_text("ccbcb\na1bcb")
	var result := board.pop(Vector2i(0, 1))
	assert_eq(result.chain(), 2)
	assert_eq(result.group_size, 2, "the bomb counts as a tile of its group")
	var group := result.links[0]
	var blast := result.links[1]
	assert_eq(group.kind, PopResult.LINK_GROUP)
	assert_eq(group.points, 2)
	assert_eq(blast.kind, PopResult.LINK_BOMB)
	assert_eq(blast.origin, Vector2i(1, 1))
	assert_eq(blast.multiplier, 2)
	assert_eq(blast.cells.size(), 4, "the bomb itself went with the group")
	assert_eq(blast.points, 80, "four tiles at ten each, doubled")
	assert_eq(result.score, 82)
	assert_eq(LevelBuilder.to_text(board), "cb...\ncb...")


func test_a_blast_that_catches_a_special_sets_it_off_and_each_link_pays_more() -> void:
	var board := LevelBuilder.from_text("a12cc")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.chain(), 3)
	assert_eq(result.links[0].points, 2)
	assert_eq(result.links[1].points, 20, "one tile, second link")
	assert_eq(result.links[2].points, 30, "one tile, third link")
	assert_eq(result.links[2].multiplier, 3)
	assert_eq(result.links[2].origin, Vector2i(2, 0))
	assert_eq(result.score, 52)
	assert_eq(result.tiles, 4)
	assert_eq(LevelBuilder.to_text(board), "c....")


func test_the_score_is_the_sum_of_its_links() -> void:
	# The bomb catches the blue line clearer, whose row catches the prism.
	var board := LevelBuilder.from_text("bcbcbcb\na1wcbc*\nbcbcbcb")
	var result := board.pop(Vector2i(0, 1))
	var total := 0
	var kinds: Array[StringName] = []
	for link: PopResult.Link in result.links:
		total += link.points
		kinds.append(link.kind)
	assert_eq(result.score, total)
	assert_eq(
		kinds,
		(
			[PopResult.LINK_GROUP, PopResult.LINK_BOMB, PopResult.LINK_LINE, PopResult.LINK_PRISM]
			as Array[StringName]
		)
	)
	assert_eq(result.links[3].multiplier, 4)


func test_a_big_group_holding_a_special_still_leaves_a_new_one() -> void:
	var board := LevelBuilder.from_text("aaaa1")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.group_size, 5)
	assert_eq(result.chain(), 2)
	assert_eq(result.links[1].points, 0, "the old bomb found nothing left to take")
	assert_eq(LevelBuilder.to_text(board), "1....")


func test_blast_cells_are_what_the_chain_adds_to_the_group() -> void:
	var board := LevelBuilder.from_text("ccbcb\na1bcb")
	var result := board.preview(Vector2i(0, 1))
	assert_eq(result.blast_cells().size(), 4)
	assert_eq(result.cleared_cells().size(), 6)
	var alone := LevelBuilder.from_text("1b\ncb").preview(Vector2i(0, 0))
	assert_eq(alone.blast_cells().size(), 4, "a lone special is all blast")


func test_stone_never_matches_and_cannot_be_popped() -> void:
	var board := LevelBuilder.from_text("##")
	assert_eq(board.group_at(Vector2i(0, 0)).size(), 0)
	assert_false(board.can_pop(Vector2i(0, 0)))
	assert_true(board.is_stuck())


func test_a_pop_beside_a_stone_breaks_it() -> void:
	var board := LevelBuilder.from_text("#aa\nbcb")
	var result := board.pop(Vector2i(1, 0))
	assert_eq(result.stones, 1)
	assert_eq(result.links[0].stones, [Vector2i(0, 0)] as Array[Vector2i])
	assert_eq(result.score, 2 + Board.STONE_POINTS)
	assert_eq(result.tiles, 2, "a stone is not a tile")
	assert_eq(LevelBuilder.to_text(board), "...\nbcb")


func test_a_stone_that_only_touches_a_pop_diagonally_survives() -> void:
	var board := LevelBuilder.from_text("#cb\nbaa")
	var result := board.pop(Vector2i(1, 1))
	assert_eq(result.stones, 0)
	assert_eq(LevelBuilder.to_text(board), "#..\nbcb")


func test_a_blast_breaks_the_stones_it_covers() -> void:
	var board := LevelBuilder.from_text("###\n#1#\n###")
	var result := board.pop(Vector2i(1, 1))
	assert_eq(result.stones, 8)
	assert_eq(result.tiles, 1)
	assert_eq(result.score, 10 + 8 * Board.STONE_POINTS)
	assert_true(board.is_empty())


func test_stones_fall_and_slide_like_tiles() -> void:
	var board := LevelBuilder.from_text("#b\naa")
	board.pop(Vector2i(0, 1))
	assert_eq(LevelBuilder.to_text(board), "..\nb.", "the stone beside the pop broke")
	var other := LevelBuilder.from_text("#.b\nb.#\naac")
	other.pop(Vector2i(0, 2))
	assert_eq(LevelBuilder.to_text(other), ".b.\n##.\nbc.", "survivors dropped and closed up")


func test_an_iced_tile_cannot_be_popped_and_joins_no_group() -> void:
	var board := LevelBuilder.from_text("Aa")
	assert_eq(board.group_at(Vector2i(0, 0)).size(), 0)
	assert_eq(board.group_at(Vector2i(1, 0)).size(), 1)
	assert_false(board.can_pop(Vector2i(0, 0)))
	assert_true(board.is_stuck())


func test_a_pop_beside_ice_frees_the_tile_without_taking_it() -> void:
	var board := LevelBuilder.from_text("Aaa")
	var result := board.pop(Vector2i(1, 0))
	assert_eq(result.cracked, 1)
	assert_eq(result.links[0].cracked, [Vector2i(0, 0)] as Array[Vector2i])
	assert_eq(result.group_size, 2, "the freed tile was not part of this pop")
	assert_eq(result.score, 2 + Board.ICE_POINTS)
	assert_eq(LevelBuilder.to_text(board), "a..")


func test_a_freed_tile_plays_like_any_other() -> void:
	var board := LevelBuilder.from_text("bAa\naaa")
	board.pop(Vector2i(0, 1))
	assert_eq(LevelBuilder.to_text(board), "...\nba.", "freed, then dropped into the gap")
	assert_eq(board.kind_at(Vector2i(1, 1)), Board.Kind.TILE)


func test_a_blast_only_frees_ice() -> void:
	var board := LevelBuilder.from_text("1A")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.cracked, 1)
	assert_eq(result.tiles, 1, "only the bomb itself went")
	assert_eq(result.score, 10 + Board.ICE_POINTS)
	assert_eq(LevelBuilder.to_text(board), "a.")


func test_a_prism_frees_the_iced_tiles_of_its_colour() -> void:
	var board := LevelBuilder.from_text("*Aab")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.links[0].colour, 0, "iced tiles count towards the commonest colour")
	assert_eq(result.cracked, 1)
	assert_eq(result.tiles, 2)
	assert_eq(result.score, 20 + Board.ICE_POINTS)
	assert_eq(LevelBuilder.to_text(board), "ab..")


func test_a_blocker_is_only_hit_once_by_one_link() -> void:
	# The stone touches two cells of the group; it still breaks, and pays, once.
	var board := LevelBuilder.from_text("a#\naa")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.stones, 1)
	assert_eq(result.score, 6 + Board.STONE_POINTS)


func test_blockers_in_a_later_link_are_paid_at_its_multiplier() -> void:
	# The stone is diagonal to the group, so only the bomb's blast reaches it.
	var board := LevelBuilder.from_text("a1b\ncc#")
	var result := board.pop(Vector2i(0, 0))
	assert_eq(result.links[0].stones.size(), 0)
	assert_eq(result.links[1].stones, [Vector2i(2, 1)] as Array[Vector2i])
	assert_eq(result.links[1].cells.size(), 3)
	assert_eq(result.links[1].points, (3 * Board.BLAST_POINTS + Board.STONE_POINTS) * 2)
