extends SceneTree
## Solves every Journey level and reports what it found: the groups a level
## opens with, how the hint-following greedy bot fares, the best line the beam
## search finds, and star thresholds derived from it.
##
## Usage, from the workspace root:
##
##   RUN="tools/godot.sh --headless --path games/cascade --script"
##   $RUN res://tools/solve_levels.gd                    report only
##   $RUN res://tools/solve_levels.gd -- --write         and record the solutions
##   $RUN res://tools/solve_levels.gd -- --only=quarry   one level
##
## With --write it rewrites tests/solutions.txt, the recorded three-star line
## for each level that tests/unit/test_solver.gd replays. Run it after changing
## a level, its objective or any board rule, then copy the suggested "stars"
## into LevelBuilder.LEVELS if they moved.
##
## A recorded line is "<level id> <banked score> <x,y> <x,y> ...".

## Where the recorded solutions live.
const SOLUTIONS_PATH := "res://tests/solutions.txt"
## Beam width. Wider finds better lines and takes longer.
const WIDTH := 40
## The third star is this share of the best score found, the second this share.
const THREE_STAR_SHARE := 0.9
const TWO_STAR_SHARE := 0.62


func _initialize() -> void:
	var write := false
	var only := ""
	var seeds := 0
	for arg in OS.get_cmdline_user_args():
		if arg == "--write":
			write = true
		elif arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
		elif arg.begins_with("--seeds="):
			seeds = int(arg.trim_prefix("--seeds="))
	if seeds > 0 and not only.is_empty():
		_try_seeds(only, seeds)
		quit(0)
		return
	var lines: PackedStringArray = []
	var failures := 0
	for number in range(1, LevelBuilder.level_count() + 1):
		var id := LevelBuilder.level_id(number)
		if not only.is_empty() and only != id:
			continue
		var board := LevelBuilder.load_level(number)
		var objective := LevelBuilder.objective_for(number, board)
		var moves := LevelBuilder.moves_for(number)
		var stars := LevelBuilder.star_scores(number)
		var greedy := Solver.play_greedy(board, objective, moves)
		var best := Solver.search(board, objective, moves, WIDTH)
		var banked := best.final_score()
		print(
			(
				"%2d %-12s %dx%d  %s in %d moves"
				% [number, id, board.size.x, board.size.y, objective.describe(), moves]
			)
		)
		print(
			(
				"     opens with groups %s, %d stones, %d iced"
				% [
					_group_sizes(board),
					board.count_kind(Board.Kind.STONE),
					board.count_kind(Board.Kind.ICE),
				]
			)
		)
		print(
			(
				"     greedy: %s, score %d, %d pops, %d/%d, chain %d"
				% [
					"WON" if greedy.won() else "lost",
					greedy.final_score(),
					greedy.path.size(),
					greedy.progress,
					objective.target,
					greedy.best_chain,
				]
			)
		)
		print(
			(
				"     search: %s, score %d, %d pops, chain %d"
				% ["WON" if best.won() else "LOST", banked, best.path.size(), best.best_chain]
			)
		)
		var two := int(floor(banked * TWO_STAR_SHARE / 10.0)) * 10
		var three := int(floor(banked * THREE_STAR_SHARE / 10.0)) * 10
		var verdict := Objective.stars_for(banked, best.won(), stars[0], stars[1])
		print(
			(
				"     table stars %s -> this line earns %d; suggested [%d, %d]"
				% [stars, verdict, two, three]
			)
		)
		if not best.won() or not greedy.won():
			failures += 1
		lines.append("%s %d %s" % [id, banked, _path_text(best.path)])
	if write and only.is_empty():
		var file := FileAccess.open(SOLUTIONS_PATH, FileAccess.WRITE)
		file.store_string("\n".join(lines) + "\n")
		file.close()
		print("wrote %s (%d levels)" % [SOLUTIONS_PATH, lines.size()])
	print("%d level(s) not beaten by both the search and the greedy bot" % failures)
	quit(1 if failures > 0 else 0)


## Tries the next [param count] seeds for a generated level and reports how
## each plays, for choosing one worth shipping.
func _try_seeds(id: String, count: int) -> void:
	for number in range(1, LevelBuilder.level_count() + 1):
		if LevelBuilder.level_id(number) != id or not LevelBuilder.is_generated(number):
			continue
		var level := LevelBuilder.level_at(number)
		var extent := Vector2i(int(level["width"]), int(level["height"]))
		for offset in count:
			var candidate := int(level["seed"]) + offset
			var extras: Dictionary = level.get("extras", {})
			var board := Board.generate(extent, int(level["colours"]), Rng.new(candidate), extras)
			var objective := LevelBuilder.objective_for(number, board)
			var moves := LevelBuilder.moves_for(number)
			var greedy := Solver.play_greedy(board, objective, moves)
			var best := Solver.search(board, objective, moves, 16)
			print(
				(
					"seed %d: greedy %s %d (%d/%d, %d pops), search %s %d (%d pops, chain %d)"
					% [
						candidate,
						"WON" if greedy.won() else "lost",
						greedy.final_score(),
						greedy.progress,
						objective.target,
						greedy.path.size(),
						"WON" if best.won() else "LOST",
						best.final_score(),
						best.path.size(),
						best.best_chain,
					]
				)
			)


func _group_sizes(board: Board) -> String:
	var sizes: Array[int] = []
	for cell: Vector2i in board.legal_pops():
		sizes.append(board.group_at(cell).size())
	sizes.sort()
	sizes.reverse()
	return str(sizes)


func _path_text(path: Array[Vector2i]) -> String:
	var parts: PackedStringArray = []
	for cell: Vector2i in path:
		parts.append("%d,%d" % [cell.x, cell.y])
	return " ".join(parts)
