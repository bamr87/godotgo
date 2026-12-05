# Cascade

> Collapse puzzler: pop colour groups, earn bombs, line clearers and prisms from the big ones, and set them off in chains. Sixteen Journey levels with objectives and stars, and an endless Surge mode where the board keeps rising.

```bash
tools/run.sh cascade          # play
tools/verify.sh cascade       # check, lint, test and smoke-boot
tools/test.sh cascade board   # only the suites whose name matches
```

## How it plays

Pop any group of two or more touching tiles of the same colour. What was above them falls, and a column emptied outright is closed up by the columns to its right sliding over. A group of `n` pays `n * (n - 1)`, so six tiles taken together pay 30 and the same six taken as three pairs pay 6: grow a group before you spend it.

**Big groups leave a special behind**, in the cell you popped:

| Group | Leaves | When it is popped it clears |
| --- | --- | --- |
| 5 or 6 | a **bomb**, in the group's colour | the three-by-three around it |
| 7 or 8 | a **line clearer**, in the group's colour | its whole row and column |
| 9 or more | a **prism**, which has no colour | every tile of the commonest colour on the board |

A bomb or a line clearer is still a tile of its colour: it joins groups, and popping the group sets it off. Any special can also be set off by itself. **A blast sets off every special it catches**, and that is the cascade the game is named for: each link of a chain pays ten points a tile multiplied by its place in the chain, so the third blast pays triple. Everything resolves before anything falls, and nothing matches by itself afterwards, so a chain is always one you set up.

**Blockers.** *Stone* never matches; a pop beside it or any blast breaks it. *Ice* locks a tile: the first hit (a pop beside it, or a blast) only frees it, and then it plays like any other tile.

Hover a group, or put the cursor on it, and the game shows what popping it would do before you commit: the group lights up, everything the chain would take is tinted, and the panel reads out the points and the special it would leave. Leave the board alone for a few seconds, or press `H`, and the best pop pulses.

### Journey

Sixteen levels, each with an objective, a move budget and three stars:

- reach a score, break every stone, clear a number of tiles, collect a number of one colour, or clear the whole board;
- meeting the objective is one star and does not end the level. Keep popping to raise the score to the second and third star, or bank the level with `N`: every unused move is worth 30 points, an empty board another 500, and a board left with only 1–5 tiles a smaller near-clear bonus (250 for one tile, down to 50 for five);
- a level is lost when the moves or the legal pops run out with the objective unmet;
- a star on a level unlocks the next. The level map shows them all.

### Surge

No objective and no end. A new row pushes up from the bottom on a clock that keeps getting faster, and the run is over when a row arrives while a column is over the line at the top. Popping buys room; a chain, or a group big enough to leave a special, freezes the rise for a moment. `E` calls the next row early for points. The five best runs are kept. Rows come from a seed shown in the panel, and "Again, same seed" replays the run row for row.

## Controls

| | Mouse | Keyboard | Gamepad |
| --- | --- | --- | --- |
| Move the cursor | move the pointer | arrows or WASD | left stick or d-pad |
| Pop | left click | Space or Enter | A |
| Hint | | `H` | X |
| Bank the level / next level | | `N` | RB |
| Call a row early (Surge) | | `E` | Y |
| Restart | | `R` | Back |
| Pause | | Esc or `P` | Start |
| Menus | click | arrows and Enter, Esc to back out | d-pad and A, B to back out |

Actions, for the screenshot driver and for tests: `move_up move_down move_left move_right pop restart next_level hint raise pause`.

## Levels

A Journey level is an entry in `LevelBuilder.LEVELS` (`scripts/level_builder.gd`). It is either authored as a text file in `levels/`, parsed by the framework's `TextGrid`, or grown from a seed:

```gdscript
{"id": "quarry", "name": "Quarry", "file": "quarry",
 "objective": {"type": "stones"}, "moves": 12, "stars": [550, 1040], "tip": "..."},
{"id": "bedrock", "name": "Bedrock", "width": 10, "height": 8, "colours": 4, "seed": 20260913,
 "extras": {"stones": 10}, "objective": {"type": "stones"}, "moves": 16, "stars": [390, 730], "tip": "..."},
```

Map symbols, one character per cell:

