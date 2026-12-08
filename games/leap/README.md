# Leap

> A precision platformer in six levels: run, jump, kick off walls and dash through the air, with every level written as text and proven finishable before it ships.

Each level introduces one idea and then leans on it: jumps and planks, springs and moving platforms, wall jumps up a cavern, the dash and the crystals that refill it, a key and its door, then all of it over open sky. Three hearts get you through a level; a hit or a fall costs one and puts you back at the last checkpoint. There is no countdown. The clock counts up, and how fast you finish decides whether the medal is bronze, silver or gold.

```bash
tools/run.sh leap        # play
tools/verify.sh leap     # check, test and smoke
```

## How it plays

| Do | Keyboard | Gamepad |
| --- | --- | --- |
| Move | **A / D** or the arrows | left stick or d-pad |
| Jump (hold for height, tap for a hop) | **Space**, **W** or **Up** | **A** |
| Dash | **Shift**, **X** or **K** | **X** or **RB** |
| Pause | **Esc** or **P** | **Start** |
| Restart the level | **R** | **Back** |
| Menus | arrows and **Enter** | d-pad and **A** |

- **The jump is variable.** Let go early and the hero stops rising. There is a tenth of a second of grace after running off a ledge, and a jump pressed just before landing is remembered.
- **Wall jump.** Jump while touching a wall and the hero kicks up and away from it. Steering is ignored for a fifth of a second afterwards, which is exactly long enough that one wall alone cannot be climbed: a chimney needs both its sides. Holding into a wall while falling slides down it slowly.
- **Dash.** A short, fast, level flight in the direction held (or faced). One per time in the air; landing, a spring, a stomp or a dash crystal gives it back.
- **Hearts.** Three to start, up to five with pickups. Spikes, enemies and pits each cost one and send the hero to the last checkpoint. Out of hearts loses the level; the next try starts with all three.
- **Enemies.** Landing on a grub or a wisp squashes it and bounces the hero. Touching one any other way is a hit.
- **Coins and gems.** Coins are score and never required: the flag wins the level with none collected. Each level hides three big gems, and a gem found on any finished run stays found.
- **Records.** Best time, best medal, gems found and fewest hearts lost are saved per level. Finishing a level unlocks the next.

## The levels

| # | Name | Introduces |
| --- | --- | --- |
| 1 | First Steps | running, jumping, one-way planks, spikes, a grub |
| 2 | Springwood | springs, sliding platforms, a lift |
| 3 | Hollow Climb | wall jumps up three chimneys, crumbling blocks |
| 4 | Crystal Drift | the dash, and crystals that refill it in mid-air |
| 5 | Lock and Key | a key at the top of a tower, the door it opens |
| 6 | Skyline | everything, over a drop |

## What it demonstrates

Every game in this workspace exercises a different part of the shared framework. Leap's share:

- **Levels as text, through `TextGrid`.** `levels/level_*.txt` are ASCII maps with a few header lines. `scripts/level_builder.gd` turns one into nodes, merging solid cells first into runs and then into rectangles, so a floor or a wall is one collision shape rather than one per tile, and choosing each ground tile's picture from its neighbours.
- **A level proven finishable.** `scripts/level_validator.gd` plays each map as a search, using the hero's own tunables read live from `Hero.tuning()`. It passes a level only when it can reach the flag, every key, every checkpoint and all three gems. Retune the jump too low or widen a gap by a tile and the shipped level fails its test, naming what can no longer be reached.
- **The proof checked against the running game.** `tests/unit/test_playthrough.gd` finishes level 1 with a bot that only runs right and jumps, and clears each later level's signature obstacle with real physics, at four times speed.
- **`Session` with a life budget and no countdown.** `scripts/game.gd` holds hearts, keys, gems and checkpoints. The objective counter is coins, and the flag is deliberately not gated on it: the contrast with Orb Run's exit.
- **`StateMachine` twice.** The hero's four ways of moving (`grounded`, `airborne`, `wall_slide`, `dash`) and a crumbling block's three phases (`solid`, `shaking`, `fallen`) are both framework state machines, so a test asks which state something is in instead of inferring it.
- **`SaveSystem` for records**, through `scripts/records.gd`, where each figure improves independently.
- **`Shake`, `SoundBank` and `Fx`.** The camera's hit shake, every sound in the game, and the bursts, popups, flashes and punches that answer each event.
- **One-shot versus re-arming triggers.** `scripts/leap_trigger.gd` is the base for coins (once), spikes (every time), springs (every time) and dash crystals (every time, after a cooldown).
- **`AnimatableBody2D` platforms and code-driven enemies** whose position is a pure function of time, asserted as maths rather than by watching them move.

Every element builds itself from code, so `Hero.new()` or `Level.new(data)` is complete and the project has a single scene file.

## Map symbols

| Symbol | Means |
| --- | --- |
| `#` | solid ground |
| `=` | one-way plank: jump up through it, stand on top |
| `C` | crumbling block: holds for a moment, falls, grows back |
| `D` | locked door; a column of `D` is one door |
| `H` | moving platform; the run of `~` beside it is how far it slides |
| `V` | moving platform; the run of `\|` under (or over) its first cell is how far it travels |
| `S` | spring |
| `^` `v` | spikes on a floor, spikes on a ceiling |
| `o` `G` | coin, big gem (exactly three per level) |
| `k` `h` | key, heart |
| `d` | dash crystal |
| `c` | checkpoint |
| `w` `f` | grub (walks a ledge), wisp (flies a figure of eight) |
| `@` `F` | hero spawn, goal flag |
| `.` | empty |

A level file starts with header lines, then a blank line, then the map:

```text
:name First Steps
:theme meadow
:gold 26
:silver 42
:hint Hold jump to go higher. Tap it for a hop.

..@.......F.
############
```

`theme` is one of the palettes in `scripts/level_themes.gd`; `gold` and `silver` are the medal times in seconds.

## Adding a level

1. Write `levels/level_7.txt`: at least 30 cells wide and 17 tall, one `@`, one `F`, three `G`.
2. Add `"level_7"` to `IDS` in `scripts/level_catalog.gd`.
3. Run `tools/test.sh leap validator`. The suite validates every level in the catalog and fails with the cell it could not reach.

The validator is the careful player, not the lucky one, so a jump at the very edge of what the hero can do may be refused. Give it a tile of slack rather than loosening the validator. What it models, and what it deliberately does not, is in [CONTRIBUTING.md](CONTRIBUTING.md).

The framework lives in `addons/godotgo`, symlinked to `framework/addons/godotgo`.
