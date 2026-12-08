extends GodotGoTest
## The proof that a sector can be finished: it accepts what the player can do,
## names what they cannot, and holds every shipped sector to it.

const PLAYER_SCENE := preload("res://scenes/player.tscn")
const HEADER := "time: 60\ngold: 30\nsilver: 15\nhazard_start: -6\nhazard_speed: 0.3\n"

var _envelope: MoveEnvelope


func before_each() -> void:
	var player := PLAYER_SCENE.instantiate() as Player
	_envelope = MoveEnvelope.from_player(player)
	player.free()


func _sector(header: String, ground: String, things: String) -> SectorDef:
	return SectorDef.parse("%s\n[height]\n%s\n[entities]\n%s" % [header, ground, things])


func _report(header: String, ground: String, things: String) -> Dictionary:
	var def := _sector(header, ground, things)
	assert_true(def.is_valid(), "the fixture itself should parse: %s" % "; ".join(def.errors))
	return SectorValidator.validate(def, _envelope)


func _has_problem(report: Dictionary, fragment: String) -> bool:
	for problem: String in report["problems"]:
		if problem.contains(fragment):
			return true
	return false


func test_the_tiny_fixture_can_be_finished() -> void:
	var def := SectorDef.from_file("res://tests/fixtures/tiny.txt")
	var report := SectorValidator.validate(def, _envelope)
	assert_true(report["ok"], "; ".join(report["problems"]))
	assert_eq(report["nodes"], 11)
	assert_eq(report["reachable"], 11)
	assert_eq(report["order"], [Vector2i(2, 0)] as Array[Vector2i])
	assert_true(report["route_time"] > 0.0)
	assert_true(report["escape_margin"] > 0.0)


func test_a_malformed_sector_fails_with_the_parsers_own_errors() -> void:
	var report := SectorValidator.validate(_sector(HEADER, "111", "So."), _envelope)
	assert_false(report["ok"])
	assert_true(_has_problem(report, "no gate"))


func test_walking_goes_level_or_down_never_up() -> void:
	var def := _sector(HEADER, "123", "SoG")
	assert_true(SectorValidator.move_time(def, _envelope, Vector2i(1, 0), Vector2i(0, 0)) > 0.0)
	# One level up is a jump, not a walk: the same move, but it costs the
	# overhead of lining a jump up.
	var down := SectorValidator.move_time(def, _envelope, Vector2i(1, 0), Vector2i(0, 0))
	var up := SectorValidator.move_time(def, _envelope, Vector2i(0, 0), Vector2i(1, 0))
	assert_true(up > down, "up %f should cost more than down %f" % [up, down])


func test_a_single_jump_climbs_one_level_and_a_double_two() -> void:
	var def := _sector(HEADER, "1234.1", "So...G")
	assert_true(SectorValidator.move_time(def, _envelope, Vector2i(0, 0), Vector2i(1, 0)) > 0.0)
	var one := _sector(HEADER, "13", "SG")
	var two := SectorValidator.move_time(one, _envelope, Vector2i(0, 0), Vector2i(1, 0))
	assert_true(two > 0.0, "two levels need the double jump, and it is enough")
	var three := _sector(HEADER, "14", "SG")
	assert_eq(
		SectorValidator.move_time(three, _envelope, Vector2i(0, 0), Vector2i(1, 0)),
		-1.0,
		"three levels is beyond a double jump"
	)


func test_a_gap_is_limited_by_how_far_a_jump_carries() -> void:
	# Two cells of void: a sprinting single jump. Four: it takes the double
	# jump. Seven: nothing reaches.
	var near := _sector(HEADER, "1..1", "S..G")
	assert_true(SectorValidator.move_time(near, _envelope, Vector2i(0, 0), Vector2i(3, 0)) > 0.0)
	var far := _sector(HEADER, "1....1", "S....G")
	var stretched := SectorValidator.move_time(far, _envelope, Vector2i(0, 0), Vector2i(5, 0))
	var easy := SectorValidator.move_time(near, _envelope, Vector2i(0, 0), Vector2i(3, 0))
	assert_true(stretched > easy, "the longer jump is credited as the slower one")
	var hopeless := _sector(HEADER, "1.......1", "S.......G")
	assert_eq(SectorValidator.move_time(hopeless, _envelope, Vector2i(0, 0), Vector2i(8, 0)), -1.0)


