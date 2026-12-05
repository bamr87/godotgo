extends GodotGoTest
## Each level element's own rule, on its own: what fires once and what
## re-arms, what a spring gives, when a crystal may be used, how a block
## crumbles and returns, where an enemy is at any moment, and what counts as a
## stomp.

var _nodes: Array[Node] = []


func after_each() -> void:
	for node in _nodes:
		await free_node(node)
	_nodes.clear()


## Tracks a node for freeing after the test, adding it to the tree first unless
## something (a GodotGoTest helper) already has.
func _add(node: Node) -> Node:
	if node.get_parent() == null:
		add_node(node)
	_nodes.append(node)
	return node


func _hero_at(at: Vector2) -> Hero:
	var hero := Hero.new()
	hero.use_input_override = true
	hero.effects_enabled = false
	_add(hero)
	hero.teleport_to(at)
	return hero


# --- triggers: one-shot versus re-arming ------------------------------------


func test_a_pickup_fires_exactly_once() -> void:
	var coin := _add(Pickup.new(Pickup.Kind.COIN)) as Pickup
	var fired := record(coin.triggered)
	coin.fire()
	coin.fire()
	assert_eq(fired.size(), 1, "a coin must not pay out twice")
	assert_true(coin.is_fired())
	assert_true(coin.one_shot)


func test_a_spent_one_shot_can_be_rearmed() -> void:
	var trigger := _add(LeapTrigger.new()) as LeapTrigger
	var fired := record(trigger.triggered)
	trigger.fire()
	trigger.rearm()
	assert_false(trigger.is_fired())
	trigger.fire()
	assert_eq(fired.size(), 2)


func test_spikes_fire_every_time() -> void:
	var spikes := _add(Hazard.new()) as Hazard
	var fired := record(spikes.triggered)
	spikes.fire()
	spikes.fire()
	spikes.fire()
	assert_false(spikes.one_shot, "the hero respawns and can walk back into them")
	assert_eq(fired.size(), 3)


func test_each_trigger_sits_on_its_own_layer_and_watches_the_player() -> void:
	var cases := {
		_add(Pickup.new(Pickup.Kind.GEM)): LeapTrigger.LAYER_PICKUPS,
		_add(Hazard.new()): LeapTrigger.LAYER_HAZARDS,
		_add(Spring.new()): LeapTrigger.LAYER_TRIGGERS,
		_add(DashCrystal.new()): LeapTrigger.LAYER_TRIGGERS,
		_add(Checkpoint.new()): LeapTrigger.LAYER_TRIGGERS,
		_add(GoalFlag.new()): LeapTrigger.LAYER_TRIGGERS,
	}
	for node: Area2D in cases:
		assert_eq(node.collision_layer, cases[node], "%s is on the wrong layer" % node)
		assert_eq(node.collision_mask, LeapTrigger.LAYER_PLAYER, "%s must watch layer 2" % node)


func test_a_pickup_knows_its_kind_and_a_gem_its_index() -> void:
	var gem := _add(Pickup.new(Pickup.Kind.GEM, 2)) as Pickup
	assert_eq(gem.kind, Pickup.Kind.GEM)
	assert_eq(gem.index, 2)
	for kind: Pickup.Kind in Pickup.Kind.values():
		assert_true(Pickup.TEXTURES.has(kind), "no picture for kind %d" % kind)
		assert_true(Pickup.COLORS.has(kind), "no colour for kind %d" % kind)


func test_a_collected_pickup_removes_itself() -> void:
	var coin := _add(Pickup.new(Pickup.Kind.COIN)) as Pickup
	coin.pop_time = 0.05
	coin.fire()
	await tree.create_timer(0.2).timeout
	await tree.process_frame
	assert_false(is_instance_valid(coin))


