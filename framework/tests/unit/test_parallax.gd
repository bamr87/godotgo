extends GodotGoTest
## Parallax backgrounds: layers built from data, tiled without seams, and
## repeated often enough that a moving camera never finds the edge.
##
## With n copies, Godot 4.7's renderer draws ceil(n / 2) of them ahead of the
## original and floor(n / 2) behind (renderer_canvas_render_rd.cpp and
## rasterizer_canvas_gles3.cpp loop from -(n / 2) to n - n / 2). The headless
## tests below take that as given, and the pixel test reads real frames to
## prove it whenever a renderer is available:
##   xvfb-run -a tools/godot.sh --path framework --rendering-driver opengl3 \
##     --rendering-method gl_compatibility \
##     --script res://addons/godotgo/testing/test_runner.gd -- --filter=parallax

var _nodes: Array[Node] = []


func after_each() -> void:
	for node in _nodes:
		await free_node(node)
	_nodes.clear()


func test_a_tile_is_the_texture_size_times_its_scale() -> void:
	var spec := _spec(Vector2i(40, 10))
	spec.scale = Vector2(2, 3)
	assert_eq(spec.tile_size(), Vector2(80, 30))
	assert_eq(spec.repeat_size(), Vector2(80, 0), "a horizon repeats across, not down")
	spec.repeat_y = true
	assert_eq(spec.repeat_size(), Vector2(80, 30))
	spec.repeat_x = false
	assert_eq(spec.repeat_size(), Vector2(0, 30))


func test_a_spec_without_a_texture_has_no_size() -> void:
	var spec := ParallaxLayerSpec.new()
	assert_eq(spec.tile_size(), Vector2.ZERO)
	assert_eq(spec.repeat_size(), Vector2.ZERO)
	spec.fill_below = Color.RED
	assert_false(spec.has_fill(), "nothing to fill under")


func test_the_constructor_takes_the_texture_the_scroll_and_the_drift() -> void:
	var texture := _texture(Vector2i(4, 4))
	var spec := ParallaxLayerSpec.new(texture, Vector2(0.2, 0.0), Vector2(-12, 0))
	assert_eq(spec.texture, texture)
	assert_eq(spec.scroll_scale, Vector2(0.2, 0.0))
	assert_eq(spec.autoscroll, Vector2(-12, 0))


func test_one_copy_covers_a_tile_as_wide_as_the_view() -> void:
	assert_eq(Parallax.copies_needed(960.0, 960.0), 1)
	assert_eq(Parallax.copies_needed(1200.0, 960.0), 1)


func test_a_tile_narrower_than_the_view_needs_copies_ahead_of_it() -> void:
	# The copies ahead do the work at zoom 1, and the renderer puts only half of
	# them, rounded up, ahead: two tiles ahead takes three copies, not two.
	assert_eq(Parallax.copies_needed(480.0, 960.0), 3)
	assert_eq(Parallax.copies_needed(400.0, 960.0), 5)
	assert_eq(Parallax.copies_needed(96.0, 960.0), 19)


func test_zooming_out_needs_copies_behind_as_well() -> void:
	assert_eq(Parallax.copies_needed(960.0, 960.0, 0.5), 3, "two ahead and one behind")
	assert_eq(Parallax.copies_needed(960.0, 960.0, 0.25), 5, "three ahead and two behind")
	assert_eq(Parallax.copies_needed(960.0, 960.0, 2.0), 1, "zooming in needs nothing extra")
	assert_eq(Parallax.copies_needed(960.0, 960.0, 0.0), Parallax.copies_needed(960, 960, 0.01))


func test_nothing_to_tile_needs_no_copies() -> void:
	assert_eq(Parallax.copies_needed(0.0, 960.0), 0)
	assert_eq(Parallax.copies_needed(-5.0, 960.0), 0)


func test_it_builds_one_layer_per_spec_farthest_first() -> void:
	var far := _spec(Vector2i(32, 8), "Far")
	far.scroll_scale = Vector2(0.1, 0.0)
	far.offset = Vector2(0, 12)
	far.modulate = Color(0.5, 0.5, 1.0)
	var near := _spec(Vector2i(16, 8), "Near")
	near.scroll_scale = Vector2(0.6, 0.2)
	near.autoscroll = Vector2(-20, 0)
	near.scale = Vector2(2, 2)
	var parallax := await _add_parallax([far, near])

	var built := parallax.built_layers()
	assert_eq(built.size(), 2)
	assert_eq(parallax.get_child(0), built[0], "the far layer draws first")
	assert_eq(String(built[0].name), "Far")
	assert_eq(String(built[1].name), "Near")
	assert_eq(built[0].scroll_scale, Vector2(0.1, 0.0))
	assert_eq(built[0].scroll_offset, Vector2(0, 12))
	assert_eq(built[0].modulate, Color(0.5, 0.5, 1.0))
	assert_eq(built[1].autoscroll, Vector2(-20, 0))
	assert_eq(built[1].repeat_size, Vector2(32, 0))
	assert_eq(parallax.spec_of(built[1]), near)

	var sprite := built[1].get_node(^"Sprite") as Sprite2D
	assert_eq(sprite.texture, near.texture)
	assert_eq(sprite.scale, Vector2(2, 2))
	assert_false(sprite.centered, "the texture must start at the origin Parallax2D wraps")