func test_a_wall_in_the_way_blocks_a_jump() -> void:
	var open := _sector(HEADER, "1.1", "S.G")
	var walled := _sector(HEADER, "191", "S.G")
	assert_true(SectorValidator.move_time(open, _envelope, Vector2i(0, 0), Vector2i(2, 0)) > 0.0)
	assert_eq(SectorValidator.move_time(walled, _envelope, Vector2i(0, 0), Vector2i(2, 0)), -1.0)


func test_a_jump_pad_reaches_what_no_jump_can() -> void:
	var report := _report(HEADER + "pad_height: 5\n", "11115", "SJo.G")
	assert_true(report["ok"], "; ".join(report["problems"]))
	var no_pad := _report(HEADER, "11115", "S.o.G")
	assert_false(no_pad["ok"])
	assert_true(_has_problem(no_pad, "the gate at 4,0 cannot be reached"))


func test_a_big_pad_reaches_higher_than_a_pad() -> void:
	var header := HEADER + "pad_height: 4\n"
	assert_false(_report(header, "11117", "SJo.G")["ok"], "a 4 m pad cannot make 6 levels")
	var big := _report(header, "11117", "SKo.G")
	assert_true(big["ok"], "; ".join(big["problems"]))


func test_a_boost_strip_only_helps_along_its_arrow() -> void:
	# Seven cells of void is further than any unaided jump.
	var with := _sector(HEADER, "11.......1", "S>.......G")
	var against := _sector(HEADER, "11.......1", "S<.......G")
	var plain := _sector(HEADER, "11.......1", "S........G")
	assert_true(SectorValidator.move_time(with, _envelope, Vector2i(1, 0), Vector2i(9, 0)) > 0.0)
	assert_eq(SectorValidator.move_time(against, _envelope, Vector2i(1, 0), Vector2i(9, 0)), -1.0)
	assert_eq(SectorValidator.move_time(plain, _envelope, Vector2i(1, 0), Vector2i(9, 0)), -1.0)


func test_a_moving_platform_carries_the_route_across_the_void() -> void:
	var report := _report(HEADER, "111.......111", "So1.......1.G")
	assert_true(report["ok"], "; ".join(report["problems"]))
	var no_platform := _report(HEADER, "11.........11", "So..........G")
	assert_false(no_platform["ok"])


func test_a_ride_costs_a_whole_cycle_because_the_platform_may_have_just_left() -> void:
	var def := _sector(HEADER, "111.......111", "So1.......1.G")
	var ride := SectorValidator.move_time(def, _envelope, Vector2i(2, 0), Vector2i(10, 0))
	assert_almost_eq(
		ride, Mover.period_for(def.cell_center(Vector2i(2, 0)), def.cell_center(Vector2i(10, 0)))
	)


func test_an_orb_nothing_can_reach_is_named() -> void:
	var report := _report(HEADER, "11.........1", "SG.........o")
	assert_false(report["ok"])
	assert_true(_has_problem(report, "the orb at 11,0 cannot be reached"))


func test_one_way_drops_that_cut_orbs_off_from_each_other_are_caught() -> void:
	# Two pits, an orb in each, and the gate back up on the ledge. Each orb can
	# be reached and so can the gate, but whichever pit is entered first, the
	# other orb is lost: plain reachability would pass this, the order check
	# does not.
	var report := _report(HEADER, "155551", "oS..Go")
	assert_false(report["ok"])
	assert_true(_has_problem(report, "no order collects every orb"), str(report["problems"]))


func test_a_last_orb_with_no_way_back_to_the_gate_is_caught() -> void:
	var report := _report(HEADER, "5551", "GS.o")
	assert_false(report["ok"])
	assert_true(_has_problem(report, "leaves no way to the gate"), str(report["problems"]))


