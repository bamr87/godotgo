# Gem Grove

> Collect the gems, dodge the slimes. A retro demo built with every studio tool.

A top-down retro action-RPG starting point. Note: the studio tooling this README mentions (`tools/studio.sh`, `docs/retro-studio.md`, `templates/pixel`) is added by godotgo#40 and is not on `main` yet; those commands and links work only once #40 has landed.

```bash
tools/run.sh gem-grove          # play
tools/verify.sh gem-grove       # check, test and smoke
tools/studio.sh godot gem-grove # open it in the pinned editor (needs #40)
```

What the template sets up:

- **Pixel-perfect display.** A 320×180 world drawn at a whole multiple of its size (6× on 1080p, 4× on a Steam Deck with 20 extra rows rather than black bars), nearest filtering, snapped 2D transforms, no font smoothing and the Compatibility renderer. `tests/unit/test_pixel_contract.gd` fails if any of them drifts.
- **Keyboard and gamepad.** `move_*` (WASD, arrows, d-pad, left stick), `attack` (J, Space, X), `interact` (E, Enter, A), `dash` (K, Shift, B), `pause` (Esc, Start), `restart` (R, Back).
- **Rules in the session.** `scripts/game.gd` adds hearts, an invulnerability window after each hit and collectibles to the framework's `Session`.
- **A player.** `scripts/player.gd`: 8-way movement, 4-way facing for sprite sheets, a dash with a cooldown, and an `attacked` signal to hang a hitbox on.
- **Physics layers** 5 `enemies`, 6 `hitboxes`, 7 `hurtboxes` on top of the workspace's shared 1–4.

The studio toolkit (`docs/retro-studio.md`, added by #40) supplies the rest: Pixelorama or LibreSprite for sprites, LDtk or Tiled for maps (`tools/studio.sh addon ldtk-importer gem-grove` brings the importer in), Furnace and rFXGen for music and sound.

The framework lives in `addons/godotgo`, symlinked to `framework/addons/godotgo`.
