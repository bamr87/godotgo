extends GodotGoTest
## Swarm's rulebook, asserted with no scene: the wave ladder, the hull, the
## combo, experience, and the pause-choose-resume loop of a level-up.


func before_each() -> void:
	Game.reset()
	Game.upgrade_seed = Game.DEFAULT_UPGRADE_SEED


func after_each() -> void:
	Game.reset()
	Game.upgrade_seed = Game.DEFAULT_UPGRADE_SEED


func test_game_is_a_session() -> void:
	assert_is(Game, Session)
	assert_eq(ProjectSettings.get_setting("autoload/Game"), "*res://scripts/game.gd")


func test_a_round_starts_with_a_full_hull_and_a_bare_build() -> void:
	var hull := record(Game.hull_changed)
	Game.start(10)
	assert_true(Game.is_playing())
	assert_eq(Game.goal, 10)
	assert_eq(Game.hull, Game.BASE_HULL)
	assert_eq(Game.max_hull, Game.BASE_HULL)
	assert_eq(Game.level, 1)
	assert_eq(Game.xp, 0)
	assert_eq(Game.wave, 0)
	assert_eq(Game.loadout.total(), 0)
	assert_false(Game.is_choosing())
	assert_eq(hull.size(), 1, "a HUD can draw itself from the signal alone")
	assert_eq(hull[0][0], Game.BASE_HULL)


func test_waves_are_counted_and_an_empty_wave_is_refused() -> void:
	Game.start(3)
	var started := record(Game.wave_started)
	assert_false(Game.start_wave(0), "an empty wave could never clear")
	assert_true(Game.start_wave(4))
	assert_eq(Game.wave, 1)
	assert_eq(Game.enemies_left, 4)
	assert_true(Game.wave_in_progress())
	assert_eq(started.size(), 1)
	assert_eq(started[0][1], 4)


func test_a_wave_cannot_start_before_the_round_does() -> void:
	assert_false(Game.start_wave(3))
	assert_eq(Game.register_kill(10), 0)
	assert_false(Game.take_damage())
	assert_eq(Game.add_xp(50), 0)


func test_the_last_kill_clears_the_wave_and_pays_a_bonus() -> void:
	Game.start(3)
	Game.start_wave(2)
	var cleared := record(Game.wave_cleared)
	Game.register_kill(10)
	assert_eq(cleared.size(), 0)
	Game.register_kill(10)
	assert_eq(cleared.size(), 1)
	assert_eq(Game.progress, 1)
	assert_eq(Game.score, 20 + Game.POINTS_PER_WAVE)
	assert_false(Game.wave_in_progress())


func test_later_waves_pay_a_bigger_bonus() -> void:
	Game.start(5)
	Game.start_wave(1)
	Game.register_kill(0)
	Game.start_wave(1)
	Game.register_kill(0)
	assert_eq(Game.score, Game.POINTS_PER_WAVE * 1 + Game.POINTS_PER_WAVE * 2)


func test_clearing_the_final_wave_wins_before_wave_cleared_is_heard() -> void:
	Game.start(1)
	Game.start_wave(1)
	var states: Array = []
	Game.wave_cleared.connect(func(_wave: int) -> void: states.append(Game.state), CONNECT_ONE_SHOT)
	Game.register_kill(10)
	assert_eq(Game.state, Session.State.WON)
	assert_eq(states, [Session.State.WON], "a listener must not queue a wave that never comes")


func test_the_kill_signal_sees_the_wave_counter_already_moved() -> void:
	Game.start(3)
	Game.start_wave(3)
	var seen: Array = []
	Game.kills_changed.connect(
		func(_kills: int) -> void: seen.append(Game.enemies_left), CONNECT_ONE_SHOT
	)
	Game.register_kill(5)
	assert_eq(seen, [2])


func test_reinforcements_keep_the_wave_open() -> void:
	Game.start(3)
	Game.start_wave(1)
	assert_true(Game.reinforce_wave(2), "a splitter's brood, a boss's summons")
	Game.register_kill(5)
	assert_true(Game.wave_in_progress())
	Game.register_kill(5)
	Game.register_kill(5)
	assert_eq(Game.progress, 1)
	assert_false(Game.reinforce_wave(0))


func test_a_forgotten_wave_can_be_followed_by_another() -> void:
	Game.start(3)
	Game.start_wave(5)
	assert_true(Game.forget_wave())
	assert_false(Game.wave_in_progress())
	assert_false(Game.forget_wave(), "nothing left to forget")
	assert_eq(Game.progress, 0, "forgetting is not clearing")
	assert_true(Game.start_wave(2))
	assert_eq(Game.wave, 2)