func test_a_falling_hero_collects_a_coin_through_physics() -> void:
	var coin := _add(Pickup.new(Pickup.Kind.COIN)) as Pickup
	coin.position = Vector2(0, 200)
	var fired := record(coin.triggered)
	_hero_at(Vector2(0, 0))
	for i in 120:
		await tree.physics_frame
		if not fired.is_empty():
			break
	assert_eq(fired.size(), 1, "the hero fell through the coin")


func test_spikes_hurt_at_their_base_not_across_the_whole_cell() -> void:
	var floor_spikes := _add(Hazard.new(false)) as Hazard
	var ceiling_spikes := _add(Hazard.new(true)) as Hazard
	var low := floor_spikes.find_children("*", "CollisionShape2D", true, false)[0] as Node2D
	var high := ceiling_spikes.find_children("*", "CollisionShape2D", true, false)[0] as Node2D
	assert_true(low.position.y > 0.0, "floor spikes hurt in the lower half of the cell")
	assert_true(high.position.y < 0.0, "ceiling spikes hurt in the upper half")
	assert_true(Hazard.HIT_SIZE.y < LevelBuilder.TILE * 0.5)
	assert_true(ceiling_spikes.pointing_down)


# --- spring -----------------------------------------------------------------


func test_a_spring_throws_the_hero_at_its_own_speed_and_refills_the_dash() -> void:
	var spring := _add(Spring.new()) as Spring
	var hero := _hero_at(Vector2(0, -400))
	hero.dash_available = false
	var fired := record(spring.triggered)
	spring.launch(hero)
	assert_eq(hero.velocity.y, -spring.launch_speed)
	assert_true(hero.dash_available)
	assert_eq(fired.size(), 1)


func test_a_spring_rearms_and_launches_higher_than_a_jump() -> void:
	var spring := _add(Spring.new()) as Spring
	var hero := _hero_at(Vector2(0, -400))
	var fired := record(spring.triggered)
	spring.launch(hero)
	spring.launch(hero)
	assert_eq(fired.size(), 2, "the same pad can be ridden again")
	assert_false(spring.one_shot)
	assert_true(spring.launch_speed > hero.jump_speed * 1.3)


func test_landing_on_a_spring_launches_through_physics() -> void:
	_add(add_floor_2d())
	var spring := _add(Spring.new()) as Spring
	spring.position = Vector2(0, -16)
	var hero := _hero_at(Vector2(0, -120))
	var bounces := record(hero.bounced)
	var highest := hero.global_position.y
	for i in 120:
		await tree.physics_frame
		highest = minf(highest, hero.global_position.y)
	assert_true(bounces.size() >= 1, "the fall onto the pad should have bounced")
	assert_true(highest < -200.0, "thrown well above where it fell from, reached %f" % highest)


# --- dash crystal -----------------------------------------------------------


func test_a_crystal_refills_a_spent_dash_and_then_needs_time() -> void:
	var crystal := _add(DashCrystal.new()) as DashCrystal
	var hero := _hero_at(Vector2(0, -400))
	var used := record(crystal.triggered)
	hero.dash_available = false
	assert_true(crystal.offer(hero))
	assert_true(hero.dash_available)
	assert_false(crystal.is_available())
	hero.dash_available = false
	assert_false(crystal.offer(hero), "it has not grown back yet")
	assert_false(hero.dash_available)
	assert_eq(used.size(), 1)


func test_a_crystal_is_not_wasted_on_a_dash_that_is_still_ready() -> void:
	var crystal := _add(DashCrystal.new()) as DashCrystal
	var hero := _hero_at(Vector2(0, -400))
	assert_true(hero.dash_available)
	assert_false(crystal.offer(hero))
	assert_true(crystal.is_available(), "left for when it is needed")


func test_a_crystal_grows_back() -> void:
	var crystal := _add(DashCrystal.new()) as DashCrystal
	crystal.respawn_time = 0.1
	var hero := _hero_at(Vector2(500, -400))
	hero.dash_available = false
	crystal.offer(hero)
	await physics_frames(12)
	assert_true(crystal.is_available())
	hero.dash_available = false
	assert_true(crystal.offer(hero), "re-armed after its cooldown")


