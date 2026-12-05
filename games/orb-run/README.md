# Orb Run

> First-person 3D gauntlet in two acts: collect every orb to power the gate, then outrun the rising hazard to reach it.

```bash
tools/run.sh orb-run        # play
tools/verify.sh orb-run     # check, test and smoke
```

## How it plays

Each sector is a compact course built upwards out of a glowing sea of coolant.

**Act one, the heist.** Find and take every orb. The exit gate stays shut until you have them all.

**Act two, the escape.** The last orb sends the sector critical: the lighting turns red, the coolant turns to plasma and starts to climb, and the gate, now open, is somewhere above you. The round is won only at the gate.

The clock runs through both acts, and the time left on it at the gate is your medal: bronze for getting out, silver and gold for getting out fast. Best times are saved, and finishing a sector unlocks the next.

Getting hurt is one rule:

- A hazard in the course (a laser bar, a turret's shot, a live floor panel) costs **4 seconds** and returns you to the last checkpoint. If that checkpoint is already under the hazard you keep your footing and only lose the time.
- Touching the hazard itself (falling in, or being caught) costs **3 seconds** and returns you to the last checkpoint. If that checkpoint is under the hazard, the round is lost.

After any hit you cannot be hit again for 1.2 seconds, and a return to a checkpoint clears the shots in flight.

### Moving

| Verb | What it does |
| --- | --- |
| Run, sprint | Sprinting is nearly half as fast again. |
| Jump | Coyote time and a jump buffer make edges forgiving. One jump climbs one level. |
| Second jump | One more jump in the air. Two together climb two levels or cross four cells of void. |
| Dash | A burst along the direction you are holding, on the ground or in the air. Gravity waits for it. One second to recharge. |
| Momentum | The air takes none of your speed away. Speed from a sprint, a dash or a boost strip carries across the gap it was built up for. |
| Jump pad | Throws you a fixed height and hands back the second jump and the dash. |
| Boost strip | Drives you along its arrow; jump off the end of it. |
| Moving platform | Carries you. It lingers at each end. |

### Controls

| Action | Keyboard and mouse | Gamepad |
| --- | --- | --- |
| Move | W A S D | Left stick |
| Look | Mouse, or the arrow keys | Right stick |
| Jump (press again in the air) | Space | A |
| Sprint | Shift | LB, or click the left stick |
| Dash | Q, E or right mouse button | X, RB or RT |
| Pause, sector list | Esc or P | Start |
| Restart the sector | R | Back |
| Next sector (after a win) | N | Y |

Menus take the arrow keys and Enter, the d-pad and A, or the mouse.

Input actions, as `project.godot` names them: `move_forward move_back move_left move_right jump sprint dash look_left look_right look_up look_down pause restart next_sector`.

## The sectors

| # | Sector | Introduces |
| --- | --- | --- |
| 1 | Relay Yard | Jumping, the second jump, a jump pad, checkpoints |
| 2 | Pump Works | Moving platforms and boost strips |
| 3 | Laser Gallery | Sweeping laser bars and timed floor panels |
| 4 | Watchline | Sentry turrets |
| 5 | Reactor Spire | Big pads, and everything else at once |

## A sector is a text file

`sectors/sector_N.txt` is a header and two grids, read through the framework's `TextGrid`. North is up the page; one character is one cell, two metres across.

```text
name: Relay Yard
intro: Take the orbs. Leave before the coolant does.
time: 90
gold: 60
silver: 45
facing: north
hazard_start: -5
hazard_speed: 0.5
hazard_delay: 3
pad_height: 5

[height]
..66..7777..
..55........
..44..3333..

[entities]
......C.....
..o.........
.......J....
```

Header keys:

| Key | Means |
| --- | --- |
| `name`, `intro` | Shown as the sector opens. |
| `time` | Seconds on the clock. |
| `gold`, `silver` | Seconds that must be left at the gate for each medal. |
| `facing` | `north`, `south`, `east` or `west`: where the player looks at the start. |
| `hazard_start` | Height of the hazard during the heist, in metres. |
| `hazard_speed` | Metres per second it climbs during the escape. |
| `hazard_delay` | Seconds between the last orb and the climb starting. |
| `pad_height` | Metres a jump pad throws. A big pad throws 1.6 times that. |

`[height]` is the ground: a level from `0` to `9` then `a` to `z`, one metre per level, or `.` for open void. Flat areas are merged into as few boxes as possible.

`[entities]` is what stands on it:

| Symbol | Means |
| --- | --- |
| `S` | Where the player starts (exactly one) |
| `G` | The exit gate (exactly one) |
| `o` | An orb |
| `C` | A checkpoint |
| `J`, `K` | A jump pad, a big jump pad |
| `^` `v` `<` `>` | A boost strip pushing north, south, west or east |
| `1` to `9` | A moving platform: the same digit at both ends of its run. The heights under the two digits are the platform's height at each end, and neither cell gets a column. |
| `X` | A sweeping laser bar |
| `z` | A timed floor panel |
| `T` | A sentry turret |

The parser reports anything else by name: an unknown symbol, a missing gate, an orb over the void, medal times out of order.

### Adding a sector

1. Write `sectors/sector_N.txt`.
2. Add its path to `PATHS` in `scripts/sector_catalog.gd`.
3. Run `tools/test.sh orb-run sector_validator`. The suite runs every catalog sector through `SectorValidator` and prints what is wrong with yours in plain words.

The export presets already name `sectors/*.txt`, which a text file needs because it is not an imported resource.

### Sectors are proven finishable

`scripts/sector_validator.gd` works from the text alone and from the player's own tunables (`MoveEnvelope` reads jump height, the second jump, dash distance and gravity off the `Player`). It proves, with safety margins on both height and distance:

1. **Reach.** Every orb and the gate can be reached from the spawn by walking, dropping, jumping, double jumping, dashing, riding a platform, leaving a pad or leaving a strip.
2. **Order.** Drops are one-way, so there must be an order that collects every orb and still leaves a way to the gate.
3. **Escape.** Whichever orb could be taken last, a route from it to the gate stays above the hazard for a player moving at 70% of running speed and waiting a full cycle for every platform.
4. **Clock.** That unhurried player finishes inside three quarters of the time limit, and the gold medal is not out of reach.

`tests/unit/test_traversal.gd` then holds the proof to the physics engine: it builds the hardest version of each move the validator accepts and makes it with the real controller and button presses.

## What it demonstrates

Every game in this workspace puts a different part of the framework on the critical path.

| Framework piece | Where it is used |
| --- | --- |
| `Session` | `scripts/game.gd`. **The objective gates the exit**: the gate opens on `objective_reached` and at no other time. The session also owns the second act: the hazard's height is a rule, not a mesh, so "the hazard reached your checkpoint" is tested with no node in the tree. |
| `TextGrid` | `scripts/sector_def.gd` parses both grids of a sector; here the grid is a heightmap for a 3D world. |
| `ObjectPool` | `scenes/main.tscn` `ShotPool`. Every turret shot is acquired and released; `max_size` is a hard ceiling on shots in flight. |
| `StateMachine` | `scripts/entities/turret.gd`: `idle`, `track`, `cooldown`, `dead`. |
| `SaveSystem` | `scripts/progress_store.gd`: best time and medal per sector, and what is unlocked. |
| `Rng` | `scripts/sector.gd`: the skyline round each sector is seeded from its name, so it is the same every run. |
| `Shake` | `scripts/player.gd`: applied to the camera's `h_offset`, `v_offset` and roll, in metres. |
| `SoundBank` | `scenes/main.tscn` `Sounds`: every effect, and what the tests assert sound with. |
| `MaterialMakerLoader` | `scripts/sector_look.gd`: the two real Material Maker exports in `materials/`, including the packed ORM map, world-mapped so boxes of every size share one texture. See [docs/material-maker.md](../../docs/material-maker.md). |

Beyond the framework:

- **The 3D character controller** in `scripts/player.gd`: coyote time, a jump buffer, a second jump, a dash, momentum the air does not take away, and a landing speed sampled before `move_and_slide()` because the slide zeroes it.
- **Shader materials** in `materials/shaders/`: walkable plates outlined by a shader that is told each plate's size as an instance uniform, so the whole sector shares one material and the alarm is one uniform.
- **Generated 3D assets**: the orb mesh is an OBJ written by `tools/gen_assets.py`, as are the sounds and the HUD's two textures.
- **`AnimatableBody3D`** platforms whose path is pure maths, asserted without running a physics frame.

## Layout

```text
sectors/     sector_1.txt ... sector_5.txt
scenes/      main.tscn (a sector), player.tscn, orb.tscn, exit_portal.tscn, shot.tscn, ui/hud.tscn
scripts/     game.gd (the rules), sector.gd (the scene), sector_def.gd, sector_validator.gd,
             move_envelope.gd, sector_builder.gd, sector_look.gd, progress_store.gd, player.gd,
             entities/ (checkpoint, jump_pad, boost_strip, mover, spinner_laser, shock_panel,
             turret, shot), ui/hud.gd
materials/   starter/ and metal/ (Material Maker exports), orb/, shaders/
assets/      generated by `python3 tools/gen_assets.py orb-run`
tests/unit/  the headless suite; tests/fixtures/ holds small sectors for it
```

Physics layers (`project.godot` `[layer_names]`): 1 `world`, 2 `player`, 3 `pickups`, 4 `triggers`, 5 `hazards`.

How to change the game, and the rules that must keep holding, are in [CONTRIBUTING.md](CONTRIBUTING.md).

The framework lives in `addons/godotgo`, symlinked to `framework/addons/godotgo`.