| Symbol | Means |
| --- | --- |
| `.` | empty |
| `a` to `e` | a plain tile: red, blue, green, gold, violet |
| `A` to `E` | the same tile frozen in ice |
| `1` to `5` | a bomb of colour `a` to `e` |
| `v` to `z` | a line clearer of colour `a` to `e` |
| `*` | a prism |
| `#` | a stone |

A file is settled as it loads, so a level cannot open in a state the rules would never produce. Objective types are `score` (`target`), `stones`, `clear` (`target` or `ratio`), `collect` (`colour`, `target`) and `clear_all`. A generated level's `extras` may ask for `stones`, `iced`, `bombs`, `lines` and `prisms`.

### Adding a level

1. Add the entry to `LevelBuilder.LEVELS`, and its file to `levels/` if it is authored. Boards up to 12 by 10 fit the screen.
2. Solve it:

   ```bash
   RUN="tools/godot.sh --headless --path games/cascade --script"
   $RUN res://tools/solve_levels.gd -- --only=<id>            # how it plays, and suggested stars
   $RUN res://tools/solve_levels.gd -- --only=<id> --seeds=10 # try nearby seeds for a generated level
   $RUN res://tools/solve_levels.gd -- --write                # record every level's solution
   ```

   The tool reports how the hint-following bot and the beam search fare. Set the objective so the bot wins, copy the suggested `stars` in, and run `--write`.
3. `tools/verify.sh cascade`. The suite holds the new level to the same standard as the rest: it loads packed and playable, it fits the screen, following hints alone beats it, and its recorded solution earns three stars inside the move budget when replayed through the real session.

## What it is here to prove

Each sample game exercises a different part of the shared framework. Cascade's share:

| Framework piece | Used for |
| --- | --- |
| `Session` | `scripts/game.gd`. The objective counter as a **threshold** rather than an ending: `objective_reached` fires once as the objective is met and the round plays on for stars. Surge runs the same session with no goal at all. |
| `Rng` | Generated levels, their stones, ice and specials, and every Surge row. A row is a pure function of the seed and its index, so a run replays and row 40 can be asked for directly. |
| `TextGrid` | The authored levels. `LevelBuilder.to_text` renders a board back, so tests assert a whole board as a picture and every level file is proven to round-trip. |
| `ObjectPool` | Tile sprites. Every board redresses the same nodes; unlike Swarm's bullets the pool is deliberately **uncapped**, because a cap would leave real tiles undrawn. |
| `StateMachine` | The board view's phases: `idle`, `popping`, `blasting`, `falling`, `rising`. Not entity AI: it sequences a chain link by link *and* locks input, so a second pop cannot land on cells the board has already vacated. |
| `SaveSystem` | `ScoreStore`: best score, stars and chain per level, and the Surge table. |
| `Shake` | Blasts add trauma; the board and its effects are offset by it and come to rest exactly. |
| `SoundBank` | Every sound. A chain is one note played a step higher for each link, through `play()`'s `pitch`, and tests assert what was heard by `play_count` and the pitches asked for. |
| `Fx` | Per-tile bursts in the tile's colour, floating scores and chain callouts, and the HUD's score punch. |

The rules are in plain `RefCounted` classes with no node in them, so all of them are asserted headlessly against boards written as a few lines of ASCII:

| Script | Holds |
| --- | --- |
| `scripts/board.gd` | Every board rule: groups, specials, blasts, chains, blockers, gravity and the column slide in one pass, Surge's row push |
| `scripts/pop_result.gd` | What one pop did, link by link. The session scores it, the view replays it, and the preview shows it from a copy of the board |
| `scripts/objective.gd` | What a level asks for and how far a pop moves it; stars and bonuses |
| `scripts/solver.gd` | The hint, the greedy bot and the beam search |
| `scripts/surge.gd` | Surge's clock, its freezes and its rows |
| `scripts/level_builder.gd` | The level table and the symbol table, both ways |
| `scripts/board_view.gd`, `scripts/tile.gd`, `scripts/tile_art.gd` | The picture |
| `scripts/level.gd` | The main scene: the wiring between all of the above |
| `scripts/ui/` | The HUD and the menus, built in code from `UiKit` |

Art and sound are generated by the `@project("games/cascade")` function in `tools/gen_assets.py`. The framework lives in `addons/godotgo`, symlinked to `framework/addons/godotgo`. How to change the game is in [CONTRIBUTING.md](CONTRIBUTING.md).
