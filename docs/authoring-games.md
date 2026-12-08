# Authoring a game

> How to start, structure, illustrate, level-design and verify a new game on the shared framework, with the sample games as worked examples.

Every game in this workspace has the same shape, and the shape is what makes the tooling, the tests and the AI integration work the same way for all of them.

## Before anything

The workspace targets one Godot release, pinned in `tools/lib.sh`. Fetch it once:

```bash
tools/install_godot.sh
```

It lands in `.godot-bin/` and is used ahead of anything installed system-wide, so the engine you build against is the engine CI builds against.

## Start from the scaffolder

```bash
tools/new_game.sh dodge --title "Dodge" --desc "Endless obstacle dodger."
```

That copies `templates/blank`, symlinks `addons/godotgo` to the shared framework, generates real resource UIDs with Godot, substitutes the name everywhere, and then runs check, test and smoke. It refuses to finish unless the new project verifies, so `games/dodge` is playable and green from its first minute.

You now have a small complete game: a `Session` subclass, a main scene wired to it, a HUD driven by its signals, a debug overlay and three passing tests.

## The shape

**Rules live in `scripts/game.gd`**, a subclass of the framework's `Session` registered as the autoload `Game`. `Session` already owns the state machine, score, objective counter and countdown, so this file is short and holds only the vocabulary of your game:

```gdscript
extends Session

const POINTS_PER_COIN := 50

func collect_coin() -> bool:
	if not advance():
		return false
	add_score(POINTS_PER_COIN)
	return true
```

Anything that overrides a `Session` method must call `super`. Leap's `Game` clears its life budget in both `start()` and `reset()`, and forgetting the second one is exactly the kind of bug the test suite exists to catch.

**Scenes wire themselves to the session and react to its signals.** A level node connects its pickups, hazards and exits to `Game`, and the HUD listens to `progress_changed`, `score_changed`, `time_changed` and `state_changed`. No rule needs a node reference, which is what keeps the rulebook testable without a display.

**Tests go under `tests/unit/test_*.gd`** and extend `GodotGoTest`. Reset `Game` in `before_each` and `after_each`, because autoloads are live and shared. A project with no tests now fails `tools/test.sh` rather than reporting a false green. Physics frames are tied to the wall clock, so a test that plays more than a few seconds calls `fast_forward(n)` first; that is how a bot wins Swarm's ten waves or finishes a Leap level inside the suite.

**A menu at boot still starts the session.** The smoke stage boots the main scene with no input and waits for the line `Session.start()` prints, so a game that sat on its title screen waiting for a key would fail it. Start the session and `pause()` it behind the menu, then `resume()` on the first input, as Swarm, Leap and Cascade do; the clock does not run while paused. Shift and Orb Run boot straight into the next unbeaten level instead.

**Use a save slot of your own in tests.** A store that writes to `user://` takes its slot name as a setting, and a test points it at a scratch slot and erases it afterwards, so running the suite never touches a player's progress.

## Art and audio

Nothing in this repository was drawn or recorded. Add a section to `tools/gen_assets.py`:

```python
@project("games/dodge")
def _dodge(base: str) -> None:
    tex = os.path.join(base, "assets/textures")
    write_png(os.path.join(tex, "ship.png"), 20, 20, disc(20, (110, 210, 255, 255)))
    write_wav(os.path.join(base, "assets/audio/hit.wav"), noise_burst(0.12, 34, 11, 0.45))
```

Then `python3 tools/gen_assets.py dodge`. The shape helpers cover discs, rounded boxes, triangles, rings, diamonds, stars, hearts, arrows, arbitrary polygons, soft glows, brick and flagstone patterns, noisy fills and gradients, and `layer()` stacks any of them. Everything is deterministic, and CI fails if the committed bytes differ from a fresh run, so the generator and the files can never drift apart.

A character deserves better than a rounded box. `write_sprite` and `write_sheet` take pixel art written as rows of text, one character per pixel looked up in a palette, with an optional outline and whole-number scaling; a sheet lays frames side by side for `Sprite2D.hframes`:

