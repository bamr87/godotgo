# Contributing to Cascade

> How to change, extend and improve Cascade: the gate, the rules that must keep holding, a recipe for each kind of change, and where the game should go next.

Cascade lives in the GodotGo workspace, so the workspace's rules come first: [AGENTS.md](../../AGENTS.md) for conventions and commands, [docs/authoring-games.md](../../docs/authoring-games.md) for how every game here is shaped, and [docs/constitution.md](../../docs/constitution.md) above both. This file adds what is particular to this game. Read the [README](README.md) first for how it plays and how the scripts divide the work.

## The loop

```bash
tools/install_godot.sh             # once: the pinned engine
tools/run.sh cascade               # play it
tools/verify.sh cascade            # the gate: load check, lint, format, tests, smoke boot
tools/test.sh cascade specials     # only suites or tests whose name matches
python3 tools/gen_assets.py cascade
```

A change is done when `tools/verify.sh cascade` passes, the recorded solutions are regenerated if it touched a level or a board rule (below), and the README and this file still say what the code does.

Lint and format run only when gdtoolkit is installed (`python3 -m venv .venv && .venv/bin/pip install "gdtoolkit==4.*"`). Without it `tools/check.sh` says `gdlint skipped` and still reports OK, while CI runs both, so install it before trusting a green run.

## Rules that must keep holding

Each of these is enforced by a test, named so you know what failed and why.

1. **Every rule lives in `Board`, and `Board` touches no node.** `board.gd`, `pop_result.gd`, `objective.gd`, `solver.gd`, `surge.gd` and `level_builder.gd` extend `RefCounted`. A rule that needs a scene is in the wrong file. (`test_board.gd`, `test_board_specials.gd`: every rule on a board of a few characters)
2. **A pop resolves completely before anything falls, and nothing matches by itself afterwards.** A chain is the group, then each special it caught, then each special those blasts caught. (`test_a_blast_that_catches_a_special_sets_it_off_and_each_link_pays_more`)
3. **The preview is the pop.** `Board.preview()` runs the real pop on a copy, and the HUD prints that result, so the readout cannot promise what the pop does not pay. (`test_the_preview_never_promises_more_than_the_pop_pays`)
4. **`settle()` is one pass.** A tile is told its final cell once, fall and slide together. (`test_settle_does_the_fall_and_the_slide_in_one_pass`)
5. **The view's states are the input lock.** No pop is accepted until the view is idle. (`test_a_second_pop_is_refused_until_the_board_has_settled`)
6. **The view's bookkeeping is exact.** After any animation the tiles on screen are the board's, without a redraw to paper over a slip: `BoardView.resyncs` stays 0. (`test_board_view.gd`)
7. **The tile pool is uncapped and reused.** Drawing every level creates no tile beyond what the largest needs. (`test_the_pool_is_reused_across_every_level`)
8. **Every Journey level can be beaten by following hints, and has a three-star line on record.** The line is replayed through the real `Game` session. (`test_following_the_hints_beats_every_level`, `test_every_recorded_solution_earns_three_stars_in_the_real_session`)
9. **Levels and Surge rows rebuild identically from their seed.** (`test_generated_levels_rebuild_identically`, `test_a_row_is_a_pure_function_of_seed_and_index`)
10. **Surge cannot jam.** A Surge board with nothing to pop is fed a row at once. (`test_a_surge_board_with_nothing_to_pop_is_fed_at_once`)
11. **The game boots with a session started.** The title screen sits over a paused round, because `tools/smoke.sh` waits for the session line. (`test_the_game_boots_with_a_session_started_and_paused_behind_the_title`)
12. **Every sound goes through the `SoundBank`.** A bare `AudioStreamPlayer` still sounding when a headless run quits fails the smoke gate.
13. **Every action has a key and a gamepad binding, and the pointer is followed from its events, never polled.** (`test_every_action_is_bound_to_a_key_and_to_a_gamepad`; the scene tests click by sending events)
14. **Tiles differ by shape as well as colour**, and a special keeps its colour's glyph. (`test_the_five_colours_differ_in_shape_not_only_in_hue`)
15. **Tests never touch the player's save.** Each suite uses its own slot and erases it. (`test_the_game_and_the_tests_use_different_slots`)

### Regenerating the solutions

```bash
tools/godot.sh --headless --path games/cascade --script res://tools/solve_levels.gd -- --write
```

Run it after changing a level, an objective, the move bonus or any board rule, and commit `tests/solutions.txt`. It also prints suggested star thresholds: the third star is nine tenths of the best line the search found. If a rule change moved them, copy the new numbers into `LevelBuilder.LEVELS`.

## Recipes

### Add or change a level

See "Adding a level" in the [README](README.md). The short form: add the entry, run the solver, set the objective so the greedy bot wins, copy the stars, `--write`, verify.

### Add a special

1. Add the kind to `Board.Kind`, decide when a group leaves it in `Board.special_for()`, and give it a shape in `Board._shape_for()`. If it has a colour and should join groups, add it to `joins_groups()`; add it to `is_special()` either way.
2. Give its link a name in `PopResult` and set it in `Board._detonate()`.
3. Give it a symbol in `LevelBuilder` (both `value_for` and `symbol_for`, so it round-trips), a texture in `TileArt` and `tools/gen_assets.py`, a name in `TileArt.special_name()`, and a sound and a shake in `Level._on_link_started()`.
4. Test its blast shape on the smallest board that shows it, that a blast sets it off, and that it sets off what it catches (`test_board_specials.gd`).
5. Regenerate the solutions: a new special changes what the search can find.

### Add a blocker

A blocker is a kind that `joins_groups()` refuses. Decide what a hit does to it in `Board._hit_blocker()` (stone is removed; ice becomes its tile), make `Board._blast()` route it there, and give it a symbol, a texture and a particle colour. If a hit should count towards an objective, add a counter to `PopResult` and read it in `Objective.gain()`.

### Add an objective type

Add the constant to `Objective` and to `Objective.TYPES`, size its target in `from_dict()`, count it in `gain()` and word it in `describe()`. The level tests then require at least one level to use it.

### Tune Surge

Every number is a constant at the top of `scripts/surge.gd`: the starting interval, the floor, the speed-up per row, when stones, ice and the fifth colour arrive, and what a chain freezes. `test_surge.gd` asserts their consequences, not their values, so tuning should not break it.

### Change the art or the sound

Edit the `_cascade_*` helpers and the `@project("games/cascade")` function in `tools/gen_assets.py`, run `python3 tools/gen_assets.py cascade`, and commit the files with their `.import` sidecars. Tiles are 20 pixels square and are drawn at two or three times that; keep it a whole multiple.

## Known gaps

- The screenshot driver (`.claude/skills/run-godotgo/drive.sh`) reaches the title, the map and a level with `click:`, `tap:ui_accept` and the cursor actions, but a chain mid-blast, the result panels and a tall Surge board need a script that drives `Level` directly.
- Surge has no way to type in a seed; a run is replayed only from its own results panel.
- The beam search is a good player, not a perfect one. A three-star threshold is nine tenths of the best line *it* found, so a better line may exist and a level's third star may be easier than it looks.
- Stars are score-only. Nothing rewards a long chain or an untouched special for its own sake.
- Sound has been checked by count and by waveform, never by ear.

## Where next

- A daily Surge seed with its own table.
- An undo for the last Journey move, which the pure `Board` makes cheap: keep the previous board and restore it.
- More blockers that change what a blast means: a crate that needs two hits, a tile that a blast spreads instead of clearing.
- Idle shimmer on specials, and a trail on tiles that fall a long way.
