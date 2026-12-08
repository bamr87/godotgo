# Shift

> A push-puzzle campaign: 24 levels across six wings, each wing a new piece of floor that changes what a push does, with a solver that sets par, gives hints and tells you when a board is past saving.

```bash
tools/run.sh shift          # play
tools/verify.sh shift       # check, test and smoke it
tools/test.sh shift puzzle  # only the suites or tests whose name matches
```

## How it plays

You walk a small robot around a warehouse floor and push crates onto marks. You can push one crate at a time and you cannot pull. That much is the genre. What makes a Shift level a Shift level is the floor:

| Floor | What it does |
| --- | --- |
| Ice | Whatever enters keeps going the same way until something stops it. A sliding mover does not push; it stops behind a crate. |
| Pit | Swallows the first crate pushed in and becomes floor. Until then it stops the mover. |
| Plate and gate | A gate lets things in only while a plate of its colour is held down, by a crate or by you. |
| One-way tile | Can only be entered moving the way its arrow points. Crates too. |
| Teleporter | Moves whatever enters to its twin, if the twin is free. A pad whose twin is occupied is plain floor. |
| Coloured crate | Satisfies only the mark of its own colour. A plain mark takes any crate. |

Two rules settle every awkward case, and good levels are built on them:

- **Gates are read once, when a move starts.** Stand on the plate and step into the gate, and you get in; push a crate off the plate and it still gets through the gate that plate was holding. The gate shuts behind whatever passed.
- **A move is all or nothing.** If any part of it is blocked, nothing moves and nothing is counted.

A board is solved when every mark has a crate it accepts. Spare crates are allowed and are usually there to be spent: on a pit, on a plate, on jamming a teleporter.

### Par, stars and hints

Every level has a **par**: the fewest moves it can be solved in, found by the game's own solver and proven again by the test suite. Solve at par for three stars, within a quarter over (and never fewer than two moves of slack) for two, and at all for one. The three stars in the HUD go out as you pass each limit, and undo lights them again, because undo is free: it gives the move back.

**H** asks for a hint: the next move of a shortest solution from exactly where you are. The search behind it runs in the background, a few milliseconds a frame, after every move, so the hint is usually ready before you ask. The same search is what tells you, in orange, when **no way to finish is left**; the round does not end, you are simply told, and one undo is often enough. When a position is too large to settle within the search budget the game says it cannot see a way from here. It never guesses.

**R** rewinds to the start, and redo walks the attempt forward again, so a restart pressed by accident costs nothing.

### The campaign

Three levels are open from the start, and a level opens when no more than two of the levels before it are unsolved, so nobody is stuck behind one puzzle. Best moves and stars are saved per level; a better solve replaces a worse one and never the reverse.

| Wing | Teaches | Levels (par) |
| --- | --- | --- |
| Loading Dock | Pushing | First Push (7), Pillars (23), Stockroom (27), Night Shift (43) |
| Cold Store | Ice | Thin Ice (8), Brake (13), Backstop (21), Rink (33) |
| The Pits | Pits | Mind the Gap (16), Bridge Crew (34), One Bridge (47), Cold Bridge (40) |
| Switchyard | Plates and gates | Doorstop (9), Tailgate (37), Relay (48), Two Keys (52) |
| Relay | Teleporters and one-way tiles | Parcel Post (23), Turnstile (45), Stand-In (18), Round Trip (58) |
| Sorting Hall | Coloured crates, then everything | Colour Code (25), Cold Sort (17), Three Bins (51), Grand Shift (56) |

The only way to lose a round is to walk away from it: choosing another level from the level select gives up the one in play.

## Controls

| Does | Keyboard | Gamepad | Mouse |
| --- | --- | --- | --- |
| Move, push | Arrows or WASD (hold to repeat) | D-pad or left stick | Click the board: one step towards the click |
| Undo | `U`, `Z` or Backspace | B or LB | |
| Redo | `Y` | RB | |
| Restart | `R` | Y | |
| Hint | `H` | X | |
| Level select | Esc or Tab | Start | |
| Next level, confirm | Enter, Space or `N` | A | Click (on a solved board, or a level tile) |
| Back (in the level select) | Esc, Tab, `U` | Start or B | |
| Mute | `M` | Back | |
| Debug overlay | F3 | | |

## What this sample exists to prove

Every game in this workspace exercises a different corner of the framework. Shift's corner is the one with no physics in it at all.

