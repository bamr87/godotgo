extends GodotGoTest
## The upgrade catalogue, and the cards a build is dealt from it.


func test_the_catalogue_is_big_enough_to_build_with() -> void:
	assert_true(Upgrades.ids().size() >= 12, "only %d upgrades" % Upgrades.ids().size())


func test_every_upgrade_has_a_title_a_line_of_text_a_limit_and_a_weight() -> void:
	for id in Upgrades.ids():
		assert_true(Upgrades.has(id))
		assert_false(Upgrades.title(id).is_empty(), "%s has no title" % id)
		assert_false(Upgrades.text(id).is_empty(), "%s has no text" % id)
		assert_true(Upgrades.max_stacks(id) >= 1, "%s has no stacks" % id)
		assert_true(Upgrades.weight(id) > 0.0, "%s can never be drawn" % id)


func test_every_upgrade_has_an_icon_on_disk() -> void:
	for id in Upgrades.ids():
		assert_true(ResourceLoader.exists(Upgrades.icon_path(id)), "no icon for %s" % id)


func test_titles_are_unique() -> void:
	var seen := {}
	for id in Upgrades.ids():
		assert_false(
			seen.has(Upgrades.title(id)), "two upgrades are called %s" % Upgrades.title(id)
		)
		seen[Upgrades.title(id)] = true


func test_an_unknown_upgrade_reads_as_nothing() -> void:
	assert_false(Upgrades.has(&"nonsense"))
	assert_eq(Upgrades.title(&"nonsense"), "")
	assert_eq(Upgrades.max_stacks(&"nonsense"), 0)
	assert_almost_eq(Upgrades.weight(&"nonsense"), 0.0)


func test_only_field_repair_is_instant() -> void:
	for id in Upgrades.ids():
		assert_eq(Upgrades.is_instant(id), id == Upgrades.REPAIR)


func test_a_hand_is_three_different_cards() -> void:
	var hand := Loadout.new().draw(Rng.new(5), 3)
	assert_eq(hand.size(), 3)
	assert_ne(hand[0], hand[1])
	assert_ne(hand[1], hand[2])
	assert_ne(hand[0], hand[2])


func test_the_same_seed_deals_the_same_hands() -> void:
	var first := _deal(Rng.new(77), 6)
	var second := _deal(Rng.new(77), 6)
	assert_eq(first, second)


func test_a_different_seed_deals_differently() -> void:
	assert_ne(_deal(Rng.new(77), 6), _deal(Rng.new(78), 6))


func test_a_maxed_upgrade_is_never_offered() -> void:
	var build := Loadout.new()
	while build.add(Upgrades.RAPID):
		pass
	while build.add(Upgrades.POWER):
		pass
	var rng := Rng.new(3)
	for i in 200:
		var hand := build.draw(rng, 3)
		assert_false(hand.has(Upgrades.RAPID), "a maxed upgrade was dealt")
		assert_false(hand.has(Upgrades.POWER), "a maxed upgrade was dealt")


func test_an_excluded_upgrade_is_never_offered() -> void:
	var rng := Rng.new(9)
	var excluded: Array[StringName] = [Upgrades.REPAIR, Upgrades.NOVA]
	for i in 200:
		var hand := Loadout.new().draw(rng, 3, excluded)
		assert_false(hand.has(Upgrades.REPAIR))
		assert_false(hand.has(Upgrades.NOVA))


func test_the_hand_shrinks_when_little_is_left() -> void:
	var build := Loadout.new()
	var excluded: Array[StringName] = [Upgrades.REPAIR]
	for id in Upgrades.ids():
		if id == Upgrades.MAGNET or id == Upgrades.DASH:
			continue
		while not Upgrades.is_instant(id) and build.add(id):
			pass
	var hand := build.draw(Rng.new(1), 3, excluded)
	hand.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	assert_eq(hand, [Upgrades.DASH, Upgrades.MAGNET] as Array[StringName])


func test_drafting_the_first_card_every_time_ends_with_everything_maxed() -> void:
	var build := Loadout.new()
	var rng := Rng.new(2026)
	var excluded: Array[StringName] = [Upgrades.REPAIR]
	var picks := 0
	while true:
		var hand := build.draw(rng, 3, excluded)
		if hand.is_empty():
			break
		assert_true(build.add(hand[0]))
		picks += 1
		if picks > 500:
			fail("the draft never ran dry")
			break
	for id in Upgrades.ids():
		if not Upgrades.is_instant(id):
			assert_true(build.is_maxed(id), "%s was left unfinished" % id)
	assert_eq(picks, build.total())


func test_heavier_upgrades_are_dealt_more_often() -> void:
	var rng := Rng.new(41)
	var counts := {}
	for i in 600:
		for id in Loadout.new().draw(rng, 1, [Upgrades.REPAIR] as Array[StringName]):
			counts[id] = int(counts.get(id, 0)) + 1
	assert_true(
		int(counts.get(Upgrades.RAPID, 0)) > int(counts.get(Upgrades.MAGNET, 0)),
		"weight 3 should beat weight 1.5 over 600 draws"
	)


func _deal(rng: Rng, hands: int) -> Array:
	var build := Loadout.new()
	var out := []
	for i in hands:
		var hand := build.draw(rng, 3)
		out.append(hand)
		build.add(hand[0])
	return out