```python
PAL = {"X": (24, 24, 40, 255), "o": (240, 200, 90, 255), "e": (255, 255, 255, 255)}
IDLE = ["..XXXX..", ".XooooX.", "XoeooeoX", "XooooooX", ".XooooX.", "..X..X.."]
STEP = ["..XXXX..", ".XooooX.", "XoeooeoX", "XooooooX", ".XooooX.", ".X....X."]
write_sheet(os.path.join(tex, "hero.png"), [IDLE, STEP], PAL, scale=2, outline=(0, 0, 0, 255))
```

Sound has the same range: `sweep`, `thud`, `blip` and `noise_burst` for single hits, `tone` for one pitched note in four wave shapes, `zap` for a pitch slide, `explosion` for filtered noise over a thump, and `arp` and `chord` for jingles written as note names (`arp(["C5", "E5", "G5", "C6"], 0.07)`), with `mix`, `seq` and `delayed` to combine them.

3D materials come from [Material Maker](material-maker.md) instead, exported headlessly through Docker.

## Feel

A game that is correct and inert is not finished. The framework carries the three things every game here reaches for when something is hit, collected or cleared, and each is one line:

```gdscript
_shake.add(0.5)                                   # Shake: in _process, apply offset() and roll() to the camera
_sounds.play(&"hit", 0.08)                        # SoundBank: named, overlapping, slightly detuned each time
Fx.burst(self, enemy.position, Color.ORANGE_RED)  # Fx: also popup(), punch() and flash()
```

Play every effect through a `SoundBank` rather than an `AudioStreamPlayer` of your own. Besides the polyphony, it is what keeps the smoke stage green: a sound still playing when a headless run quits is reported by Godot as a leak, and a bank starts no voices when there is no display while still counting what was asked for, so a test can assert that the hurt sound played.

## Levels

For anything grid-shaped, author levels as ASCII text and parse them with `TextGrid`. Leap's `levels/level_1.txt` is a platformer map, Shift's are puzzle boards, and Orb Run's sectors are a height layer and an entity layer of a 3D course. Text levels diff cleanly, can be edited anywhere, and can be asserted on in tests without opening a scene.

**Prove a shipped level can be finished.** A level that cannot be won looks exactly like one that can until somebody plays it, so every sample game checks, in its test suite, in one of two ways:

- *Replay a stored answer.* Shift and Cascade keep a solution beside each level, found by a solver that ships in the game (`tools/solve_levels.gd` in each), and the suite plays it through the real rules. Shift also re-derives par with a fresh search.
- *Validate against the player's own numbers.* Leap and Orb Run cannot store an answer, because the answer is physics. Each has a pure-logic validator that reads the level and the controller's tunables (jump height, dash distance, pad launch) and proves a route exists, so retuning the jump too low fails the suite by naming the level it broke. A second test then makes the hardest accepted moves with the real controller, so the validator can never believe in a jump the game cannot make.

`games/leap/scripts/level_builder.gd` shows the pattern: read the grid, merge runs of solid cells into single collision shapes, build a node per symbol, and hand back what was created.

One export detail catches everyone once: a `.txt` file is not an imported resource, so a preset set to `all_resources` silently leaves it out and the exported game loads an empty map. Name them in the preset's `include_filter`, as `games/leap/export_presets.cfg` does.

## Scenes by hand

Scene files are text and can be written directly. Three things must be right:

1. A real `uid://`, from
`tools/godot.sh --headless --path games/<slug> --script res://addons/godotgo/tools/new_uid.gd`. Never invent one: an over-long value is silently accepted through 64-bit wraparound and then rewritten the first time the editor saves.
2. `load_steps` equal to the number of `ext_resource` plus `sub_resource` entries, plus one.
3. Nodes in tree order, with `parent="."` for children of the root.

Then `tools/check.sh <slug>`, which loads every scene and catches missing resources and wrong counts.

## The sample games as worked examples

Each sample puts a different part of the framework on the critical path; [verification.md](verification.md) maps every feature to the test that proves it.