| Framework piece | How Shift uses it |
| --- | --- |
| A pure-logic core | `scripts/puzzle.gd` (`Puzzle`, a `RefCounted`) holds every rule, undo, redo and the cheap dead-board test. It never touches a node, so `tests/unit/test_puzzle.gd` asserts each rule and each awkward refusal on boards written as ASCII, and `scripts/solver.gd` searches it hundreds of thousands of positions a second. There is not a collision shape in the project, and `test_level.gd` asserts it. |
| `TextGrid` | Levels are plain text in `levels/`. `scripts/level_builder.gd` owns the symbol table, reads a level through `TextGrid`, and writes a board back so that it re-parses exactly, in any position. |
| `SaveSystem` | `scripts/progress_store.gd` keeps best moves, stars and completion per level in a versioned slot. |
| `Session` | `scripts/game.gd` starts every round with a time limit of zero (the no-countdown path), uses the objective counter for marks satisfied (which goes down as readily as up), and keeps "stuck" as something told to the player, not a loss. |
| `SoundBank` | Every sound goes through one bank in `scenes/main.tscn`; tests assert on its counts. |
| `Fx` and `Shake` | A crate settling on its mark punches and bursts, a teleport flashes, the solved panel's stars pop one at a time; the board shakes for a crate dropping into a pit and for a solve, and nothing else. |

## How it is put together

```
levels/      level_01.txt ... level_24.txt: header, picture, optional second picture
scripts/     puzzle.gd        the rules, as bytes and arithmetic
             solver.gd        breadth-first search: par, hints, proof of a dead board
             level_builder.gd text <-> Puzzle
             level_spec.gd    one parsed level: title, par, solution, board
             campaign.gd      wings, stars, unlocking
             progress_store.gd  saved records
             game.gd          the Session autoload
             board_view.gd    sprites and animation, driven by move reports
             level.gd         the main scene: input, wiring, the background search
             ui/hud.gd, ui/level_select.gd   both build themselves in code
scenes/      main.tscn
tools/       solve_levels.gd  par and solution for a level file; --analyse for dead ends
tests/unit/  234 headless tests
```

`BoardView` never keeps state between moves. Each animation starts by putting every sprite where the puzzle says things are now and then replays the single move from the report `Puzzle.move()` leaves behind, so the picture cannot drift from the rules, and an undo is a redraw.

## Map symbols

A level file is a few `key: value` lines and a picture:

```
title: Brake
par: 13
solution: RRDDUURRDDUUR

############
#@$~~~.~~.*#
#####$##$###
#####.##.###
#####*##*###
############
```

| Symbol | Means |
| --- | --- |
| `#` | wall (a space, or any character not listed here, is wall too) |
| `.` | floor |
| `@` | the mover |
| `&` | the mover on a plain mark |
| `$` | plain crate |
| `+` | plain crate on a plain mark |
| `*` | mark for any crate |
| `a` `b` `c` | coloured crates |
| `A` `B` `C` | the marks only they satisfy |
| `~` | ice |
| `o` | pit |
| `,` | pit already filled |
| `x` `y` `z` | pressure plates |
| `X` `Y` `Z` | the gates they open |
| `^` `v` `<` `>` | one-way tiles |
| `1` `2` `3` | teleporters; the two cells with the same digit are a pair |

The picture shows whatever is on top. To start a crate or the mover on a special floor, add a second picture after a line reading `under:` with the floor's symbol in the same cell; nothing else in it is read.

## Adding a level

1. Draw it. Put the file anywhere while you work on it, with `par: 0` and an empty `solution:`.
2. Solve it with the game's own solver:

   ```bash
   tools/godot.sh --headless --path games/shift --script res://tools/solve_levels.gd \
       -- /absolute/path/to/draft.txt --analyse
   ```

   It prints par, how many of the moves are pushes, a shortest solution, and with `--analyse` how many of the positions the level can reach are dead ends. Unsolvable levels and searches that outgrow the budget are reported as such. A level with almost no dead positions has no wrong moves in it, and is an errand, not a puzzle.
3. Copy the par and the solution into the header, name the file `levels/level_NN.txt` and, if it starts a new wing, add the wing to `Campaign.WINGS`. Levels are numbered in play order, four to a wing.
4. `tools/verify.sh shift`. The suite will hold the new file to the same standard as the shipped ones: it must parse, start unsolved and alive, replay its stored solution to a win in exactly par, and have that par confirmed by a fresh search.

More recipes, the rules that must keep holding and where the game should go next are in [CONTRIBUTING.md](CONTRIBUTING.md).

The framework lives in `addons/godotgo`, symlinked to `framework/addons/godotgo`.