func test_a_hazard_that_outruns_the_stated_pace_is_caught() -> void:
	var ground := "1111111111111111"
	var things := "oS.............G"
	var calm := _report(HEADER, ground, things)
	assert_true(calm["ok"], "; ".join(calm["problems"]))
	var flood := _report(
		"time: 60\ngold: 30\nsilver: 15\nhazard_start: 0\nhazard_speed: 3\nhazard_delay: 0\n",
		ground,
		things
	)
	assert_false(flood["ok"])
	assert_true(_has_problem(flood, "ahead of the hazard"), str(flood["problems"]))


func test_the_escape_must_work_whichever_orb_is_taken_last() -> void:
	# The orb beside the gate is a safe last orb. The one at the far end of the
	# low corridor is not: the hazard is over the corridor floor a second after
	# it starts. Either order collects both, and a player may well leave the
	# far one for last, so the sector is refused.
	var header := "time: 90\ngold: 30\nsilver: 15\nhazard_start: 0.3\nhazard_speed: 0.2\n"
	var report := _report(
		header + "hazard_delay: 0\n", "11111111111111111123", "o................SoG"
	)
	assert_false(report["ok"])
	assert_true(_has_problem(report, "taking the orb at 0,0 last"), str(report["problems"]))
	assert_false(_has_problem(report, "taking the orb at 18,0 last"), str(report["problems"]))


func test_a_clock_too_short_for_an_unhurried_player_is_caught() -> void:
	var report := _report(
		"time: 8\ngold: 6\nsilver: 3\nhazard_start: -9\nhazard_speed: 0.1\n",
		"11111111111111111111",
		"So.................G"
	)
	assert_false(report["ok"])
	assert_true(_has_problem(report, "the unhurried route takes"), str(report["problems"]))


func test_a_gold_medal_nobody_could_earn_is_caught() -> void:
	var report := _report(
		"time: 40\ngold: 39\nsilver: 3\nhazard_start: -9\nhazard_speed: 0.1\n",
		"11111111111111111111",
		"So.................G"
	)
	assert_false(report["ok"])
	assert_true(_has_problem(report, "gold needs"), str(report["problems"]))


func test_every_shipped_sector_can_be_finished() -> void:
	assert_true(SectorCatalog.count() >= 4, "at least four sectors ship")
	for index in SectorCatalog.count():
		var def := SectorCatalog.load_def(index)
		assert_true(def.is_valid(), "%s: %s" % [SectorCatalog.path_for(index), def.errors])
		var report := SectorValidator.validate(def, _envelope)
		assert_true(
			report["ok"], "%s: %s" % [SectorCatalog.path_for(index), "; ".join(report["problems"])]
		)
		assert_eq(report["order"].size(), def.orbs.size())
		assert_true(report["escape_margin"] >= SectorValidator.HAZARD_CLEARANCE)


func test_each_shipped_sector_gives_more_time_and_introduces_something() -> void:
	var seen: Dictionary[String, bool] = {}
	var previous_limit := 0.0
	for index in SectorCatalog.count():
		var def := SectorCatalog.load_def(index)
		assert_true(def.time_limit > previous_limit, "sector %d's clock" % (index + 1))
		previous_limit = def.time_limit
		var kinds := {
			"pad": def.pads.size(),
			"big pad": def.big_pads.size(),
			"boost strip": def.boosts.size(),
			"platform": def.movers.size(),
			"laser": def.spinners.size(),
			"panel": def.shock_panels.size(),
			"turret": def.turrets.size(),
		}
		var fresh := PackedStringArray()
		for kind: String in kinds:
			if kinds[kind] > 0 and not seen.has(kind):
				fresh.append(kind)
				seen[kind] = true
		assert_true(fresh.size() > 0, "sector %d introduces nothing new" % (index + 1))
	assert_eq(seen.size(), 7, "between them the sectors use every kind of machinery")
