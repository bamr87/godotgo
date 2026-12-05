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
| `SaveSystem` versioned slots, refusal of newer schemas, corrupt-file fallback | orb-run, leap, swarm, shift, cascade | `framework/tests/unit/test_save_system.gd` |
| `ObjectPool` acquire/release, prewarm, caps, lifecycle callbacks, orphan cleanup | orb-run, swarm, cascade | `framework/tests/unit/test_object_pool.gd` |
| `StateMachine` enter/exit ordering, `time_in_state`, unknown-state refusal | orb-run, leap, swarm, cascade, shellkeep | `framework/tests/unit/test_state_machine.gd` |
| `Rng` determinism, saved state, weighted picks | orb-run, swarm, cascade, shellkeep | `framework/tests/unit/test_rng.gd` |
| `TextGrid` parsing, padding, bounds, mutation, round-trip | orb-run, leap, shift, cascade | `framework/tests/unit/test_text_grid.gd` |
| `Shake` trauma that is bounded, decays to exactly zero, travels smoothly and repeats from a seed | swarm, leap, orb-run, shift, cascade | `framework/tests/unit/test_shake.gd` |
| `SoundBank` polyphony, the retrigger limit, counts a test can assert, never cutting a busy voice, silent when headless | swarm, leap, orb-run, shift, cascade | `framework/tests/unit/test_sound_bank.gd` |
| `Fx` bursts and popups that free themselves; punches and flashes that always return to rest | swarm, leap, shift, cascade | `framework/tests/unit/test_fx.gd` |
| `MaterialMakerLoader`, including packed ORM channel splitting | orb-run | `framework/tests/unit/test_material_maker_loader.gd` against generated fixtures, and `games/orb-run/tests/unit/test_assets.gd` against a real 2048 px export |
| `DebugOverlay` self-built UI, F3 toggle, session readout | the templates and every game | `framework/tests/unit/test_debug_overlay.gd` |
| `GodotGoTest` helpers: physics frames, signal recording, floors, skips | every suite | every suite |
| `GodotGoTest.fast_forward`: more game time per real second at an unchanged physics step, restored after each test | swarm, leap, orb-run | `framework/tests/unit/test_fast_forward.gd` |

## Game feature to the test that proves it

