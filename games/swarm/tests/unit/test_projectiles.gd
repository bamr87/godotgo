extends GodotGoTest
## The three pooled things: player bullets, enemy bullets and experience
## shards. Contacts are delivered by emitting the area's own signal, which is
## exactly what the physics server does, without waiting for it to.

const BULLET_SCENE := preload("res://scenes/bullet.tscn")
const ENEMY_BULLET_SCENE := preload("res://scenes/enemy_bullet.tscn")
const SHARD_SCENE := preload("res://scenes/shard.tscn")
const ENEMY_SCENE := preload("res://scenes/enemy.tscn")
const SHIP_SCENE := preload("res://scenes/ship.tscn")
const ARENA := Rect2(-500.0, -500.0, 1000.0, 1000.0)

var _nodes: Array[Node] = []


func after_each() -> void:
	for node in _nodes:
		await free_node(node)
	_nodes.clear()


func test_a_bullet_sits_on_the_player_bullet_layer() -> void:
	var bullet := _bullet()
	assert_eq(bullet.collision_layer, 32, "layer 6 = player_bullets")
	assert_eq(bullet.collision_mask, 17, "world and enemies")


func test_launch_takes_speed_damage_pierce_and_crit_from_the_build() -> void:
	var bullet := _bullet()
	bullet.launch(
		Vector2(10, 20),
		Vector2(0, -3),
		ARENA,
		{"speed": 900.0, "damage": 4, "pierce": 2, "critical": true}
	)
	assert_eq(bullet.global_position, Vector2(10, 20))
	assert_almost_eq(bullet.direction().distance_to(Vector2.UP), 0.0, 0.0001)
	assert_almost_eq(bullet.speed, 900.0)
	assert_eq(bullet.damage, 4)
	assert_eq(bullet.pierce_left, 2)
	assert_true(bullet.critical)
	assert_false(bullet.is_spent())
	assert_true(bullet.visible)


func test_launch_without_stats_keeps_the_scene_values() -> void:
	var bullet := _bullet()
	var speed := bullet.speed
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA)
	assert_almost_eq(bullet.speed, speed)
	assert_eq(bullet.damage, 1)
	assert_eq(bullet.pierce_left, 0)
	assert_false(bullet.critical)


func test_a_bullet_flies_straight_at_its_speed() -> void:
	var bullet := _bullet()
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA, {"speed": 300.0})
	await physics_frames(12)
	assert_almost_eq(bullet.global_position.x, 300.0 * 12.0 / 60.0, 6.0)
	assert_almost_eq(bullet.global_position.y, 0.0, 0.01)


func test_a_bullet_expires_at_the_arena_edge() -> void:
	var bullet := _bullet()
	var expired := record(bullet.expired)
	bullet.launch(Vector2(480, 0), Vector2.RIGHT, ARENA, {"speed": 600.0})
	await physics_frames(6)
	assert_true(bullet.is_spent())
	assert_eq(expired.size(), 1)
	assert_false(bullet.visible)


func test_a_bullet_expires_when_its_life_runs_out() -> void:
	var bullet := _bullet()
	bullet.lifetime = 0.1
	var expired := record(bullet.expired)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, Rect2(), {"speed": 10.0})
	assert_almost_eq(bullet.time_left(), 0.1)
	await physics_frames(9)
	assert_eq(expired.size(), 1)
	assert_true(bullet.is_spent())


func test_a_bullet_damages_the_enemy_it_strikes_and_is_spent() -> void:
	var bullet := _bullet()
	var enemy := _enemy("brute")
	var hits := record(bullet.hit)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA, {"damage": 3})
	bullet.body_entered.emit(enemy)
	assert_eq(enemy.health, enemy.stats.max_health - 3)
	assert_true(bullet.is_spent())
	assert_eq(hits.size(), 1)
	assert_eq(hits[0][1], enemy)


func test_a_spent_bullet_ignores_further_contacts() -> void:
	var bullet := _bullet()
	var enemy := _enemy("brute")
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA)
	bullet.body_entered.emit(enemy)
	bullet.body_entered.emit(enemy)
	assert_eq(enemy.health, enemy.stats.max_health - 1, "one bullet, one hit")


