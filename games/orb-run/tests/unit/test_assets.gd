extends GodotGoTest
## Import pipeline and project wiring: generated assets, Material Maker
## exports, the shaders, the sector files, autoload, input map and layers.

const AUDIO: PackedStringArray = [
	"pickup",
	"land",
	"jump",
	"double_jump",
	"dash",
	"pad",
	"boost",
	"hit",
	"checkpoint",
	"alarm",
	"gate_open",
	"win",
	"lose",
	"turret_lock",
	"turret_fire",
	"tick",
]
const SHADERS: PackedStringArray = ["panel", "hazard", "gate", "beam", "pad", "tower"]


func test_generated_audio_imports_as_wav_streams() -> void:
	for sound in AUDIO:
		var stream := load("res://assets/audio/%s.wav" % sound)
		assert_is(stream, AudioStreamWAV, sound)
		assert_true(stream.get_length() > 0.04, "%s has audible length" % sound)


func test_every_sound_the_sector_plays_is_one_of_the_generated_files() -> void:
	assert_eq(Sector.SOUNDS.size(), AUDIO.size())
	for sound in AUDIO:
		assert_true(Sector.SOUNDS.has(StringName(sound)), sound)


func test_generated_obj_imports_as_mesh() -> void:
	var mesh := load("res://assets/models/orb.obj") as Mesh
	assert_not_null(mesh)
	assert_eq(mesh.get_surface_count(), 1)
	var size := mesh.get_aabb().size
	assert_almost_eq(size.x, 0.8, 0.01)
	assert_almost_eq(size.y, 0.8, 0.01)


func test_generated_textures_import() -> void:
	var crosshair := load("res://assets/textures/crosshair.png") as Texture2D
	assert_not_null(crosshair)
	assert_eq(crosshair.get_size(), Vector2(32, 32))
	var vignette := load("res://assets/textures/vignette.png") as Texture2D
	assert_not_null(vignette)
	assert_eq(vignette.get_size(), Vector2(320, 180))
	var image := vignette.get_image()
	assert_eq(image.get_pixel(160, 90).a, 0.0, "clear in the middle")
	assert_true(image.get_pixel(0, 0).a > 0.5, "red at the corners")


func test_material_maker_exports_load_with_maps() -> void:
	for stem in ["starter/starter_pbr", "metal/metal"]:
		var material := load("res://materials/%s.tres" % stem) as StandardMaterial3D
		assert_not_null(material, stem)
		assert_not_null(material.albedo_texture, "%s albedo" % stem)
		assert_not_null(material.roughness_texture, "%s orm" % stem)
		assert_true(material.normal_enabled, "%s normal" % stem)


func test_the_loader_finds_the_packed_orm_map_of_both_exports() -> void:
	var starter := MaterialMakerLoader.find_maps("res://materials/starter", "starter_pbr")
	assert_true(starter.has("orm"), str(starter))
	assert_true(starter.has("albedo_texture"))
	var loaded := MaterialMakerLoader.load_material("res://materials/starter", "starter_pbr")
	assert_eq(loaded.roughness_texture, loaded.metallic_texture, "one packed map, two channels")
	assert_ne(loaded.roughness_texture_channel, loaded.metallic_texture_channel)
	assert_true(loaded.roughness_texture.resource_path.ends_with("starter_pbr_orm.png"))
	var metal := MaterialMakerLoader.load_material("res://materials/metal", "metal")
	assert_true(metal.roughness_texture.resource_path.ends_with("metal_orm.png"))


func test_the_sector_look_keeps_the_exports_untouched_and_maps_copies() -> void:
	var look := SectorLook.new()
	var original := load("res://materials/starter/starter_pbr.tres") as StandardMaterial3D
	assert_ne(look.stone, original, "the shared export is duplicated, never edited")
	assert_false(original.uv1_triplanar)
	assert_true(look.stone.uv1_triplanar)
	assert_true(look.metal.uv1_triplanar)
	assert_eq(look.stone.albedo_texture, original.albedo_texture)
	assert_almost_eq(look.stone.uv1_scale.x, 1.0 / SectorLook.TEXTURE_METRES)