func test_a_spec_without_a_texture_is_skipped() -> void:
	var parallax := await _add_parallax([_spec(Vector2i(8, 8)), ParallaxLayerSpec.new(), null])
	assert_eq(parallax.built_layers().size(), 1)
	assert_eq(String(parallax.built_layers()[0].name), "Layer0", "unnamed layers are numbered")


func test_rebuilding_replaces_the_layers_instead_of_adding_more() -> void:
	var parallax := await _add_parallax([_spec(Vector2i(8, 8)), _spec(Vector2i(8, 8))])
	var first := parallax.built_layers()
	var again := parallax.build()
	assert_eq(again.size(), 2)
	assert_eq(parallax.get_child_count(), 2)
	assert_ne(again[0], first[0])
	await tree.process_frame
	assert_false(is_instance_valid(first[0]), "the replaced layer is freed")


func test_add_layer_puts_a_new_layer_on_top() -> void:
	var waiting := Parallax.new()
	assert_null(waiting.add_layer(_spec(Vector2i(8, 8))), "not ready: built with the rest")
	assert_eq(waiting.layers.size(), 1)
	_nodes.append(add_node(waiting))
	assert_eq(waiting.built_layers().size(), 1)

	var top := waiting.add_layer(_spec(Vector2i(8, 8), "Top"))
	assert_not_null(top)
	assert_eq(waiting.get_child(waiting.get_child_count() - 1), top)
	assert_eq(waiting.layers.size(), 2)
	assert_null(waiting.add_layer(ParallaxLayerSpec.new()), "no texture, no layer")


func test_each_layer_carries_enough_copies_for_the_widest_zoom() -> void:
	var narrow := _spec(Vector2i(240, 8))
	var tall := _spec(Vector2i(100, 50))
	tall.repeat_y = true
	var parallax := Parallax.new()
	parallax.layers = [narrow, tall]
	parallax.view_size = Vector2(960, 540)
	parallax.min_zoom = 0.5
	_nodes.append(add_node(parallax))

	assert_eq(parallax.copies_for(narrow), 11, "960 wide at half zoom over 240 px tiles")
	assert_eq(parallax.built_layers()[0].repeat_times, 11)
	assert_eq(parallax.copies_for(tall), 33, "down needs 33 against 29 across, and 33 wins")
	var still := _spec(Vector2i(100, 50))
	still.repeat_x = false
	assert_eq(parallax.copies_for(still), 1, "a layer that never repeats needs no copies")


func test_without_a_view_size_it_covers_the_viewport() -> void:
	var parallax := await _add_parallax([_spec(Vector2i(8, 8))])
	var viewport := parallax.get_viewport_rect().size
	assert_eq(parallax.cover_size(), viewport)
	assert_eq(
		parallax.built_layers()[0].repeat_times,
		Parallax.copies_needed(8.0, viewport.x),
		"counted for the viewport's width"
	)
	parallax.view_size = Vector2(300, 200)
	assert_eq(parallax.cover_size(), Vector2(300, 200))


func test_the_fill_spans_a_tile_and_reaches_the_bottom_of_the_widest_view() -> void:
	var hills := _spec(Vector2i(40, 10), "Hills")
	hills.scale = Vector2(2, 2)
	hills.fill_below = Color.DARK_GREEN
	var clear := _spec(Vector2i(40, 10), "Clear")
	var starfield := _spec(Vector2i(40, 10), "Stars")
	starfield.repeat_y = true
	starfield.fill_below = Color.DARK_GREEN
	var parallax := Parallax.new()
	parallax.layers = [hills, clear, starfield]
	parallax.view_size = Vector2(100, 60)
	parallax.min_zoom = 0.5
	_nodes.append(add_node(parallax))

	var fill := parallax.built_layers()[0].get_node_or_null(^"Fill") as ColorRect
	assert_not_null(fill)
	assert_eq(fill.color, Color.DARK_GREEN)
	assert_eq(fill.position, Vector2(0, 20), "starts where the art ends")
	assert_eq(fill.size, Vector2(80, 120), "one tile wide, a view tall at half zoom")
	assert_eq(fill.mouse_filter, Control.MOUSE_FILTER_IGNORE, "a background never eats a click")
	assert_null(parallax.built_layers()[1].get_node_or_null(^"Fill"), "transparent is none")
	assert_null(parallax.built_layers()[2].get_node_or_null(^"Fill"), "a starfield has no bottom")


