extends GodotGoTest
## A process given a body: it wakes, chases, bites and backs off, holds still
## while the player types, and never leaves the room.

var _monster: Monster
var _hero: Node3D


func before_each() -> void:
	Game.reset()
	Game.begin()
	_hero = Node3D.new()
	add_node(_hero)
	_monster = _spawn(Game.procs.find(1207))


func after_each() -> void:
	await free_node(_monster)
	await free_node(_hero)
	Game.reset()


func _spawn(proc: Dictionary) -> Monster:
	var monster := Monster.new()
	monster.setup(proc)
	add_node(monster)
	monster.target = _hero
	return monster


## Steps the monster through [param seconds] in sixtieths.
func _advance(monster: Monster, seconds: float) -> void:
	for tick in int(seconds * 60.0):
		monster.step(1.0 / 60.0)


func test_setup_takes_the_process_identity_and_its_manifest_numbers() -> void:
	assert_eq(_monster.pid, 1207)
	assert_eq(_monster.proc_name, "rat")
	assert_eq(_monster.kind, "rat")
	assert_eq(_monster.damage, 1)
	assert_almost_eq(_monster.speed, 2.4)
	assert_eq(_monster.state(), &"idle")
	assert_true(_monster.get_child_count() > 3, "it has a body, eyes and a label")


func test_an_unknown_kind_is_drawn_as_a_rat() -> void:
	var odd := _spawn({"pid": 7, "name": "thing", "meta": {"kind": "dragon"}})
	assert_eq(odd.kind, "rat")
	assert_eq(odd.damage, 1)
	await free_node(odd)


func test_every_kind_builds_a_body() -> void:
	for kind: String in Monster.KINDS:
		var body := _spawn({"pid": 9, "name": kind, "meta": {"kind": kind}})
		assert_true(body.get_child_count() > 3, kind)
		await free_node(body)


func test_it_waits_before_it_hunts() -> void:
	_hero.global_position = Vector3(0, 0, 5)
	_advance(_monster, Monster.WAKE_TIME * 0.5)
	assert_eq(_monster.state(), &"idle")
	assert_eq(_monster.position, Vector3.ZERO)
	_advance(_monster, Monster.WAKE_TIME)
	assert_eq(_monster.state(), &"chase")


func test_it_closes_on_the_hero_at_its_speed() -> void:
	_hero.global_position = Vector3(0, 0, 5)
	_advance(_monster, Monster.WAKE_TIME + 0.05)
	var before := _monster.position.z
	_advance(_monster, 1.0)
	assert_almost_eq(_monster.position.z - before, _monster.speed, 0.1)
	assert_almost_eq(_monster.position.x, 0.0)


func test_it_bites_on_contact_then_backs_off_and_comes_again() -> void:
	_hero.global_position = Vector3(0, 0, 0.5)
	var bites := record(_monster.bit)
	_advance(_monster, Monster.WAKE_TIME + 0.1)
	assert_eq(bites.size(), 1)
	assert_eq(Game.hp, Game.START_HP - 1)
	assert_eq(_monster.state(), &"recoil")
	_advance(_monster, Monster.RECOIL_TIME * 0.5)
	assert_true(_monster.position.z < 0.0, "it retreats away from the hero")
	assert_eq(bites.size(), 1, "no second bite while backing off")
	_advance(_monster, Monster.RECOIL_TIME)
	assert_eq(_monster.state(), &"chase")
	_advance(_monster, 2.0)
	assert_true(bites.size() >= 2)


func test_it_holds_still_while_the_player_types() -> void:
	_hero.global_position = Vector3(0, 0, 0.5)
	_monster.frozen = true
	_advance(_monster, 5.0)
	assert_eq(_monster.state(), &"idle")
	assert_eq(Game.hp, Game.START_HP)
	_monster.frozen = false
	_advance(_monster, Monster.WAKE_TIME + 0.1)
	assert_eq(Game.hp, Game.START_HP - 1)


func test_it_does_nothing_once_the_round_is_over() -> void:
	_hero.global_position = Vector3(0, 0, 0.5)
	Game.lose("test")
	_advance(_monster, 5.0)
	assert_eq(_monster.state(), &"idle")


func test_it_never_leaves_the_room() -> void:
	_hero.global_position = Vector3(40, 0, 40)
	_advance(_monster, 20.0)
	assert_almost_eq(_monster.position.x, RoomLayout.WIDTH * 0.5 - Monster.WALL_MARGIN)
	assert_almost_eq(_monster.position.z, RoomLayout.DEPTH * 0.5 - Monster.WALL_MARGIN)


func test_a_hunter_with_nothing_to_hunt_goes_back_to_waiting() -> void:
	_hero.global_position = Vector3(0, 0, 5)
	_advance(_monster, Monster.WAKE_TIME + 0.1)
	assert_eq(_monster.state(), &"chase")
	_monster.target = null
	_advance(_monster, 0.1)
	assert_eq(_monster.state(), &"idle")


func test_a_floating_kind_keeps_its_height() -> void:
	var moth := _spawn(Game.procs.find(2311))
	_hero.global_position = Vector3(0, 0, 5)
	_advance(moth, 3.0)
	assert_almost_eq(moth.position.y, Monster.KINDS["moth"]["hover"], 0.2)
	assert_eq(_monster.position.y, 0.0)
	await free_node(moth)


func test_its_pid_shows_only_once_spotted() -> void:
	assert_eq(_monster.label_text(), "")
	_monster.set_spotted(true)
	assert_eq(_monster.label_text(), "rat [1207]")
	_monster.set_spotted(false)
	assert_eq(_monster.label_text(), "")


func test_dying_frees_it() -> void:
	var doomed := _spawn(Game.procs.find(2311))
	doomed.die()
	assert_true(doomed.frozen)
	await tree.create_timer(0.5).timeout
	assert_false(is_instance_valid(doomed))
