extends GodotGoTest
## The build's maths: every upgrade, one stack at a time and at its limit, with
## no scene anywhere.

var _build: Loadout


func before_each() -> void:
	_build = Loadout.new()


func test_a_fresh_build_is_the_base_ship() -> void:
	assert_eq(_build.total(), 0)
	assert_eq(_build.owned(), [] as Array[StringName])
	assert_almost_eq(_build.fire_interval(), Loadout.BASE_FIRE_INTERVAL)
	assert_eq(_build.damage(), Loadout.BASE_DAMAGE)
	assert_eq(_build.projectiles(), 1)
	assert_eq(_build.rear_projectiles(), 0)
	assert_eq(_build.pierce(), 0)
	assert_almost_eq(_build.crit_chance(), 0.0)
	assert_almost_eq(_build.bullet_speed(), Loadout.BASE_BULLET_SPEED)
	assert_almost_eq(_build.blast_radius(), 0.0)
	assert_eq(_build.blast_damage(), 0)
	assert_eq(_build.blades(), 0)
	assert_almost_eq(_build.nova_interval(), 0.0)
	assert_almost_eq(_build.nova_radius(), 0.0)
	assert_eq(_build.nova_damage(), 0)
	assert_almost_eq(_build.magnet_radius(), Loadout.BASE_MAGNET_RADIUS)
	assert_almost_eq(_build.move_speed(), Loadout.BASE_MOVE_SPEED)
	assert_eq(_build.bonus_hull(), 0)
	assert_almost_eq(_build.dash_cooldown(), Loadout.BASE_DASH_COOLDOWN)


func test_rapid_fire_shortens_the_interval_by_a_fixed_factor_per_stack() -> void:
	_build.add(Upgrades.RAPID)
	assert_almost_eq(_build.fire_interval(), 0.2 * 0.85)
	_build.add(Upgrades.RAPID)
	assert_almost_eq(_build.fire_interval(), 0.2 * 0.85 * 0.85)


func test_the_fire_interval_never_drops_below_its_floor() -> void:
	_max_out(Upgrades.RAPID)
	assert_true(_build.fire_interval() >= Loadout.MIN_FIRE_INTERVAL)
	assert_true(_build.fire_interval() < Loadout.BASE_FIRE_INTERVAL * 0.5)


func test_heavy_rounds_add_a_point_of_damage_each() -> void:
	_build.add(Upgrades.POWER)
	assert_eq(_build.damage(), 2)
	_max_out(Upgrades.POWER)
	assert_eq(_build.damage(), 1 + Upgrades.max_stacks(Upgrades.POWER))


func test_split_shot_adds_a_bullet_and_fans_them_evenly_about_the_aim() -> void:
	_build.add(Upgrades.SPLIT)
	_build.add(Upgrades.SPLIT)
	assert_eq(_build.projectiles(), 3)
	var shots := _build.shot_directions(Vector2.RIGHT)
	assert_eq(shots.size(), 3)
	var step := deg_to_rad(Loadout.SPLIT_STEP_DEGREES)
	assert_almost_eq(shots[0].angle(), -step, 0.0001)
	assert_almost_eq(shots[1].angle(), 0.0, 0.0001)
	assert_almost_eq(shots[2].angle(), step, 0.0001)


func test_every_shot_direction_is_a_unit_vector_whatever_the_aim_length() -> void:
	_max_out(Upgrades.SPLIT)
	_max_out(Upgrades.REAR)
	for shot in _build.shot_directions(Vector2(30.0, -40.0)):
		assert_almost_eq(shot.length(), 1.0, 0.0001)


func test_no_aim_means_no_shots() -> void:
	assert_eq(_build.shot_directions(Vector2.ZERO).size(), 0)


func test_the_tail_gun_fires_straight_back() -> void:
	_build.add(Upgrades.REAR)
	var shots := _build.shot_directions(Vector2.UP)
	assert_eq(shots.size(), 2)
	assert_almost_eq(shots[0].distance_to(Vector2.UP), 0.0, 0.0001, "the forward shot is first")
	assert_almost_eq(shots[1].distance_to(Vector2.DOWN), 0.0, 0.0001)


func test_a_maxed_split_and_tail_gun_fire_six_bullets() -> void:
	_max_out(Upgrades.SPLIT)
	_max_out(Upgrades.REAR)
	var shots := _build.shot_directions(Vector2.RIGHT)
	assert_eq(shots.size(), 6)
	var forward := 0
	for shot in shots:
		if shot.dot(Vector2.RIGHT) > 0.0:
			forward += 1
	assert_eq(forward, 4)


func test_piercing_counts_the_extra_enemies_a_shot_passes_through() -> void:
	_build.add(Upgrades.PIERCE)
	assert_eq(_build.pierce(), 1)
	_max_out(Upgrades.PIERCE)
	assert_eq(_build.pierce(), 3)


func test_explosive_rounds_start_with_a_radius_and_grow() -> void:
	_build.add(Upgrades.BLAST)
	assert_almost_eq(_build.blast_radius(), Loadout.BLAST_BASE_RADIUS)
	assert_eq(_build.blast_damage(), 1)
	_build.add(Upgrades.BLAST)
	assert_almost_eq(
		_build.blast_radius(), Loadout.BLAST_BASE_RADIUS + Loadout.BLAST_RADIUS_PER_STACK
	)
	assert_eq(_build.blast_damage(), 1, "half of one damage, plus the second stack")