func test_it_keeps_covering_a_viewport_that_grows() -> void:
	var holder := SubViewport.new()
	holder.size = Vector2i(64, 64)
	_nodes.append(add_node(holder))
	var spec := _spec(Vector2i(16, 16))
	spec.fill_below = Color.BLACK
	var parallax := Parallax.new()
	parallax.layers = [spec]
	holder.add_child(parallax)
	var layer := parallax.built_layers()[0]
	assert_eq(layer.repeat_times, 7)

	holder.size = Vector2i(256, 128)
	assert_eq(layer.repeat_times, 31, "recounted for the wider view")
	assert_eq((layer.get_node(^"Fill") as ColorRect).size.y, 128.0)
	assert_eq(parallax.built_layers()[0], layer, "refitted in place, not rebuilt")


func test_changing_the_view_size_after_ready_refits_in_place() -> void:
	var spec := _spec(Vector2i(16, 16))
	spec.fill_below = Color.BLACK
	var parallax := Parallax.new()
	parallax.layers = [spec]
	parallax.view_size = Vector2(64, 64)
	_nodes.append(add_node(parallax))
	var layer := parallax.built_layers()[0]
	var fill := layer.get_node(^"Fill") as ColorRect
	assert_eq(layer.repeat_times, 7)

	parallax.view_size = Vector2(256, 128)
	assert_eq(layer.repeat_times, 31, "recounted for the wider view")
	assert_eq(fill.size.y, 128.0)
	assert_eq(parallax.built_layers()[0], layer, "refitted in place, not rebuilt")

	parallax.view_size = Vector2.ZERO
	var viewport := parallax.get_viewport_rect().size
	assert_eq(layer.repeat_times, Parallax.copies_needed(16.0, viewport.x), "back to the viewport")
	assert_eq(fill.size.y, ceilf(viewport.y))


func test_changing_the_min_zoom_after_ready_refits_in_place() -> void:
	var spec := _spec(Vector2i(16, 16))
	spec.fill_below = Color.BLACK
	var parallax := Parallax.new()
	parallax.layers = [spec]
	parallax.view_size = Vector2(64, 64)
	_nodes.append(add_node(parallax))
	var layer := parallax.built_layers()[0]
	assert_eq(layer.repeat_times, 7)

	parallax.min_zoom = 0.5
	assert_eq(layer.repeat_times, 11, "six tiles ahead at half zoom")
	assert_eq((layer.get_node(^"Fill") as ColorRect).size.y, 128.0, "a view tall at half zoom")
	assert_eq(parallax.built_layers()[0], layer, "refitted in place, not rebuilt")


func test_a_far_layer_moves_less_than_a_near_one() -> void:
	var far := _spec(Vector2i(8, 8), "Far")
	far.scroll_scale = Vector2(0.25, 0.25)
	far.repeat_x = false
	var near := _spec(Vector2i(8, 8), "Near")
	near.scroll_scale = Vector2(0.75, 0.75)
	near.repeat_x = false
	var parallax := await _add_parallax([far, near])
	var camera := await _add_camera(1.0)

	var far_before := _on_screen(parallax.built_layers()[0], camera)
	var near_before := _on_screen(parallax.built_layers()[1], camera)
	camera.position += Vector2(100, 40)
	await _settle()
	var far_shift := _on_screen(parallax.built_layers()[0], camera) - far_before
	var near_shift := _on_screen(parallax.built_layers()[1], camera) - near_before

	assert_almost_eq(far_shift.x, -25.0, 0.01, "a quarter of the camera's travel")
	assert_almost_eq(far_shift.y, -10.0, 0.01)
	assert_almost_eq(near_shift.x, -75.0, 0.01, "three quarters of it")
	assert_almost_eq(near_shift.y, -30.0, 0.01)


func test_the_layers_cover_the_view_wherever_the_camera_goes() -> void:
	# A tile narrower than the view and a camera zoomed out to half: the two cases
	# one copy each side cannot cover.
	var spec := _spec(Vector2i(10, 8))
	spec.scale = Vector2(2, 2)
	spec.scroll_scale = Vector2(0.4, 0.0)
	var parallax := Parallax.new()
	parallax.layers = [spec]
	parallax.min_zoom = 0.5
	_nodes.append(add_node(parallax))
	var camera := await _add_camera(0.5)
	var layer := parallax.built_layers()[0]
	assert_true(layer.repeat_times > 1, "this case needs more than the default copy")

	var gaps := await _gaps_while_panning(layer, camera)
	assert_eq(gaps, [], "camera positions where the edge of the layer showed")


