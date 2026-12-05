extends SceneTree
## Boots a GodotGo game for real, drives it with scripted input, captures PNG
## screenshots and reports the session state as JSON.
##
## This is the piece `tools/smoke.sh` cannot be: smoke boots with `--headless`,
## which selects the dummy renderer, so it proves a scene loads but produces no
## pixels and reads no gameplay. This one runs a real rendering backend, so it
## can answer "what does the game look like after the player does X".
##
## Launched with `--script`, never `--headless`. Arguments come after `--`:
##
##   --scene=res://path.tscn   scene to run (default: the project's main scene)
##   --out=/abs/dir            where screenshots land (default: /tmp/godotgo-shots)
##   --steps=a,b,c             the script to perform (default: wait:90,shot:boot)
##   --settle=N                frames to wait before the first step (default: 30)
##   --free-mouse              never let the game keep the pointer captured
##
## Steps, comma separated, performed in order:
##
##   wait:N            advance N frames
##   press:ACTION:N    hold an input action for N frames, then release it
##   tap:ACTION        press and release across a single frame
##   mouse:X:Y         move the pointer to X,Y in viewport pixels
##   click:X:Y         move there, then press and release the left button
##   shot:NAME         write NAME.png
##   state             print one JSON line of the session state
##
## `state` reports the framework session, plus whatever the game's `Game`
## autoload returns from an optional `debug_state() -> Dictionary`, so a game
## can expose its own vocabulary (lives, wave, level) without the driver
## knowing any of it.
##
## Normally you do not invoke this directly: drive.sh next to it wraps the
## container, Xvfb and the software-Vulkan environment. Directly, from the
## workspace root, it looks like this - note the ABSOLUTE script path, because
## this file lives outside every Godot project and res:// cannot address it:
##
##   godot --path games/leap --audio-driver Dummy \
##     --script "$PWD/.claude/skills/run-godotgo/driver.gd" \
##     -- --out=/tmp/shots --steps=wait:60,shot:spawn,press:move_right:45,state
##
## Exit code is 0 when every step ran, 1 if a step was malformed or a screenshot
## could not be written, so a caller can trust the run rather than grep for it.

const DEFAULT_STEPS := "wait:90,shot:boot,state"
const DEFAULT_OUT := "/tmp/godotgo-shots"

var _out_dir := DEFAULT_OUT
var _steps: PackedStringArray = []
var _settle := 30
var _status := 0
var _shots := 0
var _free_mouse := false


func _initialize() -> void:
	var scene_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--scene="):
			scene_path = arg.trim_prefix("--scene=")
		elif arg.begins_with("--out="):
			_out_dir = arg.trim_prefix("--out=")
		elif arg.begins_with("--steps="):
			_steps = arg.trim_prefix("--steps=").split(",", false)
		elif arg.begins_with("--settle="):
			_settle = maxi(0, int(arg.trim_prefix("--settle=")))
		elif arg == "--free-mouse":
			_free_mouse = true
		else:
			_fail("unknown argument %s" % arg)
			return
	if _steps.is_empty():
		_steps = DEFAULT_STEPS.split(",", false)
	if scene_path.is_empty():
		scene_path = str(ProjectSettings.get_setting("application/run/main_scene", ""))
	if scene_path.is_empty():
		_fail("no --scene given and this project has no main scene")
		return
	if DirAccess.make_dir_recursive_absolute(_out_dir) != OK:
		_fail("cannot create output directory %s" % _out_dir)
		return

	var packed := load(scene_path) as PackedScene
	if packed == null:
		_fail("cannot load scene %s" % scene_path)
		return
	# Made the tree's current scene, as it would be in a normal launch. A game
	# restarts with reload_current_scene(), and with no current scene that does
	# nothing: the session was reset, nothing was reloaded, and every step after
	# a restart drove a dead game.
	var scene := packed.instantiate()
	root.add_child(scene)
	current_scene = scene
	print("[driver] scene=%s out=%s steps=%d" % [scene_path, _out_dir, _steps.size()])
	_drive()