func test_dashing_while_already_inside_a_crystal_refills_on_the_spot() -> void:
	var crystal := _add(DashCrystal.new()) as DashCrystal
	crystal.position = Vector2(0, -1000)
	var hero := _hero_at(Vector2(0, -1000))
	hero.set_physics_process(false)
	await physics_frames(3)
	assert_true(crystal.is_available(), "a ready dash walked in and left it alone")
	hero.dash_available = false
	await physics_frames(3)
	assert_true(hero.dash_available, "spent inside the crystal: refilled without re-entering")
	assert_false(crystal.is_available())


# --- checkpoint and goal ----------------------------------------------------


func test_a_checkpoint_raises_once_and_remembers_its_index() -> void:
	var checkpoint := _add(Checkpoint.new(3)) as Checkpoint
	var fired := record(checkpoint.triggered)
	assert_false(checkpoint.is_raised())
	checkpoint.fire()
	checkpoint.fire()
	assert_true(checkpoint.is_raised())
	assert_eq(checkpoint.index, 3)
	assert_eq(fired.size(), 1)


func test_the_goal_fires_once() -> void:
	var goal := _add(GoalFlag.new()) as GoalFlag
	var fired := record(goal.triggered)
	goal.fire()
	goal.fire()
	assert_eq(fired.size(), 1)


# --- enemies ----------------------------------------------------------------


func test_a_grub_walks_its_patrol_and_never_leaves_it() -> void:
	var grub := _add(Enemy.new(Enemy.Kind.WALKER)) as Enemy
	grub.place(Vector2(100, 50), 40.0, 200.0)
	assert_eq(grub.position_at(0.0), Vector2(100, 50))
	assert_true(grub.position_at(0.5).x > 100.0, "it sets off to the right")
	var to_right_end := (200.0 - 100.0) / grub.walk_speed
	assert_almost_eq(grub.position_at(to_right_end).x, 200.0, 0.01)
	assert_true(grub.position_at(to_right_end + 0.5).x < 200.0, "and turns round at the end")
	for i in 400:
		var at := grub.position_at(i * 0.1)
		assert_true(at.x >= 40.0 - 0.01 and at.x <= 200.0 + 0.01, "left its patrol at %s" % at)
		assert_eq(at.y, 50.0)


func test_a_grub_repeats_its_patrol_exactly() -> void:
	var grub := _add(Enemy.new(Enemy.Kind.WALKER)) as Enemy
	grub.place(Vector2(100, 0), 40.0, 200.0)
	var lap := (200.0 - 40.0) * 2.0 / grub.walk_speed
	assert_almost_eq(grub.position_at(1.3).x, grub.position_at(1.3 + lap).x, 0.01)


func test_a_grub_with_nowhere_to_go_stands_still() -> void:
	var grub := _add(Enemy.new(Enemy.Kind.WALKER)) as Enemy
	grub.place(Vector2(70, 0), 70.0, 70.0)
	assert_eq(grub.position_at(5.0), Vector2(70, 0))


func test_a_wisp_flies_a_closed_loop_around_where_it_was_placed() -> void:
	var wisp := _add(Enemy.new(Enemy.Kind.FLYER)) as Enemy
	wisp.place(Vector2(300, 200))
	assert_eq(wisp.position_at(0.0), Vector2(300, 200))
	var back := wisp.position_at(wisp.loop_time)
	assert_almost_eq(back.x, 300.0, 0.01)
	assert_almost_eq(back.y, 200.0, 0.01)
	var quarter := wisp.position_at(wisp.loop_time * 0.25)
	assert_almost_eq(quarter.x, 300.0 + wisp.flight.x, 0.01, "furthest right a quarter in")
	for i in 100:
		var at := wisp.position_at(i * 0.05)
		assert_true(absf(at.x - 300.0) <= wisp.flight.x + 0.01)
		assert_true(absf(at.y - 200.0) <= wisp.flight.y + 0.01)