func test_damage_spends_hull_and_the_last_point_loses_the_round() -> void:
	Game.start(3)
	var lost := record(Game.lost)
	for i in Game.BASE_HULL - 1:
		assert_true(Game.take_damage())
	assert_eq(Game.hull, 1)
	assert_false(Game.take_damage(), "false once the hull is gone")
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost.size(), 1)
	assert_eq(lost[0][0], Session.REASON_DEATH)
	assert_false(Game.take_damage(), "a finished round takes no more damage")


func test_overkill_stops_at_zero() -> void:
	Game.start(3)
	Game.take_damage(99)
	assert_eq(Game.hull, 0)


func test_a_locked_hull_takes_no_damage_and_keeps_the_combo() -> void:
	Game.start(3)
	Game.start_wave(9)
	Game.register_kill(1)
	Game.hull_locked = true
	assert_true(Game.take_damage(3))
	assert_eq(Game.hull, Game.BASE_HULL)
	assert_eq(Game.combo, 1)
	Game.reset()
	assert_false(Game.hull_locked, "reset clears the assist")


func test_healing_stops_at_the_maximum() -> void:
	Game.start(3)
	Game.take_damage(3)
	assert_eq(Game.heal(2), 2)
	assert_eq(Game.heal(5), 1)
	assert_eq(Game.hull, Game.max_hull)
	assert_eq(Game.heal(1), 0)
	assert_eq(Game.heal(-1), 0)


func test_the_combo_multiplies_the_score_every_few_kills() -> void:
	Game.start(3)
	Game.start_wave(50)
	for i in Game.COMBO_STEP - 1:
		assert_eq(Game.register_kill(10), 10)
	assert_eq(Game.multiplier(), 1)
	assert_eq(Game.register_kill(10), 20, "the fifth kill in a row is worth double")
	assert_eq(Game.multiplier(), 2)
	assert_eq(Game.combo, Game.COMBO_STEP)


func test_the_multiplier_has_a_ceiling() -> void:
	Game.start(3)
	Game.start_wave(500)
	for i in 200:
		Game.register_kill(1)
	assert_eq(Game.multiplier(), Game.MAX_MULTIPLIER)
	assert_eq(Game.best_combo, 200)


func test_an_idle_combo_lapses() -> void:
	Game.start(3)
	Game.start_wave(9)
	var changes := record(Game.combo_changed)
	Game.register_kill(1)
	Game.register_kill(1)
	Game.tick(Game.COMBO_WINDOW - 0.1)
	assert_eq(Game.combo, 2, "still inside the window")
	Game.tick(0.2)
	assert_eq(Game.combo, 0)
	assert_eq(Game.best_combo, 2)
	assert_eq(changes[changes.size() - 1][0], 0)


func test_a_kill_refills_the_combo_window() -> void:
	Game.start(3)
	Game.start_wave(9)
	Game.register_kill(1)
	Game.tick(Game.COMBO_WINDOW - 0.1)
	Game.register_kill(1)
	Game.tick(Game.COMBO_WINDOW - 0.1)
	assert_eq(Game.combo, 2)


func test_taking_a_hit_breaks_the_combo() -> void:
	Game.start(3)
	Game.start_wave(9)
	for i in 6:
		Game.register_kill(1)
	Game.take_damage()
	assert_eq(Game.combo, 0)
	assert_eq(Game.multiplier(), 1)
	assert_eq(Game.best_combo, 6)


func test_each_level_costs_more_experience_than_the_last() -> void:
	assert_eq(Game.xp_needed(1), Game.XP_BASE)
	assert_eq(Game.xp_needed(2), Game.XP_BASE + Game.XP_STEP)
	assert_eq(Game.xp_needed(5), Game.XP_BASE + Game.XP_STEP * 4)
	assert_eq(Game.xp_needed(0), Game.XP_BASE, "there is no level below one")


func test_experience_below_the_threshold_only_fills_the_bar() -> void:
	Game.start(3)
	var bar := record(Game.xp_changed)
	assert_eq(Game.add_xp(Game.XP_BASE - 1), 0)
	assert_eq(Game.level, 1)
	assert_true(Game.is_playing())
	assert_eq(bar[bar.size() - 1][0], Game.XP_BASE - 1)
	assert_eq(Game.add_xp(0), 0)