## The step machine. Runs as a coroutine so a screenshot can wait for the frame
## it is meant to photograph to actually be drawn.
func _drive() -> void:
	# Nothing is on screen for the first few frames: the window is still being
	# sized and the game's own _ready work has not run. Photographing before
	# this settles gives a black rectangle that looks like a crash.
	await _frames(_settle)

	for step in _steps:
		var parts := step.split(":", false)
		if parts.is_empty():
			continue
		match parts[0]:
			"wait":
				if parts.size() != 2:
					_fail("wait needs a frame count: %s" % step)
					break
				await _frames(int(parts[1]))
			"press":
				if parts.size() != 3:
					_fail("press needs an action and a frame count: %s" % step)
					break
				if not InputMap.has_action(parts[1]):
					_fail("no such input action: %s" % parts[1])
					break
				_send(parts[1], true)
				await _frames(int(parts[2]))
				_send(parts[1], false)
				await _frames(1)
			"tap":
				if parts.size() != 2:
					_fail("tap needs an action: %s" % step)
					break
				if not InputMap.has_action(parts[1]):
					_fail("no such input action: %s" % parts[1])
					break
				_send(parts[1], true)
				await _frames(1)
				_send(parts[1], false)
				await _frames(1)
			"mouse", "click":
				if parts.size() != 3 or not parts[1].is_valid_float() or not parts[2].is_valid_float():
					_fail("%s needs X and Y in viewport pixels: %s" % [parts[0], step])
					break
				var at := Vector2(float(parts[1]), float(parts[2]))
				_move_pointer(at)
				await _frames(1)
				if parts[0] == "click":
					_send_button(at, true)
					await _frames(1)
					_send_button(at, false)
					await _frames(1)
			"shot":
				if parts.size() != 2:
					_fail("shot needs a name: %s" % step)
					break
				await _capture(parts[1])
			"state":
				_report_state()
			_:
				_fail("unknown step %s" % step)
				break

	print("[driver] done: %d screenshot(s) in %s" % [_shots, _out_dir])
	# Let the last frame finish before tearing the tree down, so a screenshot
	# written on the final step is flushed.
	await _frames(2)
	quit(_status)


## Drives an action two ways at once, because the games read input two ways.
##
## Input.action_press() only moves the polled state that is_action_pressed()
## reads, which is what the character controllers use. It dispatches no event at
## all, so a game reading _unhandled_input() never hears it - Shift takes every
## move that way and sat at "Moves 0" through a whole run of taps. Feeding an
## InputEventAction through parse_input_event() covers that half, and also
## updates the polled state, so sending both is safe rather than doubled: the
## two land in the same frame and a just_pressed edge still fires once.
func _send(action: String, pressed: bool) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)
	if pressed:
		Input.action_press(action)
	else:
		Input.action_release(action)


## Moves the pointer by sending the event a real mouse would. A game that
## follows the pointer from InputEventMouseMotion, and every Control, sees it.
## A game that polls get_global_mouse_position() instead only sees it where the
## display server lets a program move the cursor: X11 and Xvfb do, Wayland does
## not, so the warp is attempted and its failure is not an error.
func _move_pointer(at: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = _to_window(at)
	motion.global_position = motion.position
	Input.parse_input_event(motion)
	root.warp_mouse(at)


func _send_button(at: Vector2, pressed: bool) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = pressed
	button.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	button.position = _to_window(at)
	button.global_position = button.position
	Input.parse_input_event(button)


## An injected event is read as window pixels and then mapped into the viewport
## by the stretch transform, so a step written in viewport pixels has to be
## mapped the other way first. With a window the size of the viewport this is
## the identity; in a headless run, where the window is 64 pixels square, it is
## the difference between clicking the board and clicking nothing.
func _to_window(at: Vector2) -> Vector2:
	return root.get_final_transform() * at


## Counts PHYSICS frames, not rendered ones. Gameplay lives in _physics_process,
## which Godot ticks at a fixed 60 Hz, so 60 here is one second of game time no
## matter how fast the renderer is going. Counting rendered frames instead makes
## every step's duration depend on the GPU: under Xvfb with software rendering
## and no vsync the engine free-runs at around 150 fps, so `press:move_right:90`
## moved the hero for 0.6 s rather than the 1.5 s it reads as.
func _frames(count: int) -> void:
	for _i in maxi(count, 0):
		await physics_frame
		# On a real desktop a first-person game capturing the pointer captures
		# the pointer of whoever is sitting at the machine. Hand it straight
		# back; nothing here sends relative mouse motion anyway.
		if _free_mouse and Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Writes the root viewport to a PNG. The await is the whole trick: the viewport
## texture only holds the finished frame after the server has drawn it, so
## capturing from inside a process frame photographs the frame before.
func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if image == null or image.is_empty():
		_fail("viewport gave no image for %s; is this running with --headless?" % name)
		return
	var path := _out_dir.path_join("%s.png" % name)
	if image.save_png(path) != OK:
		_fail("cannot write %s" % path)
		return
	_shots += 1
	print("[driver] shot %s %dx%d" % [path, image.get_width(), image.get_height()])


## One JSON line, so a caller can parse the run instead of reading prose.
func _report_state() -> void:
	var game := root.get_node_or_null(^"Game")
	if game == null:
		print('[driver] state {"game":null}')
		return
	var state := {
		"state": game.state,
		"state_name": ["READY", "PLAYING", "PAUSED", "WON", "LOST"][game.state],
		"score": game.score,
		"progress": game.progress,
		"goal": game.goal,
		"time_left": snappedf(game.time_left, 0.1),
		"elapsed": snappedf(game.elapsed, 0.1),
	}
	if game.has_method(&"debug_state"):
		var extra: Variant = game.call(&"debug_state")
		if extra is Dictionary:
			state.merge(extra as Dictionary, true)
	print("[driver] state %s" % JSON.stringify(state))


func _fail(message: String) -> void:
	printerr("[driver] %s" % message)
	_status = 1