func test_an_enemy_moves_along_its_path_in_the_scene() -> void:
	var grub := _add(Enemy.new(Enemy.Kind.WALKER)) as Enemy
	grub.place(Vector2(100, 0), 40.0, 200.0)
	await physics_frames(30)
	assert_almost_eq(grub.position.x, grub.position_at(30.0 / 60.0).x, 1.0)


func test_a_stomp_is_falling_onto_the_top_half() -> void:
	assert_true(Enemy.is_stomp(100.0, 200.0, 100.0), "falling, feet level with the middle")
	assert_true(Enemy.is_stomp(90.0, 50.0, 100.0), "falling, feet above the middle")
	assert_true(Enemy.is_stomp(100.0 + Enemy.STOMP_ALLOWANCE, 50.0, 100.0), "the allowance")
	assert_false(Enemy.is_stomp(110.0, 200.0, 100.0), "feet below the middle: a hit from the side")
	assert_false(Enemy.is_stomp(90.0, 0.0, 100.0), "standing still is not a stomp")
	assert_false(Enemy.is_stomp(90.0, -100.0, 100.0), "rising into it is not a stomp")


func test_a_squashed_enemy_stops_and_announces_it_once() -> void:
	var grub := _add(Enemy.new(Enemy.Kind.WALKER)) as Enemy
	grub.place(Vector2(100, 0), 40.0, 200.0)
	grub.squash_time = 0.05
	var defeats := record(grub.defeated)
	grub.squash()
	grub.squash()
	assert_false(grub.is_alive())
	assert_eq(defeats.size(), 1)
	var at := grub.position
	await physics_frames(2)
	assert_eq(grub.position, at, "a squashed grub stays where it was squashed")
	await tree.create_timer(0.2).timeout
	await tree.process_frame
	assert_false(is_instance_valid(grub), "and then it is gone")


func test_touching_a_live_enemy_is_reported_with_the_hero() -> void:
	var grub := _add(Enemy.new(Enemy.Kind.WALKER)) as Enemy
	grub.place(Vector2(0, 200), 0.0, 0.0)
	var touches := record(grub.touched)
	var hero := _hero_at(Vector2(0, 0))
	for i in 120:
		await tree.physics_frame
		if not touches.is_empty():
			break
	assert_eq(touches.size(), 1)
	assert_eq(touches[0][0], grub)
	assert_eq(touches[0][1], hero)


# --- crumbling block --------------------------------------------------------


func test_a_block_holds_shakes_falls_and_grows_back() -> void:
	var block := _add(CrumbleBlock.new()) as CrumbleBlock
	var crumbled := record(block.crumbled)
	var restored := record(block.restored)
	block.set_physics_process(false)
	assert_eq(block.state(), CrumbleBlock.STATE_SOLID)
	block.advance(10.0)
	assert_eq(block.state(), CrumbleBlock.STATE_SOLID, "nothing happens until it is stepped on")
	block.step_on()
	assert_eq(block.state(), CrumbleBlock.STATE_SHAKING)
	assert_true(block.is_solid(), "it still holds while it shakes")
	block.advance(block.crumble_delay * 0.5)
	block.advance(0.0)
	assert_eq(block.state(), CrumbleBlock.STATE_SHAKING)
	block.advance(block.crumble_delay * 0.6)
	block.advance(0.0)
	assert_eq(block.state(), CrumbleBlock.STATE_FALLEN)
	assert_false(block.is_solid())
	assert_eq(crumbled.size(), 1)
	block.advance(block.restore_delay * 0.5)
	block.advance(0.0)
	assert_eq(block.state(), CrumbleBlock.STATE_FALLEN)
	block.advance(block.restore_delay * 0.6)
	block.advance(0.0)
	assert_eq(block.state(), CrumbleBlock.STATE_SOLID, "back after the restore delay")
	assert_eq(restored.size(), 1)