| Feature | Game | Proven by |
| --- | --- | --- |
| An exit gated on the objective, then a second act: the last orb starts a rising hazard and the round is won only at the gate | orb-run | `test_game.gd`, `test_sector.gd` |
| One rule for every hit: a time penalty, a return to the checkpoint, a grace period, and a loss once the checkpoint is under the hazard | orb-run | `test_game.gd`, `test_sector.gd` |
| 3D controller: coyote time, a second jump, a dash that suspends gravity, air momentum, landing speed sampled before `move_and_slide` | orb-run | `test_player.gd` on a real physics floor |
| Sectors written as text through `TextGrid` and built into merged slabs and machinery, with a named error for a bad file | orb-run | `test_sector_def.gd`, `test_sector_builder.gd` |
| Every shipped sector proven finishable from its text and the player's own numbers: reach, a collecting order, and an escape that stays above the hazard | orb-run | `test_sector_validator.gd` |
| The validator never accepting a move the controller cannot make | orb-run | `test_traversal.gd` makes the hardest accepted moves with real physics and nothing but button presses |
| Turrets on a `StateMachine` firing from a capped `ObjectPool`; platform, laser and panel motion as pure maths | orb-run | `test_entities.gd`, `test_sector.gd` |
| Medals, best times and unlocks saved | orb-run | `test_progress_store.gd` |
| 2D controller: run, variable jump, coyote time, jump buffer, wall slide and wall jump, one air dash per airtime | leap | `test_hero.gd` on a real physics floor |
| ASCII levels merged into collision rectangles, with each tile chosen by its neighbours | leap | `test_level_builder.gd` |
| Each element's rule: springs, crumbling blocks, one-way planks, keys and doors, stomp or be hurt, one-shot versus re-arming triggers | leap | `test_elements.gd` |
| A heart budget with checkpoints, and a flag that is never gated on coins | leap | `test_game.gd`, `test_level.gd` |
| Every shipped level proven finishable from the hero's own tuning, and refused once broken | leap | `test_level_validator.gd` |
| The running game agreeing with that proof | leap | `test_playthrough.gd`: a bot finishes level 1, and the spring cliff, the dash gap, the crystal chain and the ceiling slot are cleared with real physics |
| `AnimatableBody2D` platform paths as maths, and a camera that follows, looks ahead and stays inside the level | leap | `test_camera_and_platform.gd` |
| Per-level records that only improve, and the unlock order | leap | `test_records.gd` |
| A build as pure maths: every upgrade at every rank with no scene, and seeded card draws that never offer a maxed upgrade | swarm | `test_loadout.gd`, `test_upgrades.gd` |
| Waves bought from a budget and reproducible from a seed, with bosses on waves 5 and 10 | swarm | `test_wave_planner.gd`: planning wave N directly equals planning 1 to N |
| State-machine enemies (chase, lunge, ranged, bomb) and bosses whose phases are their states | swarm | `test_enemy.gd`, `test_boss.gd` |
| Three pools with hard ceilings under real load: player bullets, enemy bullets and experience shards | swarm | `test_projectiles.gd`, `test_arena.gd` |
| A level-up as `pause()`, a choice and `resume()`; the combo; the hull as the failure budget | swarm | `test_game.gd` |
| A whole round played by a bot to a win (ten waves, both bosses) and to a loss | swarm | `test_arena.gd` in the real main scene, fast-forwarded |
| The five best runs saved | swarm | `test_score_store.gd` |
| A pure-logic core: pushing, ice, pits, plates and gates, one-way tiles, teleporters, coloured crates and how they interact, with exact undo and redo | shift | `test_puzzle.gd` |
| No physics node anywhere in the project | shift | `test_level.gd` asserts the scene contains no `CollisionObject2D` |
| A solver that finds a shortest solution, proves a board unsolvable and respects its budget, and whose hint is the first move of a shortest path | shift | `test_solver.gd` |
| All 24 levels replaying their stored solution in exactly par, with par confirmed by a fresh search | shift | `test_campaign.gd` |
| A stuck board told to the player instead of ending the round | shift | `test_game.gd`, `test_level.gd` |
| Saved best moves and stars that only improve | shift | `test_progress_store.gd` |
| Flood-filled groups, gravity and the column slide applied in one pass | cascade | `test_board.gd` against boards written as lines of ASCII |
| Special tiles earned by big groups, each blast shape, chains and their multiplier, stone and ice | cascade | `test_board_specials.gd` |
| Animation phases that also lock input (popping, blasting, falling, rising), and tile views reused across every board | cascade | `test_board_view.gd` asserts the uncapped pool creates nothing extra over all sixteen levels |
| Objectives sized from the board, the objective counter as a threshold, a move budget and banking | cascade | `test_objective.gd`, `test_game.gd` |
| Every Journey level beatable | cascade | `test_solver.gd` replays a stored solution for each to three stars through the real session |
| Surge rows as a pure function of seed and index, so a seed replays a run | cascade | `test_surge.gd` |
| Saved bests, stars, unlocks and the Surge table | cascade | `test_score_store.gd` |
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

## Sound and the smoke stage

Godot reports any sound that is still playing when a headless run quits as leaked objects (`N ObjectDB instances were leaked at exit`: an `AudioStreamPlayback` per voice and the stream behind it). `tools/smoke.sh` fails on every warning, so a game with a bare `AudioStreamPlayer` sounding 120 frames after boot fails the gate, and whether it does depends on timing. This was measured, not guessed: a sound playing at quit leaked in eight runs of eight, through the framework or without it.

The framework's `SoundBank` is the fix. With no display it is `silent`: it accepts and counts every sound and starts none, so the games may make noise from their first frame, tests can still assert `play_count(&"hurt") == 1`, and nothing is left playing. `framework/tests/unit/test_sound_bank.gd` pins the default. The test runner also waits a quarter of a second before quitting, because a playback stopped by freeing its player is retired by the audio thread a few mix cycles later and headless frames take no time at all.

## Known noise

Godot's dummy (headless) renderer sometimes prints `N RID allocations of type 'N13RendererDummy...DummyShader' were leaked at exit` when particle or shader materials are still alive at quit. It is nondeterministic, does not happen with a real renderer, and is the only line `tools/smoke.sh` tolerates. Everything else fails the run.
