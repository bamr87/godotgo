extends GodotGoTest
## The pixel-perfect settings this game was created with. A retro game that
## silently loses one of them still runs, just blurry or with shimmering
## sprites, so each one is pinned here.


func _setting(path: String) -> Variant:
	return ProjectSettings.get_setting(path)


func test_the_world_is_320_by_180() -> void:
	assert_eq(_setting("display/window/size/viewport_width"), 320)
	assert_eq(_setting("display/window/size/viewport_height"), 180)


func test_the_world_scales_by_whole_multiples() -> void:
	assert_eq(_setting("display/window/stretch/mode"), "viewport")
	assert_eq(_setting("display/window/stretch/scale_mode"), "integer")
	assert_eq(_setting("display/window/stretch/aspect"), "expand")


func test_textures_are_never_smoothed() -> void:
	assert_eq(_setting("rendering/textures/canvas_textures/default_texture_filter"), 0)
	assert_eq(_setting("gui/theme/default_font_antialiasing"), 0)
	assert_eq(_setting("gui/theme/default_font_hinting"), 0)
	assert_eq(_setting("gui/theme/default_font_subpixel_positioning"), 0)


func test_sprites_land_on_whole_pixels() -> void:
	assert_true(_setting("rendering/2d/snap/snap_2d_transforms_to_pixel"))
	assert_true(_setting("rendering/2d/snap/snap_2d_vertices_to_pixel"))


func test_the_renderer_is_compatibility() -> void:
	assert_eq(_setting("rendering/renderer/rendering_method"), "gl_compatibility")
	assert_eq(_setting("rendering/renderer/rendering_method.mobile"), "gl_compatibility")


func test_every_action_has_a_keyboard_and_a_gamepad_binding() -> void:
	for action: StringName in [
		&"move_left",
		&"move_right",
		&"move_up",
		&"move_down",
		&"attack",
		&"interact",
		&"dash",
		&"pause",
		&"restart",
	]:
		var kinds := {}
		for event: InputEvent in InputMap.action_get_events(action):
			kinds[event.get_class()] = true
		assert_true(kinds.has("InputEventKey"), "%s has no key" % action)
		assert_true(
			kinds.has("InputEventJoypadButton") or kinds.has("InputEventJoypadMotion"),
			"%s has no gamepad binding" % action
		)
