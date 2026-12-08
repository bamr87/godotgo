# Contributing to Leap

> How to change, extend and improve Leap: the gate, the rules that must keep holding and the test behind each, a recipe for each kind of change, the known gaps, and where the game should go next.

Leap lives in the GodotGo workspace, so the workspace's rules come first: [AGENTS.md](../../AGENTS.md) for conventions and commands, [docs/authoring-games.md](../../docs/authoring-games.md) for how every game here is shaped, and [docs/constitution.md](../../docs/constitution.md) above both. This file adds what is particular to this game. Read the [README](README.md) first for what the game is.

## The loop

```bash
tools/run.sh leap               # play it
tools/verify.sh leap            # the gate: load check, lint, format, tests, smoke boot
tools/test.sh leap validator    # only suites or tests whose name matches
python3 tools/gen_assets.py leap   # after changing the art or sound in tools/gen_assets.py
```

A change is done when `tools/verify.sh leap` passes and the README and this file still say what the code does. Lint and format run only when gdtoolkit is installed; without it `tools/check.sh` says `gdlint skipped` and still reports OK, while CI runs both.

## Rules that must keep holding

Each is enforced by a test, named so a failure says what broke.

1. **Every shipped level is proven finishable** with the hero's live tunables: the flag, every key, every checkpoint and all three gems. (`test_level_validator.gd::test_every_shipped_level_is_proven_finishable`)
2. **The proof follows the hero, not a copy of it.** The validator reads `Hero.tuning()` and a real `Spring`'s launch speed. A jump retuned too low must fail a level that passed. (`test_retuning_the_jump_too_low_breaks_a_level_that_passed`, `test_a_shipped_level_fails_when_the_jump_is_retuned_too_low`)
3. **The proof never promises more than the hero has.** The model's jump is no higher and no longer than the real one. (`test_the_model_never_promises_more_than_the_hero_has`, `test_hero.gd::test_a_held_jump_rises_as_high_as_the_validator_says`)
4. **One wall alone cannot be climbed; two can.** The wall jump's control lock is what guarantees it, and the level gating in levels 3, 5 and 6 depends on it. (`test_hero.gd::test_one_wall_alone_cannot_be_climbed`, `test_two_facing_walls_three_tiles_apart_can_be_climbed`)
5. **The flag is never gated on coins.** (`test_game.gd::test_the_flag_wins_with_no_coins_at_all`)
6. **Rules live in the session.** `scripts/game.gd` holds hearts, keys, gems and checkpoints and references no node; elements report what happened and `Level` asks the session what it means. (`test_game.gd` runs with no scene)
7. **A coin fires once, a spike every time.** `LeapTrigger.one_shot` is the only difference. (`test_elements.gd::test_a_pickup_fires_exactly_once`, `test_spikes_fire_every_time`)
8. **Motion that can be maths is maths.** `MovingPlatform.position_at`, `Enemy.position_at` and `LevelCamera.desired_position` are pure and asserted directly. (`test_camera_and_platform.gd`, `test_elements.gd`)
9. **Solid ground is merged.** Rectangles cover every solid cell exactly once. (`test_level_builder.gd::test_merging_keeps_every_cell_and_adds_none`)
10. **All audio goes through `LeapSounds`.** A bare audio player still sounding when a headless run quits fails the smoke gate. (`test_project.gd::test_no_scene_or_script_plays_audio_outside_a_bank`)
11. **Every action works from a keyboard and from a gamepad.** (`test_project.gd::test_every_action_has_a_key_and_a_gamepad_binding`)
12. **Tests never touch the player's save.** A suite that saves points `Records.slot_name` at a slot of its own and erases it. (`test_records.gd::test_the_suite_never_touches_the_players_slot`)
13. **The main scene starts a session on boot with no input**, paused behind the level select, because `tools/smoke.sh` waits for the session line. (`test_main.gd::test_it_boots_into_the_level_select_with_the_round_started_and_held`)
14. **The running game agrees with the proof.** A bot that only runs right and jumps finishes level 1 through real physics without losing a heart, and each later level's signature obstacle (a spring up a cliff, a gap that needs the dash, the crystal chain, the gap under a ceiling) is cleared by a bot on a map copied from the level. (`test_playthrough.gd`)
15. **Level 1 forgives a held jump.** No hazard sits where a full jump over the one before it lands; the bot in rule 14 is what notices. Later levels may ask for control, level 1 may not.
16. **Placeholder art and sound are generated** by the `@project("games/leap")` function in `tools/gen_assets.py`, never drawn or recorded by hand.