func test_stepping_on_a_shaking_block_does_not_restart_its_clock() -> void:
	var block := _add(CrumbleBlock.new()) as CrumbleBlock
	block.set_physics_process(false)
	block.step_on()
	block.advance(block.crumble_delay * 0.8)
	block.step_on()
	block.advance(block.crumble_delay * 0.3)
	block.advance(0.0)
	assert_eq(block.state(), CrumbleBlock.STATE_FALLEN)


func test_a_hero_standing_on_a_block_falls_through_when_it_goes() -> void:
	var block := _add(CrumbleBlock.new()) as CrumbleBlock
	block.crumble_delay = 0.5
	block.position = Vector2(0, 16)
	var hero := _hero_at(Vector2(0, -20))
	await physics_frames(15)
	assert_true(hero.is_on_floor(), "the block holds at first")
	assert_eq(block.state(), CrumbleBlock.STATE_SHAKING, "standing on it started the clock")
	await physics_frames(50)
	assert_eq(block.state(), CrumbleBlock.STATE_FALLEN)
	assert_false(hero.is_on_floor(), "and the hero falls with it")


func test_a_block_is_world_and_its_sensor_watches_the_player() -> void:
	var block := _add(CrumbleBlock.new()) as CrumbleBlock
	assert_eq(block.collision_layer, 1)
	for area: Area2D in block.find_children("*", "Area2D", true, false):
		assert_eq(area.collision_mask, LeapTrigger.LAYER_PLAYER)


# --- door -------------------------------------------------------------------


func test_a_door_reports_touches_until_it_is_opened() -> void:
	var door := _add(Door.new(2)) as Door
	var touches := record(door.touched)
	var opens := record(door.opened)
	door.touch()
	door.touch()
	assert_eq(touches.size(), 2, "locked: every touch is reported")
	assert_false(door.is_open())
	door.open()
	door.open()
	assert_true(door.is_open())
	assert_eq(opens.size(), 1)
	door.touch()
	assert_eq(touches.size(), 2, "an open door has nothing more to say")


func test_a_door_is_as_tall_as_its_column_of_cells() -> void:
	var door := _add(Door.new(3)) as Door
	var shape := door.get_child(0) as CollisionShape2D
	assert_eq((shape.shape as RectangleShape2D).size, Vector2(32, 96))
	assert_eq(shape.position, Vector2(0, 32), "centred below its top cell")
	assert_eq(door.collision_layer, 1, "a closed door is world")


func test_a_closed_door_blocks_the_hero_and_an_open_one_does_not() -> void:
	_add(add_floor_2d())
	var door := _add(Door.new(2)) as Door
	door.position = Vector2(100, -48)
	var hero := _hero_at(Vector2(0, -20))
	hero.input_override = 1.0
	await physics_frames(60)
	assert_true(hero.global_position.x < 100.0 - 16.0, "stopped at the door")
	door.open()
	await physics_frames(60)
	assert_true(hero.global_position.x > 130.0, "walked through once it opened")


# --- one-way plank ----------------------------------------------------------


func test_a_plank_lets_the_hero_up_through_it_and_holds_it_from_above() -> void:
	_add(add_floor_2d())
	var grid := TextGrid.parse("===")
	var parent := Node2D.new()
	_add(parent)
	parent.position = Vector2(-48, -96)
	LevelBuilder.build(parent, grid, LevelBuilder.TILE, {})
	var hero := _hero_at(Vector2(0, -20))
	await physics_frames(20)
	assert_true(hero.is_on_floor())
	hero.request_jump()
	var highest := hero.global_position.y
	for i in 30:
		await tree.physics_frame
		highest = minf(highest, hero.global_position.y)
	assert_true(highest < -96.0 - 14.0, "it passed up through the plank, reached %f" % highest)
	await physics_frames(40)
	assert_true(hero.is_on_floor())
	assert_almost_eq(hero.feet_y(), -96.0, 1.0, "and came to rest on top of it")
