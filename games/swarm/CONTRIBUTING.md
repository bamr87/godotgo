# Contributing to Swarm

> How to change, extend and improve Swarm: the gate, the rules that must keep holding, a recipe for each kind of change, and where the game should go next.

Swarm lives in the GodotGo workspace, so the workspace's rules come first: [AGENTS.md](../../AGENTS.md) for conventions and commands, [docs/authoring-games.md](../../docs/authoring-games.md) for how every game here is shaped, and [docs/constitution.md](../../docs/constitution.md) above both. This file is what is particular to Swarm.

## The loop

```bash
tools/run.sh swarm              # play it
tools/verify.sh swarm           # the gate: load check, lint, format, tests, smoke boot
tools/test.sh swarm loadout     # only suites or tests whose name matches
python3 tools/gen_assets.py swarm   # after changing a sprite or a sound
```

A change is done when `tools/verify.sh swarm` passes and the README and this file still say what the code does. Lint and format run only when gdtoolkit is installed; without it `tools/check.sh` says `gdlint skipped` and still reports OK, while CI runs both.

## Rules that must keep holding

Each is enforced by a test, named so you know what failed and why.

1. **Rules live in the session and need no scene.** Waves, hull, combo, experience and the card choice are all in `scripts/game.gd`, and the build's numbers in `scripts/loadout.gd`. A rule that needs a node reference is in the wrong place. (`test_game.gd`, `test_loadout.gd`)
2. **A level is dealt on the tick, never mid-step.** `add_xp()` only counts; `deal_pending()` pauses, and `tick()` calls it. Pausing inside a physics step makes the session refuse a kill that lands later in the same step, and a refused kill is a wave that can never clear. (`test_a_kill_in_the_same_step_as_a_level_is_still_counted`)
3. **The wave counter never drifts from the field.** Anything put on the field after a wave opens goes through `reinforce_wave()` *before* the kill that caused it is banked; anything removed without dying goes through `forget_wave()`. (`test_a_dead_splitter_leaves_mites_and_the_wave_knows_about_them`, `test_clearing_the_field_mid_wave_still_lets_the_ladder_advance`)
4. **The round can be won.** A bot climbs all ten waves and both bosses in the real scene. It plays with the hull locked: it proves the ladder, not its own dodging. (`test_a_bot_climbs_all_ten_waves_and_both_bosses_to_a_win`)
5. **A seed replays.** The same seed plans the same waves in any order and deals the same cards. (`test_planning_a_wave_directly_matches_planning_up_to_it`, `test_the_same_seed_deals_the_same_cards_every_run`)
6. **Pools have ceilings and a fight does not allocate.** (`test_a_sustained_burst_never_allocates_and_never_exceeds_the_cap`, `test_the_enemy_bullet_pool_has_a_hard_ceiling`)
7. **Nothing leaves the tree during a physics flush.** Bullets are released deferred, explosions are queued for the next step, a splitter's brood is spawned deferred. A body added or removed from inside `body_entered` is an engine error.
8. **All sound goes through the `SoundBank`.** A bare `AudioStreamPlayer` still sounding when a headless run quits is reported as a leak and fails the smoke gate. (`test_sound_goes_through_a_bank_and_never_a_bare_player`)
9. **Every action is bound on keyboard or mouse and on a gamepad.** (`test_every_action_is_bound_on_keyboard_or_mouse_and_on_a_gamepad`)
10. **Tests never touch the player's board.** The arena's `score_slot` is an export; every test that ends a round points it at a slot of its own and erases it.

## Recipes

### Add an enemy kind

1. Draw it in the `_swarm` function of `tools/gen_assets.py` (a two-frame text sprite with `write_sheet`) and run `python3 tools/gen_assets.py swarm`.
2. Add `resources/<kind>.tres`, an `EnemyStats` with a unique `kind`, a `behaviour` and its numbers. A hand-written `.tres` needs a real uid from `tools/godot.sh --headless --path games/swarm --script res://addons/godotgo/tools/new_uid.gd`.
3. Add it to `roster` on the root node of `scenes/main.tscn`, and to `WavePlanner.ROSTER` with a cost, the wave it unlocks in and a weight.
4. Add its name to `KINDS` in `tests/unit/test_enemy.gd`. The suite then holds it to the same standard as the others, and `test_assets.gd` checks the scene carries it.

A kind that fights in a new way needs a new behaviour: a constant in `EnemyStats`, a branch in `Enemy._build_states()` and `_first_state()`, its state callbacks, and tests that step each transition by hand the way the dart's and the spitter's do.

### Add an upgrade

1. Add an entry to `Upgrades.CATALOG` (title, text, stack limit, weight) and a constant for its id.
2. Make it do something in `Loadout`: a new method, or a term in an existing one. If the arena has to act on it, read the number there (`_on_ship_fired`, `_apply_build`, or a new step in `_physics_process`).
3. Add an icon named after the id to the `icons` table in `tools/gen_assets.py`.
4. Test the number at one stack and at the limit in `test_loadout.gd`. `test_upgrades.gd` already checks the entry is complete and has an icon.

### Change a boss

A boss's attacks are a row per phase in `Boss.PATTERNS`: ring, fan, spiral and summon, each with its own interval. Its phase count is `phase_thresholds` on its stats. `test_boss.gd` counts what each pattern asks for.

### Change the difficulty

Wave size is `base_budget` and `budget_growth` on `WavePlanner`; what a kind costs and when it unlocks is `ROSTER`; how tough it is is its `.tres`. `tests/unit/test_wave_planner.gd` reads the numbers rather than repeating them, so it keeps passing.

## Testing

Enemy and boss tests step the `StateMachine` by hand with a fixed delta, so they do not depend on frame timing. Contacts are delivered by emitting an area's own `body_entered`, which is what the physics server does.

Tests that need game time to pass quickly call `_fast_forward(n)` in `test_arena.gd`, which raises `Engine.physics_ticks_per_second` along with `Engine.time_scale`. The time scale alone stretches each physics step instead of running more of them, and at 12x a bullet tunnels straight through its target.

## Known gaps

- **Nobody has listened to it.** The effects are generated and their levels were chosen by reading the generator, not by ear.
- **Balance is a first pass.** An unprotected bot that never dodges reaches the first boss with a full hull and dies to it. That is the intended shape, but the numbers have had no human play.
- **No hit-stop, no options screen, no rebinding.**
- **Pointer aim follows mouse-motion events.** A pointer that has not moved since the game started aims east until it does.
- **The upgrade cards cannot be reached by the screenshot driver** without levelling up; stage them from a script through `Game.add_xp()` and `Game.deal_pending()`.

## Where it should go next

- An endless mode after the Hive Core, with budgets that keep growing.
- Elite enemies: a rank-and-file kind with a modifier (shielded, fast, splitting) and a bigger shard.
- Upgrades that combine: a card that only appears once two others are held.
- A second arena with obstacles, which the enemy steering does not yet avoid.
- A daily seed, since a seed already replays a run exactly.
