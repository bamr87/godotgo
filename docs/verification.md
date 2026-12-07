# Verification: what proves the framework works

> The matrix that maps every framework, game and toolchain feature to the test that proves it, plus how to run everything and the known harmless noise.

The sample games are not decoration. Each one puts a different part of the framework on the critical path of something playable, so a green run is evidence that the framework, the toolchain and the integrations actually work rather than merely compile.

Everything below runs against the Godot release pinned in `tools/lib.sh` (currently 4.7.2). `tools/install_godot.sh` puts that exact build in `.godot-bin/`, the image build receives the same version, and the CI action reads it from the same variable, so "it passes on my machine" and "it passes in CI" mean the same engine.

## Run everything

```bash
tools/install_godot.sh                       # the pinned engine, first run only
tools/verify.sh                              # check + test + smoke, every project
tools/verify.sh leap                         # one project
tools/docker.sh verify                       # the same, in the container CI uses
tests/test_cli.sh                            # the tools' command line alone; no Godot needed
python3 tools/gen_assets.py && git diff --exit-code   # assets are reproducible
python3 -m unittest discover -s tests -v     # the generators' own tests, no Godot needed
WITH_EXPORT_TEMPLATES=1 tools/docker.sh build && tools/docker.sh export orb-run
```

`ci.yml` discovers the project list at run time and verifies each one in parallel in the container, then separately checks that regenerating every asset produces the bytes that are committed. Beside those jobs, its `standard` job calls the fleet's shared gate (bamr87/bamr87 `standard-ci.yml@v2`), which runs the tests in `tests/` on every push and pull request, documentation-only ones included.

## The stages

| Stage | Command | What it proves |
| --- | --- | --- |
| pins | `tools/verify.sh` | Every place that names the engine — both Dockerfiles, compose, and each project's `config/features` — still agrees with `GODOTGO_GODOT_VERSION`, an installed Godot AI addon matches `GODOTGO_GODOT_AI_VERSION`, and no `project.godot` references an autoload or editor plugin that is not on disk. Those are copies and generated lines; unchecked, they go stale. |
| check | `tools/check.sh [project] [file ...]` | Godot imports the project, then loads every script, scene and resource inside a live `SceneTree`, so autoloads resolve, `class_name` lookups work, and broken `ext_resource` paths or wrong `load_steps` fail loudly. Then gdlint and `gdformat --check`. |
| test | `tools/test.sh [project] [filter]` | The headless suites. A project with no tests **fails**, because an empty suite is indistinguishable from a passing one. |
| smoke | `tools/smoke.sh [project]` | Boots each game's main scene without a window and fails on any error or warning, requiring the `[godotgo] session start` line that `Session.start()` prints. |

## Framework feature to the test that proves it

| Framework piece | Used by | Proven by |
| --- | --- | --- |
| `Session` round lifecycle, one-shot `objective_reached`, throttled `time_changed`, terminal win/lose | every game | `framework/tests/unit/test_session.gd`, plus each game's `test_game.gd` |
| Autoload wiring (`Game` extends `Session`) | every game | `games/orb-run/tests/unit/test_assets.gd` asserts the setting and that `Game` is a `Session` |
| `SaveSystem` versioned slots, refusal of newer schemas, corrupt-file fallback | shift, cascade | `framework/tests/unit/test_save_system.gd` |
| `ObjectPool` acquire/release, prewarm, caps, lifecycle callbacks, orphan cleanup | swarm, cascade | `framework/tests/unit/test_object_pool.gd` |
| `StateMachine` enter/exit ordering, `time_in_state`, unknown-state refusal | swarm, cascade, shellkeep | `framework/tests/unit/test_state_machine.gd` |
| `Rng` determinism, saved state, weighted picks | swarm, cascade, shellkeep | `framework/tests/unit/test_rng.gd` |
| `TextGrid` parsing, padding, bounds, mutation, round-trip | leap, shift, cascade | `framework/tests/unit/test_text_grid.gd` |
| `MaterialMakerLoader`, including packed ORM channel splitting | orb-run | `framework/tests/unit/test_material_maker_loader.gd` against generated fixtures, and `games/orb-run/tests/unit/test_assets.gd` against a real 2048 px export |
| `Parallax` layers built from data: repeat size equal to the drawn tile, enough copies for the widest zoom, a fill under a horizon, refitted when the viewport grows | leap, swarm | `framework/tests/unit/test_parallax.gd`, which pans a real zoomed-out `Camera2D` across the world and asserts the copies cover the view at every step, runs the same sweep one copy short to prove the check can fail, and, wherever a renderer exists (it skips headless), reads real frames to prove the renderer's uneven split of copies that the sweep relies on |
| `DebugOverlay` self-built UI, F3 toggle, session readout | template, leap | `framework/tests/unit/test_debug_overlay.gd` |
| `GodotGoTest` helpers: physics frames, signal recording, floors, skips | every suite | every suite |

