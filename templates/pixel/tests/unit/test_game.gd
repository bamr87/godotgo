extends GodotGoTest
## The rules of __GAME_TITLE__'s session: collecting, hearts and the
## invulnerability window. Every rule lives in the session, so no scene needed.

const MAIN_SCENE := preload("res://scenes/main.tscn")


func before_each() -> void:
	Game.reset()


func after_each() -> void:
	Game.reset()


func test_collecting_scores_and_advances() -> void:
	Game.start(3)
	assert_true(Game.collect())
	assert_eq(Game.progress, 1)
	assert_eq(Game.score, Game.POINTS_PER_PICKUP)


func test_reaching_the_goal_announces_the_objective() -> void:
	Game.start(2)
	var done := record(Game.objective_reached)
	Game.collect()
	Game.collect()
	assert_eq(done.size(), 1)
	assert_true(Game.objective_complete())


func test_a_round_starts_at_full_health() -> void:
	var changes := record(Game.health_changed)
	Game.start(3)
	assert_eq(Game.health, Game.MAX_HEALTH)
	assert_eq(changes.size(), 1)


func test_a_hit_costs_a_heart_then_protects_briefly() -> void:
	Game.start(3)
	assert_true(Game.hurt())
	assert_eq(Game.health, Game.MAX_HEALTH - 1)
	assert_true(Game.is_invulnerable())
	assert_false(Game.hurt(), "a second hit inside the window is ignored")
	assert_eq(Game.health, Game.MAX_HEALTH - 1)


func test_invulnerability_wears_off() -> void:
	Game.start(3)
	Game.hurt()
	Game._process(Game.INVULNERABLE_SECONDS + 0.01)
	assert_false(Game.is_invulnerable())
	assert_true(Game.hurt())


func test_pausing_does_not_use_up_invulnerability() -> void:
	Game.start(3)
	Game.hurt()
	assert_true(Game.pause())
	Game._process(Game.INVULNERABLE_SECONDS + 0.01)
	assert_true(Game.resume())
	assert_true(Game.is_invulnerable(), "time spent paused does not count")
	assert_false(Game.hurt())
	Game._process(Game.INVULNERABLE_SECONDS + 0.01)
	assert_false(Game.is_invulnerable(), "the window still ends once play resumes")


func test_losing_the_last_heart_ends_the_round() -> void:
	Game.start(3)
	var lost := record(Game.lost)
	assert_true(Game.hurt(Game.MAX_HEALTH))
	assert_eq(Game.health, 0)
	assert_eq(Game.state, Session.State.LOST)
	assert_eq(lost.size(), 1)
	assert_eq(lost[0][0], Session.REASON_DEATH)


func test_healing_never_exceeds_the_maximum() -> void:
	Game.start(3)
	assert_false(Game.heal(), "nothing to heal at full health")
	Game.hurt()
	assert_true(Game.heal(5))
	assert_eq(Game.health, Game.MAX_HEALTH)


func test_main_scene_starts_a_round() -> void:
	var main := add_scene(MAIN_SCENE)
	await tree.process_frame
	assert_true(Game.is_playing())
	assert_eq(Game.goal, main.goal)
	assert_eq(main.hud.progress_text(), "Gems 0 / %d" % main.goal)
	assert_eq(main.hud.health_text(), "HP %d/%d" % [Game.MAX_HEALTH, Game.MAX_HEALTH])
	await free_node(main)