## What the validator models

`LevelValidator` is a search over standing places, not a physics replay. Knowing its simplifications tells you why it refused a level and whether to believe it:

- Time moves in slices long enough to cross one cell at 85% of the run speed. Heights are integrated frame by frame and are exact; distances are short by design.
- Moving sideways while rising or falling needs both columns clear for the whole slice. It will not clip a corner.
- A jump is held or let go at once. The dash is used immediately or at the top of the arc, and costs one slice of falling before the next.
- A wall jump always carries the hero a cell away, and the invisible walls at the ends of the map cannot be kicked off.
- Enemies are ignored, so no required route may depend on bouncing off one. A grub under a ceiling too low to jump over it is a structure error.
- Moving platforms are planks wherever they travel; crumbling blocks are ground; a door is a wall until a key has been reached.
- Spikes hurt only in the 18 pixels nearest their base, matching the real hit box plus a margin.

It can say "unreachable" about something a skilled player could reach. It must never say "reachable" about something they cannot. If you find a case where it does, that is a bug: add the map to `test_level_validator.gd` first.

## Recipes

### Add a level

See the README. Design with a tile of slack, run `tools/test.sh leap validator`, and read the failure: it names the symbol and the cell.

### Add a level element

1. Pick a symbol and add it to `LevelBuilder.SYMBOLS` with a constant.
2. Write the node as a class that builds itself in `_init()`. Extend `LeapTrigger` if it is something the hero touches; set `one_shot` to say whether it re-arms.
3. Place it in `LevelBuilder._place_cells()` and return it in the build result under its own key.
4. Wire it in `Level._wire_elements()`: the element reports, the level asks `Game`, then plays the sound and effect.
5. Teach `LevelValidator` what it does to movement in `_build_flags()` and `_slice()`. If it only helps the player, ignoring it is safe; if it blocks or kills, it must be modelled.
6. Add its picture and sound to the `_leap` function in `tools/gen_assets.py` and its sound to `LeapSounds.STREAMS`.
7. Test its rule alone in `test_elements.gd`, its placement in `test_level_builder.gd` and its effect on a route in `test_level_validator.gd`.

### Retune the hero

Change the exports in `scripts/hero.gd` and run the suite. The validator tests will tell you which shipped levels the new numbers break, and `test_playthrough.gd` which obstacles the real hero can no longer clear; fix the levels or the numbers. `test_one_wall_alone_cannot_be_climbed` guards the relationship between `wall_jump_push`, `wall_jump_lock` and `air_control`.

### See a level without playing to it

Level select only opens what has been finished. To look at a later level, call `Main.play_level(index)` from a `SceneTree` script, with `Records.slot_name` pointed at a scratch slot first so the player's file is left alone; `tests/unit/test_main.gd` does exactly this.

### Add a theme

Add a palette to `LevelThemes.THEMES` with all seven colour roles. `test_level_data.gd` checks every theme has every role and that no two shipped levels share one.

## Known gaps

- **No drop-through.** A plank cannot be dropped through from above.
- **The dash is horizontal only.**
- **Enemies do not interact with the world**: a grub's patrol is computed once from the map and ignores doors and crumbling blocks.
- **Falling through a crumbling block is not modelled** by the validator, so nothing required may sit below one with no other way to it.
- **Only level 1 has a whole-level bot.** Levels 2 to 6 are proven by the validator and by one obstacle each in `test_playthrough.gd`, not by a full run.
- **The level-complete panel appears at once**; there is no walk-off or tally animation.
- **Medal times were set by estimate**, not from recorded runs.
- **The art is generated placeholder art.** It is tinted per theme rather than drawn per theme.

## Where next

- Record real runs and set medal times from them, or ship a ghost of the best run.
- A seventh level built around stomp chains, with the validator taught to treat an enemy as an optional spring.
- Drop-through planks and an upward dash, each with its tunable in `Hero.tuning()` and its rule in the validator.
- A level editor that is just the text file plus a hot-reload, with the validator's verdict drawn over the map.