## Game feature to the test that proves it

| Feature | Game | Proven by |
| --- | --- | --- |
| 3D character controller: gravity, jump, coyote time, sprint, landing speed sampled before `move_and_slide` | orb-run | `test_player.gd` on a real physics floor |
| `Area3D` pickups, an exit gated on the objective, per-instance materials | orb-run | `test_orb.gd`, `test_exit_portal.gd` |
| Full 3D round: collect, gate, win, timeout, respawn, restart | orb-run | `test_level.gd` |
| 2D controller: acceleration, friction, air control, heavier fall, jump buffer | leap | `test_hero.gd` |
| ASCII levels merged into single collision runs per row | leap | `test_level_builder.gd`, including that the shipped level has a spawn, a goal and ground |
| One-shot versus re-arming triggers | leap | `test_triggers.gd` |
| A life budget, hazards, pits, and a goal that is not gated on collectibles | leap | `test_game.gd`, `test_level.gd` |
| `AnimatableBody2D` platform path and phase offset | leap | `test_moving_platform.gd` |
| A parallax night behind the level: stars, drifting clouds, mountains and hills, each nearer layer scrolling faster, and land that reaches the bottom of the screen however far the hero falls | leap | `test_level.gd` |
| Pooled bullets with a hard ceiling, state-machine enemies, waves reproducible from a seed | swarm | `test_bullet.gd`, `test_enemy.gd`, `test_wave_planner.gd`, `test_arena.gd` playing a full round to a win and to a loss |
| The wave counter never drifting from the enemies actually on the field | swarm | `test_arena.gd` clears the field mid-round and spawns into a live wave, asserting the ladder still advances |
| Parallax with no camera: two starfields tiling both ways, the near one drifting faster, clipped to the arena floor | swarm | `test_arena.gd`, `test_assets.gd` |
| Corner deadlock ending the round instead of stranding it | shift | `test_puzzle.gd`, `test_level.gd` |
| A pure-logic puzzle core with undo, corner-deadlock detection and no physics node anywhere | shift | `test_puzzle.gd`, and `test_level.gd` asserting the scene contains no `CollisionObject2D` |
| Levels proven solvable by replaying a stored solution | shift | `test_level_builder.gd` plays a move string through each shipped level |
| Saved per-level best move counts | shift | `test_progress_store.gd` |
| Flood-filled groups, gravity and the column slide applied in one pass | cascade | `test_board.gd` against boards written as two lines of ASCII |
| A pop animation that also locks input, so no pop can land on a cell the rules have already vacated | cascade | `test_board_view.gd`, `test_level.gd` refusing a second pop until the board settles |
| Tile sprites reused across every board instead of reallocated | cascade | `test_board_view.gd` asserts the pool creates nothing extra after rendering all five levels |
| The objective counter used as a threshold rather than an ending | cascade | `test_game.gd`: the target is announced once and the round plays on until the board jams |
| Levels that are either an ASCII file or a seed, both rebuilding identically | cascade | `test_level_builder.gd`, and `test_level.gd` restarting a seeded board |
| Saved per-level best score, biggest group and perfect clears | cascade | `test_score_store.gd` |
| A shell that behaves like bash: quoting, variables, wildcards, pipes, redirection, exit codes and about thirty commands with their real error messages | shellkeep | `test_shell.gd`, `test_shell_files.gd`, `test_shell_text.gd`, `test_shell_procs.gd` against a hand-built filesystem |
| Owners and permission bits that decide what the hero may read, enter, change or run, with `sudo` as the way round them | shellkeep | `test_vfs.gd`, `test_shell_files.gd`, `test_shell.gd` |
| A dungeon that is a text manifest, shipped winnable | shellkeep | `test_dungeon.gd` loads `dungeon/keep.txt`; `test_game.gd` wins it by typing the walkthrough and checks each quest falls to the command that teaches it |
| A whole game playable with no scene, and one way to lose that is a rule rather than a timeout | shellkeep | `test_game.gd` through `Game.run_line()`: the crown cannot be taken early or with a forged sigil, and destroying a vital file ends the round |
| What a room shows decided as data, then drawn | shellkeep | `test_room_scene.gd` with no scene; `test_room_view.gd` on the built room (nothing shown before `ls`, dotfiles after `ls -a`, doors sealed until `cd`, PIDs after `ps`) |
| A first-person room whose doors are found by arithmetic, not physics areas | shellkeep | `test_room_layout.gd`, `test_room_view.gd` (a touch fires once and survives the room being redrawn) |
| Two keyboard modes that never leak into each other | shellkeep | `test_main.gd` sends real key events: letters type at the prompt and walk away from it; `test_player.gd` on a physics floor |
| An engine-neutral core that can be rebuilt elsewhere and checked | shellkeep | `test_port_kit.gd`: the committed `port/*.json` match a fresh export, the transcript replays exactly from the JSON alone, and no engine-free file uses the engine |