func test_a_piercing_bullet_carries_on_through_that_many_enemies() -> void:
	var bullet := _bullet()
	var hits := record(bullet.hit)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA, {"pierce": 2})
	var first := _enemy("brute")
	var second := _enemy("brute")
	var third := _enemy("brute")
	bullet.body_entered.emit(first)
	assert_false(bullet.is_spent())
	bullet.body_entered.emit(second)
	assert_false(bullet.is_spent())
	assert_eq(bullet.pierce_left, 0)
	bullet.body_entered.emit(third)
	assert_true(bullet.is_spent(), "the third enemy stops it")
	assert_eq(hits.size(), 3)
	for enemy: Enemy in [first, second, third]:
		assert_eq(enemy.health, enemy.stats.max_health - 1)


func test_a_bullet_passes_through_a_corpse_without_being_used_up() -> void:
	var bullet := _bullet()
	var corpse := _enemy("drone")
	corpse.kill()
	var hits := record(bullet.hit)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA)
	bullet.body_entered.emit(corpse)
	assert_false(bullet.is_spent())
	assert_eq(hits.size(), 0)


func test_a_wall_ends_a_bullet_whatever_its_pierce() -> void:
	var bullet := _bullet()
	var wall := StaticBody2D.new()
	add_node(wall)
	_nodes.append(wall)
	var expired := record(bullet.expired)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA, {"pierce": 3})
	bullet.body_entered.emit(wall)
	assert_true(bullet.is_spent())
	assert_eq(expired.size(), 1)


func test_the_pool_hooks_park_and_revive_a_bullet() -> void:
	var bullet := _bullet()
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA, {"pierce": 2, "critical": true})
	bullet.pool_released()
	assert_true(bullet.is_spent())
	assert_false(bullet.visible)
	assert_eq(bullet.pierce_left, 0)
	assert_false(bullet.critical)
	bullet.pool_acquired()
	assert_false(bullet.is_spent())
	assert_true(bullet.visible)


func test_an_enemy_bullet_sits_on_its_own_layer_and_sees_the_ship() -> void:
	var bullet := _enemy_bullet()
	assert_eq(bullet.collision_layer, 64, "layer 7 = enemy_bullets")
	assert_eq(bullet.collision_mask, 3, "world and player")


func test_an_enemy_bullet_reports_a_hit_and_does_no_damage_itself() -> void:
	Game.reset()
	Game.start(3)
	var bullet := _enemy_bullet()
	var ship := _ship()
	var hits := record(bullet.hit)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA, 150.0)
	assert_almost_eq(bullet.speed, 150.0)
	bullet.body_entered.emit(ship)
	assert_true(bullet.is_spent())
	assert_eq(hits.size(), 1)
	assert_eq(Game.hull, Game.BASE_HULL, "what a hit costs is the session's rule, not the bullet's")
	Game.reset()


func test_an_enemy_bullet_passes_through_an_untouchable_ship() -> void:
	var bullet := _enemy_bullet()
	var ship := _ship()
	ship.grant_invulnerability(1.0)
	var hits := record(bullet.hit)
	bullet.launch(Vector2.ZERO, Vector2.RIGHT, ARENA)
	bullet.body_entered.emit(ship)
	assert_false(bullet.is_spent(), "a dash is a way out of a ring, not a way to pop it")
	assert_eq(hits.size(), 0)


func test_an_enemy_bullet_ends_at_a_wall_the_edge_or_the_end_of_its_life() -> void:
	var walled := _enemy_bullet()
	var wall := StaticBody2D.new()
	add_node(wall)
	_nodes.append(wall)
	var by_wall := record(walled.expired)
	walled.launch(Vector2.ZERO, Vector2.RIGHT, ARENA)
	walled.body_entered.emit(wall)
	assert_eq(by_wall.size(), 1)

	var edged := _enemy_bullet()
	var by_edge := record(edged.expired)
	edged.launch(Vector2(495, 0), Vector2.RIGHT, ARENA, 600.0)
	var aged := _enemy_bullet()
	aged.lifetime = 0.05
	var by_age := record(aged.expired)
	aged.launch(Vector2.ZERO, Vector2.RIGHT, Rect2(), 5.0)
	await physics_frames(6)
	assert_eq(by_edge.size(), 1)
	assert_eq(by_age.size(), 1)


