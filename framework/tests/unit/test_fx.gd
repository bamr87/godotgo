extends GodotGoTest
## The one-line effects: each appears, does its job and cleans up after itself.

var _host: Node2D


func before_each() -> void:
	_host = Node2D.new()
	add_node(_host)


func after_each() -> void:
	await free_node(_host)


func test_a_burst_emits_once_from_the_given_point() -> void:
	var particles := Fx.burst(_host, Vector2(40, 50), Color.RED, 9, 100.0, 0.3)
	assert_not_null(particles)
	assert_eq(particles.get_parent(), _host)
	assert_eq(particles.position, Vector2(40, 50))
	assert_eq(particles.amount, 9)
	assert_true(particles.one_shot)
	assert_true(particles.emitting)
	assert_eq(particles.color, Color.RED)


func test_a_burst_frees_itself_when_it_has_faded() -> void:
	var particles := Fx.burst(_host, Vector2.ZERO, Color.WHITE, 4, 80.0, 0.05)
	assert_eq(_host.get_child_count(), 1)
	await tree.create_timer(0.4).timeout
	await tree.process_frame
	assert_false(is_instance_valid(particles), "the emitter should not outlive its particles")
	assert_eq(_host.get_child_count(), 0)


func test_a_burst_needs_a_parent_in_the_tree() -> void:
	var loose := Node2D.new()
	assert_null(Fx.burst(loose, Vector2.ZERO, Color.WHITE))
	assert_null(Fx.burst(null, Vector2.ZERO, Color.WHITE))
	assert_null(Fx.burst(_host, Vector2.ZERO, Color.WHITE, 0), "zero particles is no burst")
	loose.free()


func test_a_popup_shows_its_text_centred_on_the_point() -> void:
	var label := Fx.popup(_host, Vector2(100, 80), "+250", Color.YELLOW)
	assert_not_null(label)
	assert_eq(label.text, "+250")
	assert_eq(label.modulate, Color.YELLOW)
	assert_true(label.size.x > 0.0, "the label has been sized to its text")
	assert_almost_eq(label.position.x + label.size.x * 0.5, 100.0, 0.5)
	assert_almost_eq(label.position.y + label.size.y * 0.5, 80.0, 0.5)
	assert_eq(label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "a popup must not eat clicks")


func test_a_popup_rises_fades_and_frees_itself() -> void:
	var label := Fx.popup(_host, Vector2(100, 80), "hi", Color.WHITE, 20.0, 0.1)
	var start_y := label.position.y
	await tree.create_timer(0.06).timeout
	assert_true(is_instance_valid(label))
	assert_true(label.position.y < start_y, "it drifts upwards")
	await tree.create_timer(0.3).timeout
	await tree.process_frame
	assert_false(is_instance_valid(label))


func test_a_popup_needs_a_parent_in_the_tree() -> void:
	var loose := Node2D.new()
	assert_null(Fx.popup(loose, Vector2.ZERO, "x"))
	loose.free()


func test_a_punch_scales_up_and_returns_to_rest() -> void:
	var sprite := Sprite2D.new()
	sprite.scale = Vector2(2.0, 2.0)
	_host.add_child(sprite)
	var tween := Fx.punch(sprite, 1.5, 0.05)
	assert_not_null(tween)
	assert_eq(sprite.scale, Vector2(3.0, 3.0))
	await tween.finished
	assert_almost_eq(sprite.scale.x, 2.0, 0.001)
	assert_almost_eq(sprite.scale.y, 2.0, 0.001)


func test_repeated_punches_cannot_ratchet_the_scale() -> void:
	var sprite := Sprite2D.new()
	_host.add_child(sprite)
	var tween: Tween
	for i in 6:
		tween = Fx.punch(sprite, 1.4, 0.05)
		await tree.process_frame
		assert_true(sprite.scale.x <= 1.4 + 0.2, "scale crept to %f" % sprite.scale.x)
	await tween.finished
	assert_almost_eq(sprite.scale.x, 1.0, 0.001, "it settles at the original scale")


func test_a_punch_works_on_a_control() -> void:
	var label := Label.new()
	_host.add_child(label)
	var tween := Fx.punch(label, 1.2, 0.03)
	assert_not_null(tween)
	assert_almost_eq(label.scale.x, 1.2, 0.001)
	await tween.finished
	assert_almost_eq(label.scale.x, 1.0, 0.001)


func test_a_punch_refuses_a_node_with_no_scale() -> void:
	var plain := Node.new()
	_host.add_child(plain)
	assert_null(Fx.punch(plain))
	assert_null(Fx.punch(null))


func test_a_flash_tints_and_returns_to_the_resting_colour() -> void:
	var sprite := Sprite2D.new()
	sprite.modulate = Color(0.5, 0.6, 0.7, 1.0)
	_host.add_child(sprite)
	var tween := Fx.flash(sprite, Color.RED, 0.05)
	assert_eq(sprite.modulate, Color.RED)
	await tween.finished
	assert_eq(sprite.modulate, Color(0.5, 0.6, 0.7, 1.0))


func test_repeated_flashes_keep_the_original_resting_colour() -> void:
	var sprite := Sprite2D.new()
	sprite.modulate = Color(0.2, 0.9, 0.2, 1.0)
	_host.add_child(sprite)
	var tween: Tween
	for i in 5:
		tween = Fx.flash(sprite, Fx.FLASH_COLOR, 0.05)
		await tree.process_frame
	await tween.finished
	assert_eq(
		sprite.modulate, Color(0.2, 0.9, 0.2, 1.0), "a flash interrupted mid-fade must not stick"
	)


func test_the_default_flash_is_brighter_than_white() -> void:
	assert_true(Fx.FLASH_COLOR.r > 1.0 and Fx.FLASH_COLOR.g > 1.0 and Fx.FLASH_COLOR.b > 1.0)
