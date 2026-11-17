extends GodotGoTest
## Project wiring that no other suite would notice breaking: the autoload, the
## input map on keyboard and pad, the generated art's frame layout, the sounds,
## and the level files being named in the export presets.

const ACTIONS: Array[StringName] = [
	&"move_up",
	&"move_down",
	&"move_left",
	&"move_right",
	&"undo",
	&"redo",
	&"restart",
	&"hint",
	&"menu",
	&"next_level",
	&"mute",
]
## Texture path -> its size in pixels: frame count times 16 by 16.
const TEXTURES := {
	"floor": Vector2i(16, 16),
	"wall": Vector2i(16, 16),
	"wall_front": Vector2i(16, 16),
	"ice": Vector2i(16, 16),
	"pit": Vector2i(32, 16),
	"crates": Vector2i(64, 16),
	"targets": Vector2i(64, 16),
	"home": Vector2i(16, 16),
	"plates": Vector2i(96, 16),
	"gates": Vector2i(96, 16),
	"one_way": Vector2i(16, 16),
	"pads": Vector2i(48, 16),
	"mover": Vector2i(64, 16),
	"hint": Vector2i(16, 16),
	"star_full": Vector2i(16, 16),
	"star_empty": Vector2i(16, 16),
	"backdrop": Vector2i(32, 32),
}


func test_game_is_the_session_autoload() -> void:
	assert_eq(ProjectSettings.get_setting("autoload/Game"), "*res://scripts/game.gd")
	assert_is(Game, Session)


func test_the_main_scene_is_the_level() -> void:
	var path: String = ProjectSettings.get_setting("application/run/main_scene")
	assert_eq(path, "res://scenes/main.tscn")
	assert_true(ResourceLoader.exists(path))


func test_every_action_is_bound_on_the_keyboard_and_on_a_pad() -> void:
	for action in ACTIONS:
		assert_true(InputMap.has_action(action), "no action %s" % action)
		var keys := 0
		var pad := 0
		for event in InputMap.action_get_events(action):
			if event is InputEventKey:
				keys += 1
			elif event is InputEventJoypadButton or event is InputEventJoypadMotion:
				pad += 1
		assert_true(keys >= 1, "%s has no key" % action)
		assert_true(pad >= 1, "%s has no pad binding" % action)


func test_movement_is_on_the_stick_and_the_d_pad() -> void:
	for action: StringName in [&"move_up", &"move_down", &"move_left", &"move_right"]:
		var buttons := 0
		var axes := 0
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadButton:
				buttons += 1
			elif event is InputEventJoypadMotion:
				axes += 1
		assert_eq(buttons, 1, "%s: d-pad" % action)
		assert_eq(axes, 1, "%s: stick" % action)


func test_the_generated_art_has_the_frames_the_view_expects() -> void:
	for stem: String in TEXTURES:
		var texture := load("res://assets/textures/%s.png" % stem) as Texture2D
		assert_not_null(texture, stem)
		if texture != null:
			assert_eq(Vector2i(texture.get_size()), TEXTURES[stem], stem)


func test_the_view_asks_for_as_many_frames_as_the_sheets_hold() -> void:
	assert_eq(BoardView.MOVER_FRAMES.size(), 4)
	assert_eq(BoardView.CRATES_TEXTURE.get_width() / BoardView.TILE, Puzzle.MAX_COLOURS + 1)
	assert_eq(BoardView.TARGETS_TEXTURE.get_width() / BoardView.TILE, Puzzle.MAX_COLOURS + 1)
	assert_eq(BoardView.PLATES_TEXTURE.get_width() / BoardView.TILE, Puzzle.MAX_COLOURS * 2)
	assert_eq(BoardView.GATES_TEXTURE.get_width() / BoardView.TILE, Puzzle.MAX_COLOURS * 2)
	assert_eq(
		BoardView.PADS_TEXTURE.get_width() / BoardView.TILE, LevelBuilder.TELEPORTERS.length()
	)


func test_pixel_art_is_drawn_unfiltered() -> void:
	var setting := "rendering/textures/canvas_textures/default_texture_filter"
	assert_eq(ProjectSettings.get_setting(setting), 0)


func test_every_sound_is_a_real_clip() -> void:
	assert_true(Level.SOUNDS.size() >= 16)
	for sound: StringName in Level.SOUNDS:
		var stream := Level.SOUNDS[sound] as AudioStreamWAV
		assert_not_null(stream, String(sound))
		if stream != null:
			assert_true(stream.get_length() > 0.02, "%s is empty" % sound)
			assert_true(stream.get_length() < 1.5, "%s is too long for an effect" % sound)


func test_the_level_files_are_named_in_every_export_preset() -> void:
	# A .txt is not an imported resource, so "all_resources" leaves it out and
	# the exported game would boot into an empty board.
	var presets := FileAccess.get_file_as_string("res://export_presets.cfg")
	assert_false(presets.is_empty())
	var names := presets.count("[preset.") - presets.count(".options]")
	assert_true(names >= 1)
	assert_eq(presets.count('include_filter="levels/*.txt"'), names)


func test_the_symbol_table_has_no_character_meaning_two_things() -> void:
	var symbols := (
		LevelBuilder.WALL
		+ LevelBuilder.FLOOR
		+ LevelBuilder.ICE
		+ LevelBuilder.PIT
		+ LevelBuilder.FILLED_PIT
		+ LevelBuilder.TARGET
		+ LevelBuilder.CRATE
		+ LevelBuilder.CRATE_ON_TARGET
		+ LevelBuilder.MOVER
		+ LevelBuilder.MOVER_ON_TARGET
		+ LevelBuilder.COLOUR_CRATES
		+ LevelBuilder.COLOUR_TARGETS
		+ LevelBuilder.PLATES
		+ LevelBuilder.GATES
		+ LevelBuilder.ONE_WAYS
		+ LevelBuilder.TELEPORTERS
	)
	var seen := {}
	for symbol in symbols:
		assert_false(seen.has(symbol), "'%s' is used twice" % symbol)
		seen[symbol] = true
	assert_eq(LevelBuilder.COLOUR_CRATES.length(), Puzzle.MAX_COLOURS)
	assert_eq(LevelBuilder.PLATES.length(), Puzzle.MAX_COLOURS)
	assert_eq(LevelBuilder.ONE_WAYS.length(), Puzzle.DIRECTIONS.size())
