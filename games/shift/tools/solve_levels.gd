extends SceneTree
## Solves levels with the game's own [Solver] and prints par for each.
##
## This is how a level's [code]par:[/code] and [code]solution:[/code] lines are
## produced, and how a new level is rejected for being unsolvable or trivial.
##
## [codeblock]
## tools/godot.sh --headless --path games/shift --script res://tools/solve_levels.gd
## tools/godot.sh --headless --path games/shift --script res://tools/solve_levels.gd -- 7 12
## tools/godot.sh --headless --path games/shift --script res://tools/solve_levels.gd \
##     -- /abs/path/draft.txt --budget=2000000
## [/codeblock]
##
## With no arguments it solves every shipped level. Numbers name shipped levels;
## anything else is a path to a level file. Exits 1 when a level is unsolvable,
## when the search ran out of budget, or when a shipped level's stored par or
## solution does not match what the solver found.
##
## [code]--analyse[/code] also walks every position the level can reach and
## reports how many of them can no longer be finished. A level where that share
## is near zero has no wrong moves in it, which is the usual sign of a level
## that is an errand, not a puzzle.

const DEFAULT_BUDGET := 3000000
## Positions [code]--analyse[/code] will walk before giving up on a level.
const ANALYSE_LIMIT := 1500000

var _analyse := false


func _initialize() -> void:
	var budget := DEFAULT_BUDGET
	var paths: PackedStringArray = []
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--budget="):
			budget = int(arg.trim_prefix("--budget="))
		elif arg == "--analyse":
			_analyse = true
		elif arg.is_valid_int():
			paths.append(Campaign.level_path(int(arg)))
		else:
			paths.append(arg)
	if paths.is_empty():
		for number in range(1, Campaign.level_count() + 1):
			paths.append(Campaign.level_path(number))
	var failures := 0
	for path in paths:
		if not _solve(path, budget):
			failures += 1
	quit(1 if failures > 0 else 0)


func _solve(path: String, budget: int) -> bool:
	var spec := LevelBuilder.from_file(path)
	var label := "%s  %s" % [path.get_file(), spec.title]
	if not spec.puzzle.is_valid():
		print("%-44s INVALID (no mover, no targets, or too few crates)" % label)
		return false
	var started := Time.get_ticks_msec()
	var solver := Solver.solve(spec.puzzle, budget)
	var took := Time.get_ticks_msec() - started
	if solver.status != Solver.Status.SOLVED:
		var why := "UNSOLVABLE" if solver.status == Solver.Status.UNSOLVABLE else "OUT OF BUDGET"
		print("%-44s %s after %d positions (%d ms)" % [label, why, solver.positions(), took])
		return false
	var answer := solver.moves_text()
	var check := spec.puzzle.clone()
	check.play(answer)
	var verdict := "ok"
	if spec.par != solver.length():
		verdict = "stored par %d is wrong" % spec.par
	elif not _solves(spec, spec.solution):
		verdict = "stored solution does not solve it"
	print(
		(
			"%-44s par %3d  pushes %2d  positions %7d  %5d ms  %s"
			% [label, solver.length(), check.push_count(), solver.positions(), took, verdict]
		)
	)
	print("    solution: %s" % answer)
	if _analyse:
		print("    %s" % _analysis(spec.puzzle))
	return verdict == "ok"


func _solves(spec: LevelSpec, letters: String) -> bool:
	var board := spec.puzzle.clone()
	return board.play(letters) == letters.length() and board.is_solved()


# Walks every position reachable from the start, then works backwards from the
# solved ones to find which positions can still be finished.
func _analysis(puzzle: Puzzle) -> String:
	var board := puzzle.clone()
	var states: Array[PackedByteArray] = [board.snapshot()]
	var index_of := {states[0]: 0}
	var next := PackedInt32Array()
	var winnable := PackedByteArray()
	var head := 0
	while head < states.size():
		if states.size() > ANALYSE_LIMIT:
			return "analysis: more than %d positions, not walked" % ANALYSE_LIMIT
		board.restore(states[head])
		var solved_here := board.is_solved()
		winnable.append(1 if solved_here else 0)
		for dir in 4:
			var target := -1
			board.restore(states[head])
			# A solved board is where the round ends, so nothing leads on from it.
			if not solved_here and board.step(dir) != Puzzle.REFUSED:
				var key := board.snapshot()
				if index_of.has(key):
					target = index_of[key]
				else:
					target = states.size()
					index_of[key] = target
					states.append(key)
			next.append(target)
		head += 1
	var changed := true
	while changed:
		changed = false
		for i in range(states.size() - 1, -1, -1):
			if winnable[i] == 1:
				continue
			for dir in 4:
				var target := next[i * 4 + dir]
				if target >= 0 and winnable[target] == 1:
					winnable[i] = 1
					changed = true
					break
	var dead := winnable.count(0)
	return (
		"analysis: %d positions reachable, %d of them dead (%.0f%%)"
		% [states.size(), dead, 100.0 * dead / states.size()]
	)
