extends GodotGoTest
## Real physics, end to end. The validator proves on paper that each level can
## be finished; these prove the running game agrees, with bots that do what a
## player does.
##
## One bot finishes the whole first level knowing only how to run right and
## jump. The others each take one obstacle the later levels are built from (a
## spring up a cliff, a gap that needs the dash, a gap that needs a chain of
## crystals, a gap under a ceiling) on a map copied from the shipped level, so
## retuning the hero until one of them stops working fails here by name.
##
## The bots hold no timings. They read the map a cell or two ahead and react,
## so they survive a level being edited.

const SLOT := "leap_test_playthrough"
## Runs are simulated at four times real speed. The framework's fast_forward
## raises the tick rate with the time scale, so each tick is still 1/60 s.
const SPEED := 4
const SKY := "................................"

var _level: Level
var _real_slot := ""


func before_each() -> void:
	_real_slot = Records.slot_name
	Records.slot_name = SLOT
	Game.reset()
	fast_forward(SPEED)


func after_each() -> void:
	fast_forward(1)
	await free_node(_level)
	Records.erase()
	Records.slot_name = _real_slot
	Game.reset()


func _play(data: LevelData) -> Hero:
	_level = Level.new(data)
	add_node(_level)
	await tree.physics_frame
	_level.hero.use_input_override = true
	_level.hero.input_override = 1.0
	return _level.hero


## A level made of [param rows] under enough open sky to fill a screen.
func _fixture(rows: Array[String]) -> LevelData:
	var lines: Array[String] = []
	for i in 18 - rows.size():
		lines.append(SKY)
	for row in rows:
		lines.append(row + ".".repeat(SKY.length() - row.length()))
	return LevelData.parse("\n".join(lines), "fixture")


## The cell the hero's centre is in.
func _cell() -> Vector2i:
	var at := _level.hero.global_position
	return Vector2i(int(at.x) / Level.TILE, int(at.y) / Level.TILE)


## True when the hero is standing at the lip of a drop, far enough into its
## last cell that a jump from here carries as far as it can.
func _at_an_edge() -> bool:
	var below_ahead := _level.data.grid.at(_cell() + Vector2i(1, 1))
	if LevelBuilder.SUPPORT.contains(below_ahead):
		return false
	return fposmod(_level.hero.global_position.x, Level.TILE) > 18.0


## Runs right for up to [param seconds], jumping at every edge and calling
## [param after_jumping] each frame of the flight that follows. Stops early
## once the hero is standing at or past column [param target].
func _run_right(seconds: float, target: int, after_jumping: Callable = Callable()) -> void:
	var hero := _level.hero
	var jumped := false
	for i in int(seconds * 60.0):
		await tree.physics_frame
		if hero.is_on_floor():
			jumped = false
			if _cell().x >= target:
				return
			if _at_an_edge():
				hero.request_jump()
				jumped = true
		elif jumped and after_jumping.is_valid():
			after_jumping.call()


# --- a whole level ----------------------------------------------------------


func test_a_bot_that_runs_right_and_jumps_finishes_the_first_level() -> void:
	var hero := await _play(LevelCatalog.load_level("level_1"))
	for i in 60 * 90:
		await tree.physics_frame
		if Game.is_over():
			break
		if hero.is_on_floor() and _needs_a_jump():
			hero.request_jump()
	assert_eq(Game.state, Session.State.WON, "the bot stopped at x=%d" % hero.global_position.x)
	assert_eq(Game.hearts, Game.START_HEARTS, "level 1 should cost a careless run nothing")
	assert_true(Game.progress >= 8, "running the level collects coins: %d" % Game.progress)
	assert_eq(Game.checkpoint, 0, "it passed the checkpoint on the way")
	assert_true(Game.elapsed < 60.0, "in %f seconds" % Game.elapsed)