func test_blast_damage_follows_the_bullet_damage() -> void:
	_build.add(Upgrades.BLAST)
	_max_out(Upgrades.POWER)
	assert_eq(_build.blast_damage(), 3, "half of six")


func test_critical_adds_chance_and_triples_the_hit() -> void:
	_build.add(Upgrades.CRIT)
	assert_almost_eq(_build.crit_chance(), 0.12)
	assert_eq(_build.crit_damage(), 3)
	_max_out(Upgrades.CRIT)
	assert_almost_eq(_build.crit_chance(), 0.48)
	_build.add(Upgrades.POWER)
	assert_eq(_build.crit_damage(), 6)


func test_rail_coils_speed_the_bullets_up() -> void:
	_build.add(Upgrades.VELOCITY)
	assert_almost_eq(_build.bullet_speed(), 620.0 * 1.25)


func test_orbit_blades_count_and_hit_harder_with_heavy_rounds() -> void:
	_build.add(Upgrades.BLADES)
	assert_eq(_build.blades(), 1)
	assert_eq(_build.blade_damage(), Loadout.BLADE_DAMAGE)
	_build.add(Upgrades.POWER)
	_build.add(Upgrades.POWER)
	assert_eq(_build.blade_damage(), Loadout.BLADE_DAMAGE + 1)
	_max_out(Upgrades.BLADES)
	assert_eq(_build.blades(), 3)


func test_the_nova_gets_faster_wider_and_stronger() -> void:
	_build.add(Upgrades.NOVA)
	assert_almost_eq(_build.nova_interval(), Loadout.NOVA_BASE_INTERVAL)
	assert_almost_eq(_build.nova_radius(), Loadout.NOVA_BASE_RADIUS)
	assert_eq(_build.nova_damage(), 2)
	_max_out(Upgrades.NOVA)
	assert_almost_eq(_build.nova_interval(), 4.2 - 2.0 * 0.7)
	assert_almost_eq(_build.nova_radius(), 110.0 + 2.0 * 22.0)
	assert_eq(_build.nova_damage(), 4)
	assert_true(_build.nova_interval() > 1.0, "a maxed nova is still a pulse, not a beam")


func test_the_magnet_widens_the_pickup_radius() -> void:
	_build.add(Upgrades.MAGNET)
	assert_almost_eq(_build.magnet_radius(), 80.0 * 1.6)


func test_thrusters_raise_the_top_speed() -> void:
	_build.add(Upgrades.THRUSTERS)
	assert_almost_eq(_build.move_speed(), 250.0 * 1.12)


func test_plating_is_reported_as_bonus_hull() -> void:
	_max_out(Upgrades.PLATING)
	assert_eq(_build.bonus_hull(), 3)


func test_phase_dash_shortens_the_cooldown() -> void:
	_build.add(Upgrades.DASH)
	assert_almost_eq(_build.dash_cooldown(), 1.6 * 0.78)
	_max_out(Upgrades.DASH)
	assert_true(_build.dash_cooldown() > 0.5, "the dash never becomes free")


func test_every_upgrade_can_be_taken_exactly_to_its_limit() -> void:
	for id in Upgrades.ids():
		if Upgrades.is_instant(id):
			continue
		var build := Loadout.new()
		var taken := 0
		while build.add(id):
			taken += 1
			if taken > 50:
				break
		assert_eq(taken, Upgrades.max_stacks(id), "%s stacks" % id)
		assert_true(build.is_maxed(id))
		assert_eq(build.stacks(id), Upgrades.max_stacks(id))


func test_an_unknown_upgrade_is_refused() -> void:
	assert_false(_build.add(&"nonsense"))
	assert_eq(_build.total(), 0)
	assert_eq(_build.stacks(&"nonsense"), 0)


func test_an_instant_upgrade_is_accepted_but_never_held() -> void:
	assert_true(_build.add(Upgrades.REPAIR))
	assert_true(_build.add(Upgrades.REPAIR))
	assert_eq(_build.stacks(Upgrades.REPAIR), 0)
	assert_false(_build.is_maxed(Upgrades.REPAIR))
	assert_eq(_build.total(), 0)


func test_owned_lists_what_is_held_in_catalogue_order() -> void:
	_build.add(Upgrades.NOVA)
	_build.add(Upgrades.RAPID)
	_build.add(Upgrades.NOVA)
	assert_eq(_build.owned(), [Upgrades.RAPID, Upgrades.NOVA] as Array[StringName])
	assert_eq(_build.total(), 3)


func test_changed_fires_for_every_accepted_stack_and_no_refused_one() -> void:
	var changes := record(_build.changed)
	_build.add(Upgrades.REAR)
	_build.add(Upgrades.REAR)
	_build.add(Upgrades.REAR)
	assert_eq(changes.size(), 2, "the tail gun stops at two")


func _max_out(id: StringName) -> void:
	while _build.add(id):
		pass
