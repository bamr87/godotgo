# Retro studio toolkit

> The pinned toolkit for retro pixel-art games: what each tool is for, how it is installed and verified, the pixel template, and how sprites, maps and sound reach a Godot game.

GodotGo's pilot is a retro, pixelated top-down action RPG. Godot is the engine it ships on; everything else a small team needs to make one is pinned in [tools/studio-tools.tsv](../tools/studio-tools.tsv) and installed into the workspace with one command. The decision and its trade-offs are [ADR 0003](adr/0003-retro-studio-toolkit.md).

```bash
tools/install_studio.sh                        # everything, checksum-verified (about 1.2 GB)
tools/studio.sh doctor                         # every tool starts
tools/new_game.sh my-rpg --template pixel --title "My RPG"
tools/studio.sh godot my-rpg                   # the pinned editor on it
tools/studio.sh desktop                        # optional: menu entries, then Steam > Add a Non-Steam Game
```

## What is in the kit

| Tool | Version | For | Licence |
| --- | --- | --- | --- |
| [Pixelorama](https://github.com/Orama-Interactive/Pixelorama) | 1.2.4 | Sprites, tiles, animation; exports sprite sheets | MIT |
| [LibreSprite](https://github.com/LibreSprite/LibreSprite) | 1.3 | Sprites and animation in the Aseprite style (it is the open fork of Aseprite's last free release) | GPL-2.0 |
| [LDtk](https://ldtk.io) | 1.5.3 | Level design: auto-tiling rules, entities, multi-room worlds | MIT |
| [Tiled](https://www.mapeditor.org) | 1.12.2 | Tile maps and object layers | GPL-2.0 |
| [Furnace](https://github.com/tildearrow/furnace) | 0.6.8.3 | Chiptune tracker: NES, Game Boy, SNES, Genesis and more sound chips | GPL-2.0 |
| [rFXGen](https://github.com/raysan5/rfxgen) | 5.0 | Retro sound effects in the sfxr style | Zlib |
| [LÖVE](https://love2d.org) | 11.5 | Engine: Lua 2D, for quick prototypes | Zlib |
| [TIC-80](https://tic80.com) | 1.4.1 | Engine: fantasy console, for jam-sized ideas and palette discipline | MIT |
| [Pyxel](https://github.com/kitao/pyxel) | 3.0.1 | Engine: Python retro, the friendliest for AI-written prototypes | MIT |
| [YATI](https://github.com/Kiamo2/YATI) | 2.2.9 | Godot importer: Tiled `.tmx`/`.tsx` to `TileMapLayer` scenes | MIT |
| [godot-ldtk-importer](https://github.com/heygleeson/godot-ldtk-importer) | 2.0.1 | Godot importer: LDtk `.ldtk` to scenes | MIT |

Aseprite itself is paid and not redistributable; buy it on Steam if you prefer it, and everything here that reads LibreSprite's sprite sheets reads its output too. The GPL tools are separate programs you run, not code linked into a game, so their licence does not reach what you ship. The importers are MIT and become part of a game's source when you add them.

The three extra engines are for prototyping an idea before committing to it in Godot. They are installed and launchable; the workspace's gate (`tools/verify.sh`) covers Godot projects only.

## How it is installed

- **Pinned and verified.** Each row of `tools/studio-tools.tsv` carries a version, a URL and a SHA-256. Where the release publishes a digest the pin is that digest; LDtk, LÖVE and the LDtk importer publish none, so theirs were recorded from a first download (trust on first use, noted in the file). A row without a checksum is refused, and a mismatch deletes the download.
- **Inside the workspace, gitignored.** Apps go to `.studio-bin/<tool>/` with a launcher in `.studio-bin/bin/`; Godot addons go to `vendor/<tool>/`. Nothing is written to the system, so SteamOS's read-only root is never touched. `tools/install_studio.sh --uninstall` removes it all.
- **AppImages are extracted**, not mounted, so they need no FUSE and run from inside a Flatpak sandbox such as VS Code's.
- **Pyxel** gets its own venv built with the host's Python, with `--no-index --no-deps` so only the verified wheel is installed.
- **Bumping a tool** means changing its version, URL and SHA-256 together, then `tools/install_studio.sh --force <tool>` and `tools/studio.sh doctor`.

`tools/install_studio.sh --list` shows what is pinned and what is installed. The kit is Linux x86_64 only.

## Running the tools

`tools/studio.sh <tool> [args]` launches a tool. From inside a Flatpak sandbox (Claude Code in VS Code on SteamOS) it starts the tool on the host with `flatpak-spawn --host`, where it gets the real display, GPU, audio and gamepads. `tools/studio.sh doctor` starts each tool once without a window where the tool has a switch for it, and reports which ones it could only check were installed. It exits 1 when a tool fails to start or is not installed, so after installing only part of the kit, read its list rather than its exit code. A tool starts in the directory you call it from, so `tools/studio.sh tiled map.tmx` takes a path relative to where you are.

`tools/studio.sh desktop` writes `GodotGo: <tool>` entries to `~/.local/share/applications`, including the pinned Godot's project manager. On SteamOS, add them to Steam with Games, Add a Non-Steam Game to My Library, and they launch from Game Mode with controller support. `tools/studio.sh desktop --remove` takes them out again.

## The pixel template

`tools/new_game.sh <slug> --template pixel` starts a top-down action RPG with:

- **A pixel-perfect display:** a 320×180 world in `viewport` stretch mode with integer scaling and aspect `expand`. That is 6× on a 1080p screen and 4× on a Steam Deck's 1280×800, where the extra 20 rows are shown rather than letterboxed. Nearest texture filtering, 2D transforms and vertices snapped to whole pixels, unsmoothed fonts, and the Compatibility renderer, which also exports to the web.
- **Keyboard and gamepad bindings** for `move_*`, `attack`, `interact`, `dash`, `pause` and `restart`.
- **Rules in the session:** hearts with an invulnerability window after each hit, and collectibles that count towards the objective.
- **A player** with 8-way movement, 4-way facing for sprite sheets, a dash on a cooldown and an `attacked` signal.
- **Physics layers** 5 `enemies`, 6 `hitboxes` and 7 `hurtboxes` on top of the shared 1–4.
- **21 tests**, including `test_pixel_contract.gd`, which fails if any display setting above drifts.

## From tool to game

| Asset | Make it in | Bring it into Godot |
| --- | --- | --- |
| Sprites and animation | Pixelorama or LibreSprite: export a PNG sprite sheet, one row per animation | Import the PNG (nearest filtering is already the default) and build `SpriteFrames` on an `AnimatedSprite2D` from the sheet |
| Tilesets | Pixelorama or LibreSprite, 16×16 tiles | A `TileSet` on a `TileMapLayer`, or through the map importers below |
| Maps | Tiled | `tools/studio.sh addon yati <game>`, then drop `.tmx` files in the game; each imports as a `TileMapLayer` scene |
| Maps | LDtk | `tools/studio.sh addon ldtk-importer <game>`, then drop `.ldtk` files in the game |
| Music | Furnace | Export WAV or OGG into the game; play with an `AudioStreamPlayer` |
| Sound effects | rFXGen | Export WAV into the game |

`tools/studio.sh addon` *copies* the importer into the game and enables it in `project.godot`, rather than linking it: a game that imports `.tmx` files cannot be checked, tested or exported without its importer, so the importer becomes part of the game's committed source and CI has it too. Each copy carries a `VENDORED.txt` naming the release, licence and checksum it came from. The workspace's lint skips `addons/`, so vendored code is loaded but never reformatted.

Checked on Godot 4.7.2: both importers load in the editor without errors, and YATI imports a Tiled map into a `TileMapLayer` with the right tiles in the right cells. The LDtk importer has not yet been run against a real `.ldtk` file here.

## Hand-made art and the generated-assets rule

The constitution says placeholder art is generated, never drawn (`tools/gen_assets.py`, checked byte for byte in CI). That still holds for the sample games and the template, which draws its player in code. [Amendment 0003](amendments/0003-authored-and-ai-assets.md) lets a game also commit authored art, hand-made or AI-generated, outside that check. Until it is ratified, keep authored art out of committed games. Keeping each asset's editable source (`.pxo`, `.ase`, `.ldtk`, `.fur`) beside its export is recommended, not required.
