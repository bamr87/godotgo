# Contributing to Shift

> How to change, extend and improve Shift: the gate, the rules that must keep holding, a recipe for each kind of change, the known gaps, and where the game should go next.

Shift lives in the GodotGo workspace, so the workspace's rules come first: [AGENTS.md](../../AGENTS.md) for conventions and commands, [docs/authoring-games.md](../../docs/authoring-games.md) for how every game here is shaped, and [docs/constitution.md](../../docs/constitution.md) above both. This file adds what is particular to this game. Read the [README](README.md) first for what the game is and how it plays.

## The loop

```bash
tools/install_godot.sh              # once: the pinned engine
tools/run.sh shift                  # play it
tools/verify.sh shift               # the gate: load check, lint, format, tests, smoke boot
tools/test.sh shift solver          # only suites or tests whose name matches
tools/godot.sh --headless --path games/shift --script res://tools/solve_levels.gd   # every par, re-derived
```

A change is done when `tools/verify.sh shift` passes and the README and this file still say what the code does.

Lint and format run only when gdtoolkit is installed (`python3 -m venv .venv && .venv/bin/pip install "gdtoolkit==4.*"`). Without it `tools/check.sh` says `gdlint skipped` and still reports OK, while CI runs both, so install it before trusting a green run.

## Rules that must keep holding

Each of these is enforced by a test, named so you know what failed and why.

1. **Every rule lives in `Puzzle`, and `Puzzle` touches no node.** It extends `RefCounted`; the board is bytes, a move is arithmetic. A rule that needs a scene is in the wrong place. (`test_puzzle.gd` asserts every rule on ASCII boards with nothing in the tree.)
2. **There is no physics in this project.** No body, no shape, no ray, no tilemap. The board is sprites placed from cell coordinates. (`test_there_is_no_physics_node_anywhere_in_the_scene`, `test_there_is_not_a_physics_node_in_it`)
3. **A move is all or nothing, and gates are read once, at its start.** These two sentences settle every interaction between mechanics; a new mechanic must fit them, not add a third. (`test_puzzle.gd`, the plates-and-gates section)
4. **Undo and redo restore the board exactly**, after any kind of move, because history is snapshots and not inverse moves. (`test_undo_and_redo_restore_the_board_exactly_after_every_kind_of_move`)
5. **The solver does not copy the rules.** It expands positions by calling `Puzzle.step()` on a clone, so it cannot disagree with the game. It always terminates: past its budget it reports `OUT_OF_BUDGET`, which is "I do not know" and is never shown to the player as "stuck". (`test_solver.gd`)
6. **Every shipped level can be finished, and its par is the truth.** Each file's stored solution is replayed to a win in exactly par, and every par is confirmed by a fresh search of the whole campaign. (`test_every_stored_solution_solves_its_level_in_exactly_par`, `test_par_is_the_true_minimum_on_every_level`)
7. **The cheap dead-board test never cries wolf.** `Puzzle.is_dead()` may miss a dead board (the search catches those when it can); it must never call a solvable one dead. (`test_puzzle.gd`, the dead-boards section)
8. **Being stuck is told, not punished.** A dead board sets `Game.stuck` and the round goes on; the only loss is `Game.give_up()`. (`test_being_stuck_is_told_not_punished`, `test_walking_away_is_the_one_way_to_lose`)
9. **A record only improves.** Fewer moves and more stars each win on their own; a worse solve changes nothing. (`test_progress_store.gd`)
10. **Tests never touch the player's save.** Every suite that saves uses its own slot and erases it. (`test_the_tests_do_not_use_the_players_slot`)
11. **The text format round-trips.** Any board, in any position, written out and read back is the same board. (`test_a_board_survives_the_round_trip_in_any_position`)
12. **Nothing is told by colour alone.** Crates and their marks share a shape, plates and gates share a number of pips, teleporter pairs differ in pattern. No test can check this; a reviewer must.
13. **All sound goes through the `SoundBank`.** A bare `AudioStreamPlayer` sounding when a headless run quits fails `tools/smoke.sh`. (`test_every_sound_the_game_plays_is_registered`)
14. **Every action is bound on keyboard and pad.** (`test_every_action_is_bound_on_the_keyboard_and_on_a_pad`)
15. **Art and sound are generated**, by the `@project("games/shift")` function in `tools/gen_assets.py`, never drawn or recorded by hand. `test_assets.gd` pins the frame layout the view relies on.
16. **Level files ship in exports.** A `.txt` is not an imported resource; `export_presets.cfg` names `levels/*.txt` in every preset's `include_filter`. (`test_the_level_files_are_named_in_every_export_preset`)