- **orb-run** (3D): the session's objective *gates* the exit, and taking the last orb starts a second act in which a hazard rises and the round is won only at the gate. A sector is a text file (`sectors/*.txt`: a height layer and an entity layer) read through `TextGrid` into a `SectorDef` and built from boxes by `SectorBuilder`. `SectorValidator` proves it finishable from the player's own jump, dash and pad numbers, and `test_traversal.gd` holds that proof to the physics. Turrets are a `StateMachine` firing from a capped `ObjectPool`; the materials are real Material Maker exports.
- **leap** (2D): six levels in `levels/*.txt`, parsed with `TextGrid` and turned by `LevelBuilder` into merged collision rectangles with tiles chosen by their neighbours. The hero's four movement modes (ground, air, wall slide, dash) are a `StateMachine`; hearts and checkpoints are the failure budget and the clock only counts up, for a medal. `LevelValidator` proves each level finishable from `Hero.tuning()`, and a bot in `test_playthrough.gd` checks the running game agrees. Everything but the main scene is built in code.
- **swarm** (2D): `Arena` owns three capped `ObjectPool`s (player bullets, enemy bullets, experience shards). One enemy scene takes its behaviour from an `EnemyStats` resource and builds the matching `StateMachine`; a boss's phases are its states. `WavePlanner` spends a per-wave budget from an `Rng` reseeded per wave, so planning wave 7 directly gives the same answer as planning one through seven. `Loadout` is the whole build as pure maths, and a level-up is `Session.pause()`, three seeded cards, `resume()`.
- **shift** (grid): `Puzzle` is a `RefCounted` holding every rule of six mechanics, with undo and redo by snapshot and no physics node anywhere in the project. `Solver` searches it breadth-first within a budget, sliced across frames in play, and that one search sets par, drives the hint key and proves a board dead. `Campaign` is 24 text levels, each storing its par and a solution the suite replays; `ProgressStore` keeps best moves and stars in a `SaveSystem` slot.
- **cascade** (2D grid): `Board` is a `RefCounted` holding every rule, including the special tiles a big group leaves behind and the chains they set off, and `settle()` does gravity and the column slide in one pass so a tile is only ever told its final cell. `BoardView` draws it from an **uncapped** `ObjectPool` of tiles (a cap would leave real tiles undrawn, the opposite of Swarm's bullets) and sequences each pop with a `StateMachine` whose states double as the input lock. Journey levels are ASCII or a seed; `Surge` makes an endless mode's rising rows a pure function of seed and index. The session's objective counter is a *threshold*, not an ending.

- **shellkeep** (3D): the game is a shell before it is a scene. `Vfs`, `ProcTable` and `Shell` are `RefCounted` classes with no engine API; the dungeon is a text manifest (`dungeon/keep.txt`) read by `DungeonLoader`; the `Game` session turns commands into quests and is driven entirely through `Game.run_line()`, so a test wins the shipped keep by typing. `RoomScene` describes what a room shows as plain data and `RoomView` draws it from boxes; monsters are a `StateMachine`; the tome's filler comes from a seeded `Rng`. `PortKit` exports the neutral half as JSON, with a transcript a port must reproduce ([PORTING.md](../games/shellkeep/PORTING.md)).

## Physics layers

Keep the shared meaning so a reader moving between games is never surprised: 1 `world`, 2 `player`, 3 `pickups`, 4 `triggers`, and game-specific layers from 5 up. Declare them in `project.godot` under `[layer_names]`.

## Verifying

```bash
tools/verify.sh dodge
```

Check imports the project and loads every script, scene and resource inside a live `SceneTree`, then runs gdlint and `gdformat --check`. Test runs the suite. Smoke boots the main scene without a window and fails on any error or warning. CI runs the same three commands in a container for every project.

## Documenting a game

A game's `README.md` says what it is, how it plays and what part of the framework it is here to prove; the scaffolder writes the first one. A game that people or agents are expected to keep improving also carries a `CONTRIBUTING.md` beside it: the rules that must keep holding and the test behind each, a recipe for each kind of change, the known gaps, and a short list of where the game should go next. [games/shellkeep/CONTRIBUTING.md](../games/shellkeep/CONTRIBUTING.md) is the model.

That file is also what the improvement loops read. `tools/claude.sh improve <game>` and the fleet hub's weekly evolution pass both start from the game's own documents, so a direction written there is one an agent can pick up, and a rule written there is one it will be held to.

## When to change the framework

Put code in `framework/` if two games would otherwise write it and it can be tested without a scene. Put it in the game otherwise. A framework change means updating `framework/tests/unit/` in the same edit, and it must not exist to make one game easier at every other game's expense.