func test_a_level_pauses_the_round_and_offers_three_cards() -> void:
	Game.start(3)
	var offers := record(Game.upgrades_offered)
	var levels := record(Game.levelled_up)
	assert_eq(Game.add_xp(Game.XP_BASE), 1)
	assert_eq(Game.level, 2)
	assert_eq(Game.xp, 0)
	assert_true(Game.is_playing(), "the level is earned mid-step; the cards wait for the tick")
	assert_eq(offers.size(), 0)
	Game.tick(0.0)
	assert_eq(Game.state, Session.State.PAUSED)
	assert_true(Game.is_choosing())
	assert_eq(Game.choices.size(), Game.CHOICES_PER_LEVEL)
	assert_eq(offers.size(), 1)
	assert_eq(levels[0][0], 2)
	for id in Game.choices:
		assert_true(Upgrades.has(id))


func test_choosing_a_card_applies_it_and_resumes_the_round() -> void:
	Game.start(3)
	_level_up()
	var picked := Game.choices[1]
	var chosen := record(Game.upgrade_chosen)
	assert_true(Game.choose_upgrade(1))
	assert_true(Game.is_playing())
	assert_false(Game.is_choosing())
	assert_eq(Game.pending_level_ups, 0)
	assert_eq(chosen.size(), 1)
	assert_eq(chosen[0][0], picked)
	if not Upgrades.is_instant(picked):
		assert_eq(Game.loadout.stacks(picked), 1)


func test_a_choice_out_of_range_changes_nothing() -> void:
	Game.start(3)
	assert_false(Game.choose_upgrade(0), "nothing on offer yet")
	_level_up()
	assert_false(Game.choose_upgrade(-1))
	assert_false(Game.choose_upgrade(3))
	assert_true(Game.is_choosing())
	assert_eq(Game.loadout.total(), 0)


func test_two_levels_at_once_deal_two_hands_before_resuming() -> void:
	Game.start(3)
	var gained := Game.add_xp(Game.xp_needed(1) + Game.xp_needed(2))
	assert_eq(gained, 2)
	assert_eq(Game.level, 3)
	assert_eq(Game.pending_level_ups, 2)
	assert_true(Game.deal_pending())
	assert_true(Game.choose_upgrade(0))
	assert_eq(Game.state, Session.State.PAUSED, "one hand is still owed")
	assert_true(Game.is_choosing())
	assert_true(Game.choose_upgrade(0))
	assert_true(Game.is_playing())


func test_dealing_is_a_no_op_with_nothing_owed_or_cards_already_out() -> void:
	Game.start(3)
	assert_false(Game.deal_pending())
	assert_true(Game.is_playing())
	_level_up()
	var hand := Game.choices.duplicate()
	assert_true(Game.deal_pending(), "cards are still on offer")
	assert_eq(Game.choices, hand, "and they are the same cards")


func test_a_kill_in_the_same_step_as_a_level_is_still_counted() -> void:
	# The shard that fills the bar and the bullet that kills the last enemy can
	# land in one physics step. If the level paused the session there and then,
	# the kill would be refused and the wave could never clear.
	Game.start(3)
	Game.start_wave(1)
	Game.add_xp(Game.XP_BASE)
	assert_eq(Game.register_kill(10), 10)
	assert_eq(Game.progress, 1)
	Game.tick(0.0)
	assert_true(Game.is_choosing(), "and the cards arrive on the tick")


func test_leftover_experience_carries_into_the_next_level() -> void:
	Game.start(3)
	Game.add_xp(Game.XP_BASE + 2)
	assert_eq(Game.xp, 2)


func test_the_same_seed_deals_the_same_cards_every_run() -> void:
	Game.upgrade_seed = 9001
	Game.start(3)
	_level_up()
	var first := Game.choices.duplicate()
	assert_eq(first.size(), 3)
	Game.reset()
	Game.start(3)
	_level_up()
	assert_eq(Game.choices, first)
	Game.reset()
	Game.upgrade_seed = 9002
	Game.start(3)
	_level_up()
	var other := Game.choices.duplicate()
	Game.choose_upgrade(0)
	_level_up()
	assert_true(other != first or Game.choices != first, "a new seed should deal differently")


func test_field_repair_is_not_offered_to_an_undamaged_ship() -> void:
	Game.start(3)
	for i in 12:
		_level_up()
		assert_true(Game.is_choosing())
		assert_false(Game.choices.has(Upgrades.REPAIR), "nothing to repair")
		Game.choose_upgrade(0)


