---
name: framework
description: Reference for the shared GodotGo framework API (Session, SaveSystem, ObjectPool, StateMachine, Rng, TextGrid, Shake, SoundBank, Fx, Parallax, DebugOverlay, GodotGoTest). Use before writing gameplay code in any project, or when deciding whether something belongs in a game or in the framework.
allowed-tools: Read Glob Grep
---

The framework lives in `framework/addons/godotgo/` and is symlinked into every game as `addons/godotgo`. Every class is a global `class_name`, so no preload is needed.

This is a summary. Every member's exact signature and doc comment is in `docs/reference/framework-api.md`, generated from the scripts by `python3 tools/gen_framework_api.py`; read it when you need one this page leaves out. The reasoning behind each piece is `docs/framework.md`.

## Session (`core/session.gd`)

The round lifecycle. Each game registers a subclass as the autoload `Game`.

```gdscript
extends Session          # scripts/game.gd, autoload "Game"
func collect() -> bool:
    if not advance(): return false
    add_score(10)
    return true
```

State: `READY, PLAYING, PAUSED, WON, LOST`. Data: `score`, `progress`, `goal`, `time_limit`, `time_left`, `elapsed`. Methods: `start(goal, limit)`, `add_score(n)`, `advance(n)`, `objective_complete()`, `is_playing()`, `is_over()`, `tick(delta)`, `pause()`, `resume()`, `win()`, `lose(reason)`, `summary()`, `reset()`. Signals: `state_changed`, `score_changed`, `progress_changed`, `time_changed`, `objective_reached`, `won`, `lost`.

Two behaviours worth knowing: `objective_reached` fires exactly once per round, and `time_changed` is throttled to tenths of a second because that is all any HUD displays. `start()` prints the `[godotgo] session start` line that `tools/smoke.sh` looks for.

## SaveSystem (`core/save_system.gd`)

Static, versioned JSON slots under `user://saves/`. `store(slot, dict)`, `fetch(slot, fallback)`, `has_slot`, `erase`, `slots()`, `sanitize`, `path_for`. A slot written by a newer schema version is refused rather than misread, and corrupt files fall back instead of raising. `store` is atomic (scratch file, then rename), so an interrupted save keeps the previous one.

## ObjectPool (`util/object_pool.gd`)

A Node. Set `scene`, optionally `initial_size` and `max_size`. `acquire()` returns an instance that is **not** in the tree, for the caller to place; `release(node)` removes it from the tree and takes it back. `release_all()`, `in_use()`, `available()`, `created()`. A pooled scene may implement `pool_acquired()` and `pool_released()` to reset itself.

## StateMachine (`util/state_machine.gd`)

A RefCounted FSM built from callables, so entity behaviour needs no node hierarchy. `add_state(name, on_update, on_enter, on_exit)`, `start(name)`, `transition_to(name)`, `update(delta)`, `current`, `previous`, `time_in_state`, signal `transitioned`.

## Rng (`util/rng.gd`)

Deterministic randomness: `Rng.new(seed)`, `reseed`, `get_state`/`set_state`, `randi_range`, `randf_range`, `chance`, `pick`, `shuffled`, `weighted_pick`, `direction`, `point_in_rect`. Seeding is what makes spawn patterns and shuffles testable.

## TextGrid (`util/text_grid.gd`)

ASCII level maps. `TextGrid.parse(text)`, `TextGrid.from_file(path)`, `at`, `cell`, `set_at`, `find_first`, `find_all`, `find_any`, `count`, `in_bounds`, `clone`, `to_text`. Out-of-bounds reads return `TextGrid.EMPTY` rather than erroring.

## Shake (`util/shake.gd`)

A RefCounted trauma model for screen shake, holding no node. `Shake.new(seed)`, `add(amount)` (0.2 a tap, 0.5 a hit, 0.9 the big one; capped at 1), `update(delta)` once a frame, then apply `offset()` (a Vector2 within `max_offset`) and `roll()` (radians within `max_roll`) to a camera. Output scales with trauma squared and is exactly zero once decayed. `trauma`, `decay`, `frequency`, `is_active()`, `strength()`, `stop()`.

