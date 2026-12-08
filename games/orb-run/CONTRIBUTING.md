# Contributing to Orb Run

> How to change, extend and improve Orb Run: the gate, the rules that must keep holding, a recipe for each kind of change, and where the game should go next.

Orb Run lives in the GodotGo workspace, so the workspace's rules come first: [AGENTS.md](../../AGENTS.md) for conventions and commands, [docs/authoring-games.md](../../docs/authoring-games.md) for how every game here is shaped, and [docs/constitution.md](../../docs/constitution.md) above both. This file adds what is particular to this game. Read the [README](README.md) first for what the game is and how a sector file is written.

## The loop

```bash
tools/install_godot.sh                   # once: the pinned engine
tools/run.sh orb-run                     # play it
tools/verify.sh orb-run                  # the gate: load check, lint, format, tests, smoke boot
tools/test.sh orb-run sector_validator   # only suites or tests whose name matches
python3 tools/gen_assets.py orb-run      # regenerate the sounds, HUD textures and orb mesh
```

A change is done when `tools/verify.sh orb-run` passes and the README and this file still say what the code does.

Lint and format run only when gdtoolkit is installed (`python3 -m venv .venv && .venv/bin/pip install "gdtoolkit==4.*"`). Without it `tools/check.sh` says `gdlint skipped` and still reports OK, while CI runs both.

## Rules that must keep holding

Each of these is enforced by a test, named so you know what failed and why.

1. **The gate opens on the session's objective and nothing else.** `Sector` sets `gate.active` in the handler for `Session.objective_reached`; there is no other writer. (`test_sector.gd`: `test_the_gate_stays_shut_until_every_orb_is_collected`, `test_the_last_orb_opens_the_gate_and_starts_the_escape`)
2. **Rules live in `scripts/game.gd` and need no node.** The two acts, the hazard's height, checkpoints, hits and medals are all asserted in `test_game.gd` with nothing in the tree. A rule that needs a node reference is in the wrong place.
3. **Every shipped sector is provably finishable.** `SectorValidator` must pass each file in `SectorCatalog.PATHS`. (`test_sector_validator.gd`: `test_every_shipped_sector_can_be_finished`)
4. **The validator may not accept what the controller cannot do.** `MoveEnvelope` is read off the `Player`, and `test_traversal.gd` makes the hardest accepted version of every move with real physics. Retune the player and one of the two suites tells you what broke.
5. **Each sector gives more time than the last and introduces a kind of machinery not seen before.** (`test_each_shipped_sector_gives_more_time_and_introduces_something`)
6. **A hit never chains.** After any hit the player cannot be hit for `Game.GRACE_SECONDS`, and a return to a checkpoint clears the shots in flight. (`test_game.gd`, `test_sector.gd`)
7. **Live shots are capped by the pool.** A turret that cannot get a shot from `ShotPool` does not fire. (`test_minutes_of_turret_fire_never_allocate_past_the_pool_cap`)
8. **All sound goes through the `SoundBank`.** A bare `AudioStreamPlayer` still sounding when a headless run quits fails `tools/smoke.sh`.
9. **The pointer is never captured headless.** (`test_a_headless_run_never_captures_the_pointer`)
10. **Tests never touch a player's save.** They point `ProgressStore.slot_name` at a slot of their own and erase it. (`test_progress_store.gd`, `test_sector.gd`)
11. **The Material Maker exports are used as exported.** `SectorLook` duplicates them to switch on world mapping; it never edits the shared resource, and nobody hand-edits the files in `materials/starter` or `materials/metal`. (`test_assets.gd`)
12. **Placeholder art and sound are generated**, by the `@project("games/orb-run")` function in `tools/gen_assets.py`, never drawn or recorded by hand.

## Recipes

### Add or change a sector

1. Write or edit `sectors/sector_N.txt`; the format is in the README.
2. A new file goes on the end of `PATHS` in `scripts/sector_catalog.gd`.
3. Run `tools/test.sh orb-run sector_validator`. A failure names the problem: an orb that cannot be reached, an order that does not exist, a last orb the hazard cuts off, a clock too short for an unhurried player.
4. Set the medal times from the report's route time: gold should leave a strong player a few seconds, silver a careful one.
5. If the sector has a route that depends on a pad, a strip or a platform, add a test that runs it with the real controller, as `test_relay_yards_pad_throws_the_player_onto_the_tower` does.

Put the spawn out of every turret's sight, or behind something: being fired on while the briefing is still on screen is not a lesson. The suite checks it (`test_no_turret_can_see_the_spawn_of_a_shipped_sector`).

### Add a kind of machinery

1. Give it a symbol in `SectorDef` (a constant, a list, a branch in `_place`, a row in `_symbol_lists`).
2. Write the node in `scripts/entities/`. Build its meshes in `_ready` with `Parts`; keep its motion a pure function of time so a test can assert it without waiting.
3. Build it in `SectorBuilder` and add a typed list to `SectorBuild`.
4. Wire it in `Sector._wire()`. A hazard emits `hit(kind)` and the sector passes it to `Game.take_hit()`.
5. If the player can travel by it, teach `SectorValidator` an edge for it and add the move to `test_traversal.gd`.
6. Add it to the legend in the README.

### Retune the player

Change the exports on `scripts/player.gd`. `MoveEnvelope.from_player()` picks them up, so run both `test_sector_validator.gd` (does every sector still validate?) and `test_traversal.gd` (can the controller still make every accepted move?). A lower jump can make a shipped sector impossible, and the first suite is what will say so.

### Change a rule

Rules are in `scripts/game.gd`. Anything that overrides a `Session` method must call `super`, and anything counted per round must be cleared in `_clear_round()`, which both `start()` and `reset()` call. `sector_index` is deliberately not one of them: it says which sector to load, and a restart has to come back to the same one.

### Add a sound or a HUD texture

Add it to `_orb_run` in `tools/gen_assets.py`, run `python3 tools/gen_assets.py orb-run`, add the sound to `Sector.SOUNDS` and to the list in `tests/unit/test_assets.gd`, and commit the file with its `.import` sidecar.

## Known gaps

- **Nobody has played it with their hands.** Every route is proven by the validator and the hard ones by scripted physics, but the difficulty curve, the medal times and the feel of the camera have only been judged from screenshots and numbers.
- **The validator ignores hazards.** It proves a route exists; it does not model the time a careful player loses to a laser bar or a live panel. The medal times allow for it by hand.
- **Turrets do not lead their target.** That is the design (keep moving and you are missed), but it also means a turret is harmless to a player who never stops.
- **No new Material Maker materials.** The course is drawn with the two existing exports plus shaders; exporting more needs the Docker toolchain.
- **Gamepad look has no options.** Sensitivity is one exported number on the player, with no in-game setting and no inverted Y.

## Where it should go next

- A sixth sector that uses height the other way: start at the top with the hazard falling as a ceiling, or a descent against a drain.
- Ghost times: save the route of the best run and replay it as a trail of light.
- A wall-run or a ledge grab, with a validator edge and a traversal test to match.
- Sectors generated from a seed and accepted only when the validator passes them, which the validator makes possible.
- Options: look sensitivity, inverted Y, field of view.