func test_a_shard_lies_where_it_fell_until_the_ship_comes_near() -> void:
	var ship := _ship()
	ship.position = Vector2(400, 0)
	var shard := _shard(ship)
	shard.magnet_radius = 100.0
	shard.drop(Vector2.ZERO, 3)
	assert_eq(shard.value, 3)
	assert_true(shard.is_live())
	await physics_frames(10)
	assert_false(shard.is_homing())
	assert_almost_eq(shard.global_position.length(), 0.0, 0.5)


func test_a_dropped_shard_slides_and_comes_to_rest() -> void:
	var shard := _shard(null)
	shard.drop(Vector2.ZERO, 1, Vector2(200, 0))
	await physics_frames(6)
	var early := shard.global_position.x
	assert_true(early > 5.0, "it pops out of the enemy")
	await physics_frames(90)
	var settled := shard.global_position.x
	await physics_frames(10)
	assert_almost_eq(shard.global_position.x, settled, 0.5, "and then stops")


func test_a_shard_flies_to_a_ship_inside_the_magnet_and_is_collected_once() -> void:
	var ship := _ship()
	ship.position = Vector2(90, 0)
	var shard := _shard(ship)
	shard.magnet_radius = 100.0
	var collected := record(shard.collected)
	shard.drop(Vector2.ZERO, 2)
	for i in 120:
		await tree.physics_frame
		if not collected.is_empty():
			break
	assert_eq(collected.size(), 1)
	assert_false(shard.is_live())
	await physics_frames(5)
	assert_eq(collected.size(), 1, "a collected shard does not report again")


func test_a_pulled_shard_keeps_coming_when_the_ship_outruns_the_magnet() -> void:
	var ship := _ship()
	ship.position = Vector2(90, 0)
	var shard := _shard(ship)
	shard.magnet_radius = 100.0
	shard.drop(Vector2.ZERO, 1)
	await physics_frames(2)
	assert_true(shard.is_homing())
	ship.position = Vector2(700, 0)
	await physics_frames(20)
	assert_true(shard.is_homing())
	assert_true(shard.global_position.x > 50.0)


func test_the_end_of_wave_sweep_pulls_a_shard_from_anywhere() -> void:
	var ship := _ship()
	ship.position = Vector2(450, 0)
	var shard := _shard(ship)
	shard.magnet_radius = 50.0
	shard.drop(Vector2.ZERO, 1)
	shard.vacuum = true
	await physics_frames(10)
	assert_true(shard.is_homing())
	assert_true(shard.global_position.x > 10.0)


func test_a_shard_is_always_worth_something() -> void:
	var shard := _shard(null)
	shard.drop(Vector2.ZERO, 0)
	assert_eq(shard.value, 1)


func test_the_pool_hooks_park_a_shard() -> void:
	var shard := _shard(null)
	shard.drop(Vector2.ZERO, 1, Vector2(50, 0))
	shard.vacuum = true
	shard.pool_released()
	assert_false(shard.is_live())
	assert_false(shard.vacuum)
	assert_false(shard.visible)
	shard.pool_acquired()
	assert_true(shard.visible)


func _bullet() -> Bullet:
	var bullet := BULLET_SCENE.instantiate() as Bullet
	add_node(bullet)
	_nodes.append(bullet)
	return bullet


func _enemy_bullet() -> EnemyBullet:
	var bullet := ENEMY_BULLET_SCENE.instantiate() as EnemyBullet
	add_node(bullet)
	_nodes.append(bullet)
	return bullet


func _shard(ship: Node2D) -> Shard:
	var shard := SHARD_SCENE.instantiate() as Shard
	shard.target = ship
	add_node(shard)
	_nodes.append(shard)
	return shard


func _ship() -> Ship:
	var ship := SHIP_SCENE.instantiate() as Ship
	ship.use_input_override = true
	add_node(ship)
	_nodes.append(ship)
	return ship


# A solid enemy parked far from everything, with physics off.
func _enemy(kind: String) -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	var stats := (load("res://resources/%s.tres" % kind) as EnemyStats).duplicate() as EnemyStats
	stats.spawn_time = 0.0
	enemy.stats = stats
	enemy.position = Vector2(-4000, -4000)
	add_node(enemy)
	_nodes.append(enemy)
	enemy.set_physics_process(false)
	enemy.state_machine.update(1.0 / 60.0)
	return enemy