## SoundBank (`util/sound_bank.gd`)

A Node that plays named sounds on shared voices. `add(name, stream, volume_db)` or the exported `streams` dictionary, then `play(name, pitch_variation, volume_db, pitch)` (raise `pitch` along a chain for a rising run from one file), which returns false when muted, unknown, or the same sound started less than `min_interval` ago. `play_count(name)`, `total_plays()` and the `played` signal make sound assertable headlessly. `voices`, `bus`, `muted`, `silent`, `has`, `sounds()`, `reset_counts()`, `stop_all()`. Headless, the bank is `silent`: it counts every sound and starts none, because Godot reports a sound still playing at a headless quit as a leak and `tools/smoke.sh` fails on it. Use a bank rather than a bare `AudioStreamPlayer` for effects.

## Fx (`util/fx.gd`)

Static one-line feedback for 2D, each cleaning up after itself: `Fx.burst(parent, at, color, amount, speed, lifetime, size)`, `Fx.popup(parent, at, text, color, rise, lifetime, font_size)`, `Fx.punch(node, amount, duration)` and `Fx.flash(node, color, duration)`. `burst` and `popup` need a parent that is in the tree and return the node they added; `punch` and `flash` return the tween and always settle back at the node's resting scale and colour.

## Parallax (`util/parallax.gd`, `util/parallax_layer_spec.gd`)

A Node2D that builds a layered scrolling background from data. Each `ParallaxLayerSpec` (a Resource) is `texture`, `scroll_scale` (0 pinned to the screen, 1 moves with the world; far layers small), `autoscroll` (drift in px/s; give it only along a repeating axis, since along any other the layer drifts away for good), `offset`, `scale`, `modulate`, `repeat_x`/`repeat_y` and `fill_below` (a colour band under a horizon so a low camera never sees its edge). `ParallaxLayerSpec.new(texture, scroll, drift)`; `resource_name` names the built node. Set `Parallax.layers` farthest first and it builds one `Parallax2D` each in `_ready`, with `repeat_size` equal to the drawn tile and `repeat_times` from `copies_needed(tile, view, zoom)` for its `view_size` (default: the viewport) at `min_zoom`. `build()`, `add_layer(spec)`, `built_layers()`, `spec_of(layer)`, `cover_size()`, `copies_for(spec)`. Place it in the world (not under a `CanvasLayer`) before the level; with no camera only `autoscroll` moves it. Never centre the layer sprite yourself: the copy count assumes the texture starts at the node's origin. `repeat_times = n` draws `ceil(n/2)` copies ahead of the original and `floor(n/2)` behind, so set it from `copies_needed`, never by hand.

## DebugOverlay (`ui/debug_overlay.gd`)

A CanvasLayer that builds its own label. Add the node and press F3. It shows frames per second, the current scene and, when a `Game` autoload exists, the session state, progress, score and clock. `lines()` returns the same text for tests.

## GodotGoTest (`testing/test_case.gd`)

The test base class. Beyond the `assert_*` family it gives you `add_scene`, `add_node`, `free_node` (tolerates already-freed nodes), `physics_frames(n)`, `record(signal)` (an array that fills with emitted arguments and is disconnected afterwards), `add_floor_2d()`, `add_floor_3d()`, `skip(reason)`, `is_headless()` and `fast_forward(n)`, which runs game time `n` times faster for the rest of the test by raising the tick rate with the time scale (so each physics step is unchanged) and restores the engine afterwards; use it for any test that plays more than a few seconds.

## Where does code belong?

In the framework if two games would otherwise write it, and it can be tested without a scene. In the game otherwise. Changing the framework means updating `framework/tests/unit/` in the same edit; `tools/verify.sh framework` is the gate.