func test_orb_shader_material() -> void:
	var material := load("res://materials/orb/orb_material.tres") as ShaderMaterial
	assert_not_null(material)
	assert_not_null(material.shader)
	assert_true(material.shader.code.contains("EMISSION"))
	assert_eq(typeof(material.get_shader_parameter("base_color")), TYPE_COLOR)
	assert_almost_eq(material.get_shader_parameter("pulse_speed"), 3.0)


func test_every_sector_shader_loads() -> void:
	for stem in SHADERS:
		var material := SectorLook.shader_material(stem)
		assert_not_null(material.shader, stem)
		assert_true(material.shader.code.contains("shader_type spatial"), stem)
	var panel := SectorLook.shader_material("panel").shader
	assert_true(panel.code.contains("instance uniform vec2 size_m"), "one material, many sizes")
	assert_true(SectorLook.shader_material("hazard").shader.code.contains("uniform float heat"))
	assert_true(SectorLook.shader_material("gate").shader.code.contains("uniform float power"))


func test_sector_files_ship_and_are_named_in_the_export_preset() -> void:
	assert_true(SectorCatalog.count() >= 4)
	for index in SectorCatalog.count():
		assert_true(FileAccess.file_exists(SectorCatalog.path_for(index)))
	# A .txt is not an imported resource, so "all_resources" leaves it out of a
	# build unless the preset names it. An exported game with no sectors boots
	# to an error instead of a course.
	var preset := FileAccess.get_file_as_string("res://export_presets.cfg")
	assert_true(
		preset.contains('include_filter="sectors/*.txt"'), "export preset names the sectors"
	)
	assert_false(preset.contains('include_filter=""'), "every preset, not just the first")


func test_project_settings_declare_game_wiring() -> void:
	assert_eq(ProjectSettings.get_setting("application/run/main_scene"), "res://scenes/main.tscn")
	assert_eq(ProjectSettings.get_setting("application/config/name"), "Orb Run")
	assert_eq(ProjectSettings.get_setting("autoload/Game"), "*res://scripts/game.gd")
	assert_is(Game, Session, "the game's autoload extends the framework session")
	assert_true(is_instance_valid(Game), "autoload is instantiated")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_1"), "world")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_2"), "player")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_3"), "pickups")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_4"), "triggers")
	assert_eq(ProjectSettings.get_setting("layer_names/3d_physics/layer_5"), "hazards")


func test_every_action_is_bound_to_keyboard_or_mouse_and_to_a_gamepad() -> void:
	for action in [
		"move_forward",
		"move_back",
		"move_left",
		"move_right",
		"jump",
		"sprint",
		"dash",
		"look_left",
		"look_right",
		"look_up",
		"look_down",
		"pause",
		"restart",
		"next_sector",
	]:
		assert_true(InputMap.has_action(action), action)
		var desk := false
		var pad := false
		for event in InputMap.action_get_events(action):
			desk = desk or event is InputEventKey or event is InputEventMouseButton
			pad = pad or event is InputEventJoypadButton or event is InputEventJoypadMotion
		assert_true(desk, "%s has no key or mouse binding" % action)
		assert_true(pad, "%s has no gamepad binding" % action)


func test_the_right_stick_looks_and_the_left_stick_moves() -> void:
	var axes: Dictionary[String, int] = {
		"move_left": JOY_AXIS_LEFT_X,
		"move_forward": JOY_AXIS_LEFT_Y,
		"look_right": JOY_AXIS_RIGHT_X,
		"look_down": JOY_AXIS_RIGHT_Y,
	}
	for action: String in axes:
		var found := false
		for event in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion:
				found = found or (event as InputEventJoypadMotion).axis == axes[action]
		assert_true(found, "%s is not on axis %d" % [action, axes[action]])


func test_scenes_carry_uids() -> void:
	for path in [
		"res://scenes/main.tscn",
		"res://scenes/player.tscn",
		"res://scenes/orb.tscn",
		"res://scenes/exit_portal.tscn",
		"res://scenes/shot.tscn",
		"res://scenes/ui/hud.tscn",
	]:
		var id := ResourceLoader.get_resource_uid(path)
		assert_ne(id, ResourceUID.INVALID_ID, "%s has a registered uid" % path)
		assert_eq(ResourceUID.get_id_path(id), path)