## True when what lies just ahead of the hero needs a jump: a step, spikes, the
## edge of a gap or a grub.
func _needs_a_jump() -> bool:
	var grid := _level.data.grid
	var cell := _cell()
	var ahead := grid.at(cell + Vector2i.RIGHT)
	var beyond := grid.at(cell + Vector2i(2, 0))
	if ahead == LevelBuilder.SOLID or ahead == LevelBuilder.SPIKE or beyond == LevelBuilder.SPIKE:
		return true
	if _at_an_edge():
		return true
	var at := _level.hero.global_position
	for enemy: Enemy in _level.built["enemies"]:
		if not is_instance_valid(enemy) or not enemy.is_alive():
			continue
		var gap := enemy.global_position.x - at.x
		if gap > 0.0 and gap < 64.0 and absf(enemy.global_position.y - at.y) < 40.0:
			return true
	return false


# --- one obstacle at a time -------------------------------------------------


func test_walking_into_a_spring_carries_the_hero_up_a_five_tile_cliff() -> void:
	# Springwood's first obstacle.
	var cliff := ".........#######"
	var hero := await _play(
		_fixture([cliff, cliff, cliff, cliff, "@.....S..#######", "################"])
	)
	await _run_right(4.0, 11)
	assert_true(hero.is_on_floor())
	assert_true(_cell().x >= 11, "still at column %d" % _cell().x)
	assert_almost_eq(hero.feet_y(), 12.0 * Level.TILE, 1.0, "standing on top of the cliff")
	assert_eq(_level.sounds.play_count(&"spring"), 1)


func test_a_jump_alone_falls_into_a_seven_cell_gap_and_a_dash_at_the_top_clears_it() -> void:
	# Crystal Drift's first obstacle.
	var rows: Array[String] = ["@................", "####.......######"]
	var hero := await _play(_fixture(rows))
	await _run_right(3.0, 11)
	assert_true(Game.hearts < Game.START_HEARTS, "without the dash the best jump comes up short")
	await free_node(_level)
	Game.reset()

	hero = await _play(_fixture(rows))
	await _run_right(
		3.0,
		11,
		func() -> void:
			if hero.velocity.y >= 0.0:
				hero.request_dash()
	)
	assert_eq(Game.hearts, Game.START_HEARTS, "jump, then dash at the top of the arc")
	assert_true(hero.is_on_floor() and _cell().x >= 11, "landed at column %d" % _cell().x)


func test_two_crystals_carry_the_dash_across_twelve_cells() -> void:
	# Crystal Drift's long gap, copied from the level.
	var rows: Array[String] = [
		"........d...d.............",
		"..........................",
		"..........................",
		"@.........................",
		"####............##########",
	]
	var hero := await _play(_fixture(rows))
	await _run_right(
		6.0,
		16,
		func() -> void:
			if hero.velocity.y >= 0.0 and hero.dash_available:
				hero.request_dash()
	)
	assert_eq(Game.hearts, Game.START_HEARTS, "the chain should hold all the way across")
	assert_true(hero.is_on_floor() and _cell().x >= 16, "landed at column %d" % _cell().x)
	assert_true(
		_level.sounds.play_count(&"crystal") >= 1, "at least one crystal was used on the way"
	)


func test_a_gap_under_a_low_ceiling_is_crossed_by_dashing() -> void:
	# Crystal Drift's slot: the ceiling stops a jump from rising, so a jump
	# alone drops into the gap, and the dash is what carries the hero over.
	var rows: Array[String] = [
		"....############....",
		"....############....",
		"....................",
		"@...................",
		"#########...########",
	]
	var hero := await _play(_fixture(rows))
	await _run_right(3.0, 12)
	assert_true(Game.hearts < Game.START_HEARTS, "a jump alone bumps the ceiling and falls short")
	await free_node(_level)
	Game.reset()

	hero = await _play(_fixture(rows))
	await _run_right(4.0, 12, hero.request_dash)
	assert_eq(Game.hearts, Game.START_HEARTS)
	assert_true(hero.is_on_floor() and _cell().x >= 12, "landed at column %d" % _cell().x)
