extends GodotGoTest
## The project is wired the way the workspace expects: the session autoload,
## generated art for everything a cell can hold, every sound the game plays,
## and every action reachable from a keyboard and from a gamepad.

const TEXTURE_DIR := "res://assets/textures"
const AUDIO_DIR := "res://assets/audio"
const ACTIONS: Array[StringName] = [
	&"pop",
	&"move_up",
	&"move_down",
	&"move_left",
	&"move_right",
	&"restart",
	&"next_level",
	&"hint",
	&"raise",
	&"pause",
]
const SOUNDS: Array[String] = [
	"pop",
	"pop_big",
	"chain",
	"bomb",
	"line",
	"prism",
	"stone",
	"ice",
	"special",
	"fall",
	"move",
	"select",
	"deny",
	"target",
	"star_1",
	"star_2",
	"star_3",
	"win",
	"lose",
	"row",
	"warn",
	"freeze",
	"clear",
]


func test_game_is_registered_as_the_session_autoload() -> void:
	assert_eq(ProjectSettings.get_setting("autoload/Game", ""), "*res://scripts/game.gd")
	assert_is(Game, Session)


func test_the_main_scene_is_the_level() -> void:
	var path := str(ProjectSettings.get_setting("application/run/main_scene", ""))
	assert_eq(path, "res://scenes/main.tscn")
	var scene := load(path) as PackedScene
	assert_not_null(scene)
	var level := scene.instantiate()
	assert_is(level, Level)
	level.free()


func test_tiles_are_generated_at_one_size_so_they_scale_by_whole_numbers() -> void:
	for letter: String in ["a", "b", "c", "d", "e"]:
		for kind: String in ["tile", "bomb", "line", "ice"]:
			var texture := load("%s/%s_%s.png" % [TEXTURE_DIR, kind, letter]) as Texture2D
			assert_not_null(texture, "%s_%s" % [kind, letter])
			assert_eq(texture.get_size(), Vector2(20, 20), "%s_%s" % [kind, letter])
	for single: String in ["stone", "prism"]:
		var texture := load("%s/%s.png" % [TEXTURE_DIR, single]) as Texture2D
		assert_eq(texture.get_size(), Vector2(20, 20), single)


func test_the_five_colours_differ_in_shape_not_only_in_hue() -> void:
	# Reduce each tile to which pixels are lit by its glyph: the pattern of
	# pixels brighter than the tile's own face. No two colours may share it.
	var shapes: Array[String] = []
	for letter: String in ["a", "b", "c", "d", "e"]:
		var image := (load("%s/tile_%s.png" % [TEXTURE_DIR, letter]) as Texture2D).get_image()
		var face := image.get_pixel(4, 10).get_luminance()
		var shape := ""
		for y in range(4, 16):
			for x in range(4, 16):
				shape += "1" if image.get_pixel(x, y).get_luminance() > face + 0.15 else "0"
		assert_true(shape.contains("1"), "tile_%s has no glyph" % letter)
		assert_false(shapes.has(shape), "tile_%s repeats another tile's shape" % letter)
		shapes.append(shape)


func test_the_interface_art_exists() -> void:
	for file: String in ["cursor", "star_full", "star_empty", "lock", "backdrop"]:
		assert_not_null(load("%s/%s.png" % [TEXTURE_DIR, file]), file)
	assert_eq((load("%s/backdrop.png" % TEXTURE_DIR) as Texture2D).get_size(), Vector2(240, 135))


func test_every_sound_the_game_plays_is_generated() -> void:
	for sound: String in SOUNDS:
		var stream := load("%s/%s.wav" % [AUDIO_DIR, sound]) as AudioStream
		assert_not_null(stream, sound)
		assert_true(stream.get_length() > 0.0 and stream.get_length() < 1.5, sound)


func test_the_chain_is_one_sound_played_at_a_climbing_pitch_not_a_file_per_link() -> void:
	var dir := DirAccess.open(AUDIO_DIR)
	for file: String in dir.get_files():
		assert_false(file.begins_with("chain_"), "%s: the chain note is a single file" % file)
	assert_true(FileAccess.file_exists("%s/chain.wav" % AUDIO_DIR))


func test_every_action_is_bound_to_a_key_and_to_a_gamepad() -> void:
	for action: StringName in ACTIONS:
		assert_true(InputMap.has_action(action), "no %s action" % action)
		var keyboard := false
		var gamepad := false
		for event: InputEvent in InputMap.action_get_events(action):
			keyboard = keyboard or event is InputEventKey
			gamepad = gamepad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		assert_true(keyboard, "%s has no key" % action)
		assert_true(gamepad, "%s has no gamepad binding" % action)


func test_pop_also_answers_to_the_mouse() -> void:
	var mouse := false
	for event: InputEvent in InputMap.action_get_events(&"pop"):
		if event is InputEventMouseButton:
			mouse = (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	assert_true(mouse)


func test_the_cursor_moves_from_the_stick_and_the_d_pad() -> void:
	for action: StringName in [&"move_up", &"move_down", &"move_left", &"move_right"]:
		var stick := false
		var pad := false
		for event: InputEvent in InputMap.action_get_events(action):
			stick = stick or event is InputEventJoypadMotion
			pad = pad or event is InputEventJoypadButton
		assert_true(stick and pad, String(action))


func test_the_viewport_is_the_size_the_layout_assumes() -> void:
	assert_eq(int(ProjectSettings.get_setting("display/window/size/viewport_width")), 960)
	assert_eq(int(ProjectSettings.get_setting("display/window/size/viewport_height")), 540)
	assert_eq(Level.BOARD_AREA.end.x, 960.0)


func test_textures_are_drawn_with_hard_pixel_edges() -> void:
	var filter := int(
		ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter")
	)
	assert_eq(filter, 0, "nearest: the tiles are pixel art")