## Recipes

### Add or change a level

See "Adding a level" in the [README](README.md). The short version: draw it, run `tools/solve_levels.gd` on the draft with `--analyse`, copy par and the solution into the header, verify. A changed level needs its par and solution re-derived the same way; the suite fails loudly if they are stale.

What makes a level worth shipping, from making these:

- **One idea.** "Brake" is "use a crate to stop yourself on the ice" and nothing else. If you cannot say the idea in a sentence, the level is filler.
- **Dead ends.** `--analyse` reports the share of reachable positions that can no longer be finished. Every shipped level small enough for the tool to walk is above 40%. Near zero means no move in it is wrong.
- **Small.** Keep a level within 14 by 11 cells (the view draws nothing smaller than 16 pixels a cell) and its search within a few hundred thousand positions, or the par check in the suite, and the in-game hint, will outgrow their budgets. `test_par_is_the_true_minimum_on_every_level` fails when one does.
- **Tight rooms beat open ones.** An open floor multiplies positions without adding decisions.

### Add a kind of floor

1. Add it to `Puzzle.Kind` and decide what it does to something *entering* it. Entry rules go in `_can_enter()`; what happens on arrival goes in the loops in `_push()` and `_settle_mover()`. Keep to the two rules: all or nothing, gates read once.
2. Give it a symbol in `LevelBuilder` (`_set_floor()` and `_floor_symbol()`), and add the symbol to the table in the class comment, the README, and `test_the_symbol_table_has_no_character_meaning_two_things`.
3. If it changes with the position (like a pit or a gate), it is state: it must be in the snapshot bytes, or undo and the solver will both be wrong.
4. Draw it in `tools/gen_assets.py` (shape as well as colour) and place it in `BoardView._build_cell()`; if it changes, refresh it in `_refresh_fixtures()`.
5. Test it in `test_puzzle.gd`: the plain case, each refusal, and its meeting with ice, pits, gates and teleporters. Add it to the cases in the undo test and to `test_it_solves_through_every_mechanic`.
6. Then make levels that need it.

### Change what a move looks or sounds like

`Puzzle.move()` leaves a report in `last_report` (who went from where to where, through which teleporter, whether a crate fell or came home). `BoardView.play_move()` is the only reader. Add a field to the report rather than have the view work something out from the board. Sounds are registered in `Level.SOUNDS` and generated in `tools/gen_assets.py`.

### Change the solver

It is a plain breadth-first search over `Puzzle.snapshot()` bytes, pruned only by `Puzzle.is_dead()`. Anything cleverer must still return a *shortest* solution, or par stops being par: `test_no_shorter_answer_exists_than_the_one_it_gives` and the whole-campaign par check are the guard. Measure with `tools/solve_levels.gd`, which prints positions and milliseconds per level.

### Regenerate the art

```bash
python3 tools/gen_assets.py shift
```

CI fails if the committed files differ from a fresh run. Commit the `.import` sidecars Godot writes for new files.

## Known gaps

- **The hint and the stuck warning have a budget.** On the three largest levels (Night Shift, Three Bins, Grand Shift) a position well off the stored solution can be "too far ahead to see", and a dead board there may go unreported. The game says it does not know; it does not guess.
- **The cheap dead-board test only knows about crates wedged against walls** and crates spent on pits. Everything subtler waits for the search.
- **Stars count moves only.** Pushes are shown in the HUD and hints on the solved panel, but neither affects a rating.
- **No level editor.** Levels are edited as text and checked with the tool.
- **Prompts name keyboard keys** with the pad button beside them; they do not switch to pad glyphs when a pad is in use.
- **No music**, only effects.

## Where this should go next

- **More levels per wing**, especially middling ones: the step from each wing's second level to its third is steep.
- **A push-optimal par** beside the move-optimal one, and a second set of stars for it.
- **A better search for hints** on large boards: searching over pushes with the mover's reachable region normalised would cut positions by an order of magnitude, as long as the answer is still converted back to a shortest sequence of moves.
- **A level editor** in the game, with the solver running on the draft as it is drawn.
- **Replays**: a solved level's moves are already a string; playing back the player's best beside par would cost little.
