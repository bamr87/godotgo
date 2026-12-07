# The GodotGo framework

> Why each piece of the shared `addons/godotgo` framework exists, how a game uses it, and the behaviours that are easy to trip over; the member-by-member API is generated separately.

`framework/addons/godotgo/` is a normal Godot 4 addon. Every game in this workspace symlinks it as `addons/godotgo`, so there is one copy and one place to change. This page is the reasoning behind each piece; every class, signal, property and method, with its doc comment, is in the generated [framework API reference](reference/framework-api.md) (`python3 tools/gen_framework_api.py` rebuilds it, and `tools/verify.sh` warns when it is stale).

Run its own suite with `tools/verify.sh framework`.

## Session

`core/session.gd`. The round lifecycle, and the spine of every game here.

```gdscript
# games/<slug>/scripts/game.gd, registered in project.godot as Game="*res://scripts/game.gd"
extends Session

const POINTS_PER_ORB := 100

func collect_orb() -> bool:
	if not advance():
		return false
	add_score(POINTS_PER_ORB)
	return true
```

A round goes from `READY` to `PLAYING`, can pause and resume, and ends `WON` or `LOST`. `start(goal, limit)` begins one (0 means no counted objective, or no countdown), `add_score` and `advance` only count while it is running, and `win`/`lose` are terminal. Tests call `tick(delta)` directly to step the clock exactly. The full member list is in the [reference](reference/framework-api.md#session).

Three details worth knowing:

- **`objective_reached` fires exactly once per round**, even if the player keeps collecting past the goal.
- **`time_changed` is throttled to tenths of a second.** No HUD displays more precision, and a signal per frame would rebuild a string sixty times a second for no visible change.
- **`start()` prints `[godotgo] session start: ...`**, which is what `tools/smoke.sh` waits for to prove a game actually booted.

The reason a session is a plain `Node` holding no scene references is that it makes rules testable without a display. A game's whole rulebook can be asserted in a few milliseconds, and the scene layer becomes wiring.

## SaveSystem

`core/save_system.gd`, all static. Slots are JSON files under `user://saves/`, wrapped in an envelope carrying a schema `version` and a timestamp.

```gdscript
SaveSystem.store("progress", {"level": 3, "best_moves": 42})
var data := SaveSystem.fetch("progress", {"level": 1})
```

A slot written by a newer `VERSION` is refused and the fallback returned, rather than half-read; corrupt JSON does the same without printing an engine error. Slot names are sanitised to `[a-z0-9_-]`, so a name from user input cannot escape the directory.

`store()` writes the envelope to `<slot>.json.tmp` and renames it over the slot only once the write has succeeded, so a crash, a kill or a full disk mid-save leaves the previous save intact rather than a truncated file that `fetch()` would discard. A failed write returns the error and leaves the old slot untouched; `erase()` also clears a stale scratch file.

## ObjectPool

`util/object_pool.gd`, a `Node`. Set `scene`, optionally `initial_size` and `max_size`.

```gdscript
var bullet := pool.acquire()      # not in the tree yet
if bullet:
	add_child(bullet)
	bullet.global_position = muzzle.global_position
# later
pool.release(bullet)              # removed from the tree, back in the pool
```

`acquire()` deliberately returns an un-parented instance so the caller decides where it lives. A pooled scene may implement `pool_acquired()` and `pool_released()` to reset itself. `release()` reports a node the pool never handed out instead of silently accepting it, and leaving the tree frees spares plus any instance that was handed out, never released and never parented, since nothing else owns those.

## StateMachine

`util/state_machine.gd`, a `RefCounted` built from callables, so entity behaviour needs no node hierarchy and can be tested on its own.

```gdscript
var fsm := StateMachine.new()
fsm.add_state(&"idle", _idle_update)
fsm.add_state(&"chase", _chase_update, _on_chase_enter)
fsm.start(&"idle")
# in _physics_process:
fsm.update(delta)
```

Transitioning to the current state is a no-op rather than a re-entry, and `states()` sorts on the names' text, because a `StringName` array otherwise sorts by hash.

## Rng

`util/rng.gd`. Seeded randomness, because "the same seed produces the same wave" is the only way to test a spawner.

`get_state`/`set_state` save and resume a sequence mid-run, and `reseed` restarts one, which is how Swarm plans any wave directly from its own seed. `shuffled` returns a new array and leaves the input alone.

## TextGrid

`util/text_grid.gd`. ASCII level maps, so levels are diffable, editable anywhere and assertable in tests without opening a scene.

Rows are padded to a common width, blank leading and trailing lines are dropped, and out-of-bounds reads return `TextGrid.EMPTY` rather than erroring, so a builder can look one cell past the edge without guarding every call.

## Shake, SoundBank and Fx

Three small pieces for the same job: making a hit, a pickup or a clear *feel* like one. They are in the framework because every game wants them and each is the same dozen lines wherever it is written.

`util/shake.gd` is a `RefCounted` trauma model. Hits `add()` trauma, it decays by itself, and `offset()` and `roll()` return smooth noise scaled by trauma **squared**, so a tap barely moves the camera and an explosion throws it. It holds no node; apply the two values to a `Camera2D`, a `Camera3D` or a `Control`:

```gdscript
var shake := Shake.new()
shake.add(0.5)                    # something exploded
# in _process:
shake.update(delta)
camera.offset = shake.offset()
camera.rotation = shake.roll()
```

The noise is a function of time and a seed, not a fresh random number per frame, so the camera travels rather than teleports and the same seed shakes the same way every run. A finished shake returns exactly zero, so nothing is left a pixel off.

`util/sound_bank.gd` is a `Node` that plays named sounds on a few shared voices. One `AudioStreamPlayer` per sound cuts a sound off each time it retriggers, and thirty pickups in one frame play thirty times as loud; the bank overlaps sounds across `voices` players and refuses to restart the same sound inside `min_interval`. `play(name, pitch_variation)` varies the pitch a little, which is what stops a repeated effect sounding mechanical, and its fourth argument is the pitch that variation spreads around: step it up along a combo and one file becomes a rising run. It also **counts**: `play_count(name)` lets a headless test assert that the hurt sound played once, with no sound card. The retrigger limit is measured in real time, so a test that triggers the same sound twice in one frame counts one; that is the limit doing its job, and a test that means two sets `min_interval` to 0.

Two rules in it exist because of how Godot retires sound. A voice that is still sounding is never cut short to make room; with every voice busy the new sound is counted and not heard. And in a headless run the bank is `silent`: it accepts and counts every sound and starts none. Godot reports any sound still playing when a headless run quits as leaked objects, and `tools/smoke.sh` fails on every warning, so a game that makes a noise in its first second would fail the gate. **Play a game's effects through a `SoundBank`, not a bare `AudioStreamPlayer`**, and that cannot happen.

`util/fx.gd` is four static one-liners for 2D: `Fx.burst()` (a one-shot spray of particles), `Fx.popup()` (text that rises and fades), `Fx.punch()` (a scale pop) and `Fx.flash()` (a colour flash). Each cleans up after itself. `punch` and `flash` remember the node's resting scale and colour the first time they touch it, so retriggering mid-animation restarts from rest instead of ratcheting the node bigger or leaving it tinted. The default flash colour is brighter than white, because tinting a white sprite white does nothing.

## Parallax

`util/parallax.gd` (a `Node2D`) and `util/parallax_layer_spec.gd` (a `Resource`). A layered scrolling background described as data: each `ParallaxLayerSpec` is a texture, a `scroll_scale` (how far it moves per pixel of camera travel, so 0 is pinned to the screen and 1 moves with the world), an optional `autoscroll` drift, an `offset`, a `scale`, and which axes repeat. The node builds one Godot `Parallax2D` per spec, farthest first.

```gdscript
var parallax := Parallax.new()
parallax.layers = [
	ParallaxLayerSpec.new(preload("res://assets/textures/parallax/stars.png"), Vector2(0.05, 0.0)),
	ParallaxLayerSpec.new(preload("res://assets/textures/parallax/clouds.png"), Vector2(0.12, 0.0), Vector2(-10, 0)),
	ParallaxLayerSpec.new(preload("res://assets/textures/parallax/hills.png"), Vector2(0.5, 0.1)),
]
add_child(parallax)   # layers are built in _ready
```

The scrolling is the engine's; `Parallax2D` replaced `ParallaxBackground`/`ParallaxLayer` in Godot 4.3 and is the one to build on. What it leaves to each game is arithmetic, and a mistake there shows as a gap at the edge of the screen, the one place nobody looks while testing:

- **The repeat size has to equal the drawn tile exactly**, the texture's size times its scale, or a seam opens between copies. The spec computes it (`repeat_size()`), zero along an axis that does not repeat.
- **The default of one extra copy is not always enough, and copies are not drawn evenly.** Two facts about the engine, both measured against 4.7, decide the count. `Parallax2D` wraps the original to within one tile *before* the camera's *unzoomed* top-left corner, whatever the zoom. And with `repeat_times = n` the renderer draws the original plus `n` copies: `ceil(n/2)` ahead of it and `floor(n/2)` behind, not `n` on each side. So the copies ahead must reach the far edge of the widest view, `ahead = ceil(view × (1 + 1/zoom) / (2 × tile))`; the copies behind must reach its near edge once it is zoomed out, `behind = ceil(view × (1/zoom − 1) / (2 × tile))`; and the count is the smallest `n` that splits that way, `max(2 × ahead − 1, 2 × behind, 1)`. A tile a view wide at zoom 1 needs 1; a 480 px tile on a 960 px screen needs 3; a 960 px tile zoomed out to 0.5 needs 3 (two ahead, one behind). `Parallax.copies_needed()` is that formula, and the node applies it per layer for its `view_size` (the viewport by default) at its `min_zoom`, and refits in place when either one changes, the window resizes or the node moves to another viewport. Every copy is a draw on each axis it repeats along, so draw a small texture at a larger `scale` rather than tiling it dozens of times.
- **The sprite starts at the origin** (`centered = false`), because the wrap is of the node's origin; a centred sprite needs half a tile more than the count promises.
- **A horizon has a bottom.** A hills layer that does not repeat vertically ends somewhere, and a camera that looks lower than the art reaches shows the sky beneath it. `fill_below` draws a tile-wide band of a colour (usually the art's bottom row) a whole view tall under the texture, repeated with it.

Put the node in the world rather than under a `CanvasLayer`, so the current `Camera2D` reaches it, and ahead of the level in the tree so it draws behind. With no camera only `autoscroll` moves the layers, which is how Swarm drifts a starfield behind a fixed arena; there the node sits under the floor `ColorRect` with `clip_children` set, so the stars stop at the walls. A spec's `resource_name` names its node, which makes a scene tree and a failing test readable.

Leave the node and its ancestors at the world origin, neither scaled nor rotated: `Parallax2D` places a layer relative to its parent, so a transform there moves the drawn copies off the view the count was made for and can leave a strip at its edge uncovered. An offset is safe only when an ancestor at that same offset clips the layers to its own rect, as Swarm's floor does 16 px in from the corner.

`framework/tests/unit/test_parallax.gd` pans a real `Camera2D`, zoomed out, across the world and asserts the drawn copies cover the view at every step, and runs the same sweep one copy short to prove the check can fail. That sweep takes the renderer's uneven split as given, so a further test reads real frames and asserts every column is covered; it skips in the headless gate and runs wherever there is a renderer, for instance `xvfb-run -a tools/godot.sh --path framework --rendering-driver opengl3 --rendering-method gl_compatibility --script res://addons/godotgo/testing/test_runner.gd -- --filter=parallax`. A first version of this class read `repeat_times` as copies on each side; its own sweep shared that mistake and passed while Swarm's far starfield had a bare band, which an independent review caught from the renderer's source and this pixel test now pins down. The layer art in the games is generated like every other asset: `tools/gen_assets.py` draws peaks, rolling hills, clouds and starfields whose shapes wrap at the edges, so the tiles meet without a seam.

## MaterialMakerLoader

`util/material_maker_loader.gd`, all static. `load_material(dir, name)` returns the exported `.tres` when one exists, and otherwise assembles a `StandardMaterial3D` from whichever PNG maps are next to it. `find_maps(dir, stem)` exposes the discovery step. A packed `_orm.png` is split across the ambient-occlusion, roughness and metallic slots with the right channel selectors, without overriding any map that was exported separately.

## DebugOverlay

`ui/debug_overlay.gd`, a `CanvasLayer`. Add the node; press F3. It builds its own label, so there is no scene to instantiate and no input action to register. It shows frames per second, the current scene, and, when a `Game` autoload exists, the session state, progress, score and clock. `lines()` returns the same text for tests.

## Testing

`testing/test_runner.gd` extends `SceneTree` and is launched with `--script`. It waits one frame so the tree is live, discovers `tests/unit/**/test_*.gd`, runs every `test_*` method of each `GodotGoTest` subclass with `before_each`/`after_each`, drains the deletion queue, prints a summary and exits non-zero on any failure.

`testing/test_case.gd` (`GodotGoTest`) is the base class: the `assert_*` family, scene and node helpers, physics floors, signal recording and `skip`; its [reference entry](reference/framework-api.md#godotgotest) lists them all. Three behaviours shape how tests are written:

- `physics_frames(n)` resumes **inside** the physics frame, so an `Input.action_press` right after it counts as just-pressed.
- `record(signal)` returns an array that fills with emitted arguments and disconnects itself after the test, so nothing leaks into the next one.
- Anything the dummy DisplayServer cannot do, such as mouse capture, must `skip(reason)` when `is_headless()`.
- `fast_forward(n)` runs the game `n` times faster than real time for the rest of the test and restores the engine afterwards. It raises the physics tick rate together with `Engine.time_scale`, so every step keeps its normal length and there are simply more of them; the time scale alone stretches each step, and at twelve times a bullet passes through its target. Physics frames are otherwise tied to the wall clock, so this is what lets a bot play a ten-wave round, or a level from spawn to flag, in seconds. Wall-clock time (the `SoundBank` retrigger limit) does not speed up.

Tests may `await`. Autoloads are live, so reset `Game` in `before_each` and `after_each`.

## McpBridge

`mcp/mcp_bridge.gd` (`GodotGoMcpBridge`) and `mcp/mcp_handlers.gd`. When the [Godot AI](https://github.com/hi-godot/godot-ai) addon is installed and its plugin is loaded, the framework's `plugin.gd` registers five tools into its `McpToolRegistry`, so an agent driving a live editor can also run this workspace's gate: `godotgo_verify`, `godotgo_test`, `godotgo_check`, `godotgo_projects` and `godotgo_framework_api`.

Two properties are deliberate. Godot AI is loaded **by path, never by `class_name`**, and the handler signatures leave `ctx` untyped, so this file parses and runs on a machine that has never installed it; `is_available()` is false there and `register_tools()` returns 0 rather than failing. And the three tools that shell out are declared `deferred`, running on a worker thread and answering through `ctx.send_deferred()`, because a synchronous `OS.execute` would freeze the editor for as long as a verify takes.

`build_specs()` is separate from registration so `framework/tests/unit/test_mcp_bridge.gd` can hand the specs to Godot AI's own validator, which is a better check of its budgets than a copy of its constants.

## Where code belongs

In the framework if two games would otherwise write it and it can be tested without a scene. In the game otherwise. Changing the framework means updating `framework/tests/unit/` in the same edit, and `tools/verify.sh framework` is the gate. The framework should not grow a feature that exists to make one game easier.