func test_the_coverage_check_finds_the_gap_one_copy_short_leaves() -> void:
	var spec := _spec(Vector2i(10, 8))
	spec.scale = Vector2(2, 2)
	spec.scroll_scale = Vector2(0.4, 0.0)
	var parallax := Parallax.new()
	parallax.layers = [spec]
	parallax.min_zoom = 0.5
	_nodes.append(add_node(parallax))
	var camera := await _add_camera(0.5)
	var layer := parallax.built_layers()[0]
	layer.repeat_times -= 1

	var gaps := await _gaps_while_panning(layer, camera)
	assert_false(gaps.is_empty(), "one copy fewer than the count should leave a gap")


func test_the_renderer_draws_the_copies_the_count_relies_on() -> void:
	if is_headless():
		skip("needs a renderer to read pixels; see the header for the command")
		return
	# A red tile a seventh of the view wide, a camera zoomed out to half and
	# panned across the world: every column of every frame must be red.
	var holder := SubViewport.new()
	holder.size = Vector2i(210, 40)
	holder.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_nodes.append(add_node(holder))
	var image := Image.create(30, 120, false, Image.FORMAT_RGBA8)
	image.fill(Color.RED)
	var spec := ParallaxLayerSpec.new(ImageTexture.create_from_image(image), Vector2(0.4, 0.0))
	spec.offset = Vector2(0, -40)
	var parallax := Parallax.new()
	parallax.layers = [spec]
	parallax.min_zoom = 0.5
	holder.add_child(parallax)
	var camera := Camera2D.new()
	camera.zoom = Vector2(0.5, 0.5)
	holder.add_child(camera)
	camera.make_current()

	var gaps := []
	for x in range(-400, 400, 53):
		camera.position = Vector2(x, 0)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var frame := holder.get_texture().get_image()
		for column in range(0, holder.size.x, 3):
			if frame.get_pixel(column, holder.size.y >> 1).r < 0.5:
				gaps.append(Vector2i(x, column))
				break
	assert_eq(gaps, [], "camera x and the first uncovered column")


func test_a_drifting_layer_moves_with_no_camera_at_all() -> void:
	var clouds := _spec(Vector2i(200, 8), "Clouds")
	clouds.autoscroll = Vector2(-40, 0)
	var parallax := await _add_parallax([clouds])
	var layer := parallax.built_layers()[0]
	var start := layer.position.x
	await tree.create_timer(0.25).timeout
	await tree.process_frame
	var moved := layer.position.x - start
	assert_true(moved < 0.0, "drifted left, moved %f" % moved)
	assert_true(moved > -200.0, "by less than a tile in a quarter of a second")


func _texture(size: Vector2i) -> Texture2D:
	return ImageTexture.create_from_image(Image.create(size.x, size.y, false, Image.FORMAT_RGBA8))


func _spec(size: Vector2i, layer_name: String = "") -> ParallaxLayerSpec:
	var spec := ParallaxLayerSpec.new(_texture(size))
	spec.resource_name = layer_name
	return spec


func _add_parallax(specs: Array) -> Parallax:
	var parallax := Parallax.new()
	for spec: ParallaxLayerSpec in specs:
		parallax.layers.append(spec)
	_nodes.append(add_node(parallax))
	await tree.process_frame
	return parallax


func _add_camera(zoom: float) -> Camera2D:
	var camera := Camera2D.new()
	camera.zoom = Vector2(zoom, zoom)
	_nodes.append(add_node(camera))
	camera.make_current()
	await _settle()
	return camera


# The camera publishes its move on its next process frame, and each layer
# repositions when it hears of it.
func _settle() -> void:
	await tree.process_frame
	await tree.process_frame


func _on_screen(layer: Parallax2D, camera: Camera2D) -> Vector2:
	var view := camera.get_viewport_rect().size / camera.zoom
	return layer.global_position - (camera.get_screen_center_position() - view * 0.5)


# Pans the camera across the world, negative coordinates included, and returns
# every position where the span the copies are drawn over did not reach both
# edges of what the camera sees. The span is the renderer's: floor(n / 2)
# copies behind the original and the rest ahead of it.
func _gaps_while_panning(layer: Parallax2D, camera: Camera2D) -> Array:
	var gaps := []
	var tile := layer.repeat_size.x
	var behind := floori(layer.repeat_times / 2.0)
	var ahead := layer.repeat_times - behind
	for x in range(-700, 700, 23):
		camera.position = Vector2(x, 0)
		await _settle()
		var half := camera.get_viewport_rect().size.x * 0.5 / camera.zoom.x
		var centre := camera.get_screen_center_position().x
		var drawn_from := layer.global_position.x - behind * tile
		var drawn_to := layer.global_position.x + (ahead + 1) * tile
		if drawn_from > centre - half + 0.01 or drawn_to < centre + half - 0.01:
			gaps.append(x)
	return gaps
