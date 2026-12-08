extends GodotGoTest
## The project's wiring: input bindings, physics layers, the roster and pools
## the main scene is configured with, and the generated assets it loads.

const MAIN_SCENE := preload("res://scenes/main.tscn")
const PLAYED_ACTIONS: Array[StringName] = [
	&"move_up", &"move_down", &"move_left", &"move_right", &"fire", &"dash", &"pause", &"restart"
]
const AIM_ACTIONS: Array[StringName] = [&"aim_up", &"aim_down", &"aim_left", &"aim_right"]
const SOUNDS: Array[String] = [
	"shoot",
	"hit",
	"kill",
	"hurt",
	"dash",
	"xp",
	"level",
	"pick",
	"wave",
	"warn",
	"spit",
	"boom",
	"nova",
	"win",
	"lose"
]


func test_every_action_is_bound_on_keyboard_or_mouse_and_on_a_gamepad() -> void:
	for action in PLAYED_ACTIONS:
		assert_true(InputMap.has_action(action), "no action %s" % action)
		var desk := false
		var pad := false
		for event in InputMap.action_get_events(action):
			desk = desk or event is InputEventKey or event is InputEventMouseButton
			pad = pad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		assert_true(desk, "%s has no keyboard or mouse binding" % action)
		assert_true(pad, "%s has no gamepad binding" % action)


func test_the_right_stick_is_bound_to_the_four_aim_actions() -> void:
	var axes := {}
	for action in AIM_ACTIONS:
		assert_true(InputMap.has_action(action), "no action %s" % action)
		for event in InputMap.action_get_events(action):
			var motion := event as InputEventJoypadMotion
			assert_not_null(motion, "%s should be a stick axis" % action)
			axes[[motion.axis, signf(motion.axis_value)]] = true
	assert_eq(axes.size(), 4, "two axes, both directions")
	for key: Array in axes:
		assert_true(key[0] == JOY_AXIS_RIGHT_X or key[0] == JOY_AXIS_RIGHT_Y)


func test_the_physics_layers_are_named() -> void:
	var names := ["world", "player", "pickups", "triggers", "enemies", "player_bullets"]
	names.append("enemy_bullets")
	for i in names.size():
		assert_eq(
			ProjectSettings.get_setting("layer_names/2d_physics/layer_%d" % (i + 1), ""), names[i]
		)


func test_the_main_scene_carries_the_whole_roster_and_both_enemy_scenes() -> void:
	var arena := MAIN_SCENE.instantiate() as Arena
	var kinds: Array = []
	for stats in arena.roster:
		kinds.append(stats.kind)
	for kind: StringName in WavePlanner.ROSTER:
		assert_true(kinds.has(kind), "the roster is missing %s" % kind)
	assert_true(kinds.has(WavePlanner.KIND_BROOD))
	assert_true(kinds.has(WavePlanner.KIND_CORE))
	assert_eq(kinds.size(), 9)
	assert_not_null(arena.enemy_scene)
	assert_not_null(arena.boss_scene)
	assert_eq(arena.waves_to_survive, 10)
	arena.free()


func test_all_three_pools_are_prewarmed_and_capped() -> void:
	var arena := MAIN_SCENE.instantiate() as Arena
	for path: NodePath in [^"BulletPool", ^"EnemyBulletPool", ^"ShardPool"]:
		var pool := arena.get_node(path) as ObjectPool
		assert_not_null(pool, "%s is not an ObjectPool" % path)
		assert_not_null(pool.scene)
		assert_true(pool.initial_size >= 32, "%s is not prewarmed" % path)
		assert_true(pool.max_size >= pool.initial_size, "%s has no ceiling" % path)
	arena.free()


func test_the_fight_pauses_and_the_arena_does_not() -> void:
	var arena := MAIN_SCENE.instantiate() as Arena
	assert_eq(arena.process_mode, Node.PROCESS_MODE_ALWAYS)
	assert_eq(arena.get_node(^"World").process_mode, Node.PROCESS_MODE_PAUSABLE)
	arena.free()


func test_every_sound_the_arena_registers_is_on_disk() -> void:
	for sound in SOUNDS:
		var path := "res://assets/audio/%s.wav" % sound
		assert_true(ResourceLoader.exists(path), "missing %s" % path)
		assert_is(load(path), AudioStream)


func test_sound_goes_through_a_bank_and_never_a_bare_player() -> void:
	var arena := MAIN_SCENE.instantiate() as Arena
	assert_is(arena.get_node(^"Sounds"), SoundBank)
	var bare := arena.find_children("*", "AudioStreamPlayer", true, false)
	bare.append_array(arena.find_children("*", "AudioStreamPlayer2D", true, false))
	assert_eq(bare.size(), 0, "a bare player still sounding at a headless quit fails smoke")
	arena.free()


func test_the_textures_the_code_loads_by_path_exist() -> void:
	for texture in ["floor", "stars_far", "stars_near", "blade", "blast", "nova", "pip_full"]:
		assert_true(ResourceLoader.exists("res://assets/textures/%s.png" % texture), texture)
