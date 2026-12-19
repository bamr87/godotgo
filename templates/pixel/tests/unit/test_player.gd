extends GodotGoTest
## Player movement maths: speed caps, cardinal facing and the dash cooldown.


func test_a_diagonal_is_no_faster_than_a_straight_line() -> void:
	var v := Player.velocity_for(Vector2(1, 1), 80.0)
	assert_almost_eq(v.length(), 80.0, 0.001)


func test_a_light_stick_tilt_walks_slowly() -> void:
	var v := Player.velocity_for(Vector2(0.25, 0), 80.0)
	assert_almost_eq(v.x, 20.0, 0.001)


func test_facing_snaps_to_a_cardinal() -> void:
	assert_eq(Player.cardinal_for(Vector2(0.2, -0.9), Vector2i.DOWN), Vector2i.UP)
	assert_eq(Player.cardinal_for(Vector2(-0.7, 0.3), Vector2i.DOWN), Vector2i.LEFT)


func test_a_perfect_diagonal_faces_sideways() -> void:
	assert_eq(Player.cardinal_for(Vector2(1, 1), Vector2i.UP), Vector2i.RIGHT)


func test_no_input_keeps_the_last_facing() -> void:
	assert_eq(Player.cardinal_for(Vector2.ZERO, Vector2i.LEFT), Vector2i.LEFT)


func test_a_dash_moves_fast_then_cools_down() -> void:
	var p := Player.new()
	p.step(Vector2.RIGHT, 0.016)
	assert_true(p.start_dash(Vector2.ZERO), "dashes along facing with no input")
	p.step(Vector2.ZERO, 0.016)
	assert_almost_eq(p.velocity.x, p.dash_speed, 0.001)
	assert_false(p.start_dash(Vector2.UP), "cooldown blocks a second dash")
	p.step(Vector2.ZERO, p.dash_cooldown)
	assert_false(p.is_dashing())
	assert_true(p.start_dash(Vector2.UP))
	p.free()
