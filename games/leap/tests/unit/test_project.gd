extends GodotGoTest
## The project file: every action playable from a keyboard and from a gamepad,
## the physics layers named as the code uses them, and the audio rule.

const ACTIONS: Array[StringName] = [
	&"move_left", &"move_right", &"jump", &"dash", &"pause", &"restart"
]


func test_every_action_exists() -> void:
	for action in ACTIONS:
		assert_true(InputMap.has_action(action), "no input action called %s" % action)
	assert_eq(Hero.ACTION_JUMP, &"jump")
	assert_eq(Hero.ACTION_DASH, &"dash")
	assert_eq(Main.ACTION_PAUSE, &"pause")
	assert_eq(Main.ACTION_RESTART, &"restart")


func test_every_action_has_a_key_and_a_gamepad_binding() -> void:
	for action in ACTIONS:
		var has_key := false
		var has_pad := false
		for event in InputMap.action_get_events(action):
			has_key = has_key or event is InputEventKey
			has_pad = has_pad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		assert_true(has_key, "%s cannot be done from a keyboard" % action)
		assert_true(has_pad, "%s cannot be done from a gamepad" % action)


func test_moving_works_from_the_stick_and_the_d_pad() -> void:
	for action: StringName in [&"move_left", &"move_right"]:
		var kinds := {}
		for event in InputMap.action_get_events(action):
			kinds[event.get_class()] = true
		assert_true(kinds.has("InputEventJoypadMotion"), "%s: no stick" % action)
		assert_true(kinds.has("InputEventJoypadButton"), "%s: no d-pad" % action)


func test_the_physics_layers_are_named_as_the_code_uses_them() -> void:
	var names := {1: "world", 2: "player", 3: "pickups", 4: "triggers", 5: "hazards", 6: "bounds"}
	for layer: int in names:
		var setting := "layer_names/2d_physics/layer_%d" % layer
		assert_eq(ProjectSettings.get_setting(setting, ""), names[layer])
	assert_eq(LeapTrigger.LAYER_PLAYER, 1 << 1)
	assert_eq(LeapTrigger.LAYER_PICKUPS, 1 << 2)
	assert_eq(LeapTrigger.LAYER_TRIGGERS, 1 << 3)
	assert_eq(LeapTrigger.LAYER_HAZARDS, 1 << 4)
	assert_eq(Hero.LAYER_BOUNDS, 1 << 5)


func test_the_main_scene_is_set_and_pixels_stay_crisp() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/main.tscn")
	var filter: int = ProjectSettings.get_setting(
		"rendering/textures/canvas_textures/default_texture_filter"
	)
	assert_eq(filter, 0, "nearest, so sixteen-pixel art is not smeared")


func test_every_sound_has_a_stream_and_goes_through_a_bank() -> void:
	var bank := LeapSounds.create_bank()
	assert_eq(bank.sounds().size(), LeapSounds.STREAMS.size())
	for sound: StringName in LeapSounds.STREAMS:
		assert_not_null(LeapSounds.STREAMS[sound], "%s has no stream" % sound)
		assert_true(bank.has(sound))
	assert_true(bank.silent, "headless: counted, never sounded, so smoke cannot see a leak")
	bank.free()


func test_no_scene_or_script_plays_audio_outside_a_bank() -> void:
	# A bare AudioStreamPlayer still sounding when a headless run quits is
	# reported as a leak, which fails the smoke gate. Everything goes through
	# LeapSounds instead; this keeps it that way.
	for path in _files("res://scripts", ".gd") + _files("res://scenes", ".tscn"):
		var text := FileAccess.get_file_as_string(path)
		assert_false(text.contains("AudioStreamPlayer"), "%s uses a bare audio player" % path)


func _files(dir_path: String, extension: String) -> PackedStringArray:
	var found: PackedStringArray = []
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return found
	for entry in dir.get_files():
		if entry.ends_with(extension):
			found.append(dir_path.path_join(entry))
	for sub in dir.get_directories():
		found.append_array(_files(dir_path.path_join(sub), extension))
	return found