## Toolchain and integration

| Piece | Proven by |
| --- | --- |
| Multi-project tooling | `tools/verify.sh` resolving `framework`, a game slug, several names, or none at all |
| Command line | `tests/test_cli.sh`, in `tools/verify.sh`'s `pins` stage: every script's `-h`/`--help` prints its usage without starting Godot, Docker or a download; an unknown option or an option missing its value exits 2 instead of hanging or being taken for a project or a filter; `export.sh` writes to and checks the same path. It runs the scripts from a scratch copy with stand-in engines, under bash 3.2 and 5. It caught three option parsers that looped forever on a missing value, `install_godot.sh --help` starting a download, and `test.sh --help` running every suite. |
| Version-pin guard | Editing a Dockerfile and a `config/features` to a stale version and watching `tools/verify.sh` name both files and stop before the check stage |
| Dangling-reference guard | Godot AI writes a `_mcp_game_helper` autoload into a tracked `project.godot` while its own tree is gitignored. Committing that line breaks the project for everyone who never installed it; the guard caught exactly that during the integration. Enabling is now scoped to an editor session, and a wire/unwire round trip leaves `project.godot` byte-identical. |
| Optional-dependency isolation | Moving `vendor/godot_ai` away and re-running `tools/check.sh` and `tools/test.sh`: everything passes and the validator test skips, so the framework behaves identically without the addon |
| MCP tool specs | `framework/tests/unit/test_mcp_bridge.gd` builds the five published tools and runs them through **Godot AI's own** `McpCustomToolSpec.validate()`, so a budget or naming rule we have not noticed fails at the gate instead of vanishing from a dock |
| Scaffolder | `tools/new_game.sh` runs check, test and smoke before it returns, and refuses to finish otherwise |
| Empty-suite guard | Scaffolding a project, deleting its tests, and watching `tools/test.sh` fail with `no tests found` |
| Script-fault guard | A test calling a method that does not exist reports `ok` for its own assertion, and `tools/test.sh` still fails the run on the `SCRIPT ERROR`. This caught a stale call left in Orb Run by the migration onto the framework. |
| Deterministic assets | Regenerating every asset and diffing against the committed bytes, enforced in CI. `tests/test_tools.py` also runs the generator twice into empty scratch roots and requires both runs to match each other and the committed files byte for byte, so a generator that stops being deterministic (an unseeded random, a timestamp) is reported as that rather than as a stale commit. |
| Generated docs | `tests/test_tools.py` requires `tools/docs_index.py --check` to pass on the checkout, and proves that it and `tools/gen_framework_api.py --check` fail on a scratch copy where a document or a doc comment changed without regenerating. Whether the committed API reference is current stays the advisory warning in `tools/verify.sh`'s `pins` stage, because the Claude workflows cannot run that generator yet. |
| Docker toolchain | The same check, test and smoke commands passing inside `godotgo-tools:local` |
| Engine export | All four games exported with `tools/docker.sh export <game>` and booted headless, each printing its session line with the right objective count. This caught text levels being stripped from builds: `.txt` files are not imported resources, so `export_filter="all_resources"` left them out and the exported platformer loaded an empty map. The presets now name them in `include_filter`. |
| Edit hook | Every `.gd`/`.tscn`/`.tres` Claude writes is loaded by the owning project's Godot before Claude continues; it caught several errors while this workspace was built |
| MCP servers | Probed over stdio: version, project info, and `run_project` plus `get_debug_output` returning a game's log from inside the container |
| Claude driver | `tools/claude.sh review leap` found real defects, including a level with no goal flag and an empty test directory that was making verification falsely green |
| Reviewer subagent | Reviews of the two agent-built games found five real defects in the puzzle (a board could be made unsolvable with nothing detecting it, and a level could win itself while loading) and an invariant hole in the shooter (removing enemies without killing them stranded the wave counter, so the round could be neither won nor lost). All are fixed and covered by tests. |
| Subagents | `godot-qa` and `gdscript-reviewer` both run against this workspace |

## Known noise

Godot's dummy (headless) renderer sometimes prints `N RID allocations of type 'N13RendererDummy...DummyShader' were leaked at exit` when particle or shader materials are still alive at quit. It is nondeterministic, does not happen with a real renderer, and is the only line `tools/smoke.sh` tolerates. Everything else fails the run.