func test_plating_raises_the_hull_and_fills_the_new_point() -> void:
	Game.start(3)
	Game.take_damage()
	_force_choice(Upgrades.PLATING)
	assert_eq(Game.max_hull, Game.BASE_HULL + 1)
	assert_eq(Game.hull, Game.BASE_HULL, "one lost, one gained")


func test_field_repair_restores_hull_without_joining_the_build() -> void:
	Game.start(3)
	Game.take_damage(3)
	_force_choice(Upgrades.REPAIR)
	assert_eq(Game.hull, 1 + Loadout.REPAIR_AMOUNT)
	assert_eq(Game.loadout.stacks(Upgrades.REPAIR), 0)
	assert_false(Game.loadout.owned().has(Upgrades.REPAIR))


func test_a_build_with_nothing_left_is_paid_in_score_instead() -> void:
	Game.start(3)
	for id in Upgrades.ids():
		while not Upgrades.is_instant(id) and Game.loadout.add(id):
			pass
	var before := Game.score
	assert_eq(Game.add_xp(Game.xp_needed(1)), 1)
	assert_false(Game.deal_pending())
	assert_true(Game.is_playing(), "no cards, so no pause")
	assert_false(Game.is_choosing())
	assert_eq(Game.score, before + Game.CONSOLATION_POINTS)
	assert_eq(Game.pending_level_ups, 0)


func test_reset_clears_every_counter() -> void:
	Game.start(3)
	Game.start_wave(4)
	Game.register_kill(10)
	Game.take_damage()
	_level_up()
	Game.choose_upgrade(0)
	Game.reset()
	assert_eq(Game.state, Session.State.READY)
	assert_eq(Game.wave, 0)
	assert_eq(Game.kills, 0)
	assert_eq(Game.hull, Game.BASE_HULL)
	assert_eq(Game.max_hull, Game.BASE_HULL)
	assert_eq(Game.enemies_left, 0)
	assert_eq(Game.combo, 0)
	assert_eq(Game.best_combo, 0)
	assert_eq(Game.xp, 0)
	assert_eq(Game.level, 1)
	assert_eq(Game.pending_level_ups, 0)
	assert_eq(Game.loadout.total(), 0)
	assert_false(Game.is_choosing())


func test_starting_again_hands_out_a_new_build() -> void:
	Game.start(3)
	Game.loadout.add(Upgrades.RAPID)
	var old := Game.loadout
	Game.start(3)
	assert_eq(Game.loadout.total(), 0)
	assert_ne(Game.loadout, old)


func test_the_summary_carries_what_the_score_table_needs() -> void:
	Game.start(1)
	Game.start_wave(1)
	Game.register_kill(40)
	var summary := Game.summary()
	assert_eq(summary["wave"], 1)
	assert_eq(summary["kills"], 1)
	assert_eq(summary["level"], 1)
	assert_eq(summary["best_combo"], 1)
	assert_eq(summary["won"], true)
	assert_eq(summary["score"], 40 + Game.POINTS_PER_WAVE)


func test_debug_state_speaks_swarm() -> void:
	Game.start(3)
	Game.start_wave(2)
	var state := Game.debug_state()
	for key in ["wave", "hull", "max_hull", "enemies_left", "kills", "combo", "level", "xp"]:
		assert_true(state.has(key), "debug_state has no %s" % key)
	assert_eq(state["enemies_left"], 2)


# Fills the experience bar and deals the cards, as a shard and a tick would.
func _level_up() -> void:
	Game.add_xp(Game.xp_needed(Game.level))
	Game.deal_pending()


# Levels up until [param id] is on the table, then takes it. The hand is drawn
# from a seeded generator, so this always ends the same way.
func _force_choice(id: StringName) -> void:
	for attempt in 80:
		_level_up()
		var index := Game.choices.find(id)
		if index >= 0:
			assert_true(Game.choose_upgrade(index))
			return
		# Take something that will not disturb the hull instead.
		var safe := 0
		for i in Game.choices.size():
			if Game.choices[i] != Upgrades.PLATING and Game.choices[i] != Upgrades.REPAIR:
				safe = i
				break
		var took := Game.choices[safe]
		Game.choose_upgrade(safe)
		if took == Upgrades.PLATING or took == Upgrades.REPAIR:
			fail("had to take %s while looking for %s" % [took, id])
			return
	fail("%s was never offered" % id)
