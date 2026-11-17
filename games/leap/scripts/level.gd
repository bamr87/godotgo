class_name Level
extends Node2D
## One playable level: built from its [LevelData], wired to the
## [code]Game[/code] session, and the only place that knows about both.
##
## Every element reports what happened to it (a coin was touched, an enemy met
## the hero) and this turns that into a call on the session plus the feedback
## the player sees and hears. The rules stay in the session and the elements
## stay ignorant of it, so each can be tested without the other.
##
## A level builds everything it needs from code: [code]Level.new(data)[/code]
## added to the tree is a complete, running level.

## Emitted after the hero has been put back at the respawn point.
signal hero_respawned

const TILE := LevelBuilder.TILE
## Seconds of invulnerability after a respawn, so a hazard beside the
## checkpoint cannot take a second heart straight away.
const RESPAWN_GRACE := 1.2
## Seconds at the start of a level during which jump and dash presses are
## ignored, so the button that chose the level does not also play it.
const START_INPUT_HOLD := 0.25
## Upward speed the hero leaves a stomped enemy with.
const STOMP_BOUNCE := 400.0
## How far below the bottom row counts as having fallen out of the level.
const PIT_DEPTH := 96.0
## How far above the top of the map the invisible end walls reach.
const EDGE_WALL_RISE := 640.0
const HURT_COLOR := Color(1.0, 0.36, 0.4)
## Tint the hero flashes on a respawn, bright enough to read as a hit.
const HURT_FLASH := Color(2.4, 0.7, 0.7)
const STOMP_COLOR := Color(0.74, 0.95, 0.5)
const CHECKPOINT_COLOR := Color(0.5, 0.95, 0.62)
const CRYSTAL_COLOR := Color(0.6, 1.0, 0.8)
const DOOR_COLOR := Color(0.9, 0.7, 0.45)

## The level being played. Set by [method _init]; the first shipped level when
## none is given.
var data: LevelData
## The hero, placed at the map's spawn cell.
var hero: Hero
## The camera following the hero.
var camera: LevelCamera
## Every sound the level makes goes through this bank.
var sounds: SoundBank
## The sky and parallax layers, tinted by the level's theme.
var backdrop: Backdrop
## World position of the map's spawn cell.
var spawn_point := Vector2.ZERO
## Where the hero is put back after a hit: the spawn, then each checkpoint.
var respawn_point := Vector2.ZERO
## World Y below which the hero has fallen out of the level.
var kill_y := 0.0
## What [method LevelBuilder.build] created, by kind.
var built: Dictionary = {}

var _world: Node2D
var _effects: Node2D


func _init(level_data: LevelData = null) -> void:
	data = level_data


func _ready() -> void:
	if data == null:
		data = LevelCatalog.load_index(0)
	var palette := LevelThemes.palette(data.theme)
	backdrop = Backdrop.new()
	backdrop.name = "Backdrop"
	backdrop.apply(palette)
	add_child(backdrop)
	_world = Node2D.new()
	_world.name = "World"
	add_child(_world)
	built = LevelBuilder.build(_world, data.grid, TILE, palette)
	_add_edge_walls()
	spawn_point = built["spawn"]
	respawn_point = spawn_point
	kill_y = data.grid.height * TILE + PIT_DEPTH

	hero = Hero.new()
	hero.name = "Hero"
	add_child(hero)
	hero.teleport_to(spawn_point)
	hero.hold_input(START_INPUT_HOLD)
	_effects = Node2D.new()
	_effects.name = "Effects"
	add_child(_effects)
	camera = LevelCamera.new()
	camera.name = "Camera"
	camera.target = hero
	camera.set_bounds(bounds())
	add_child(camera)
	camera.snap_to_target()
	camera.make_current()
	sounds = LeapSounds.create_bank()
	add_child(sounds)

	_wire_elements()
	_wire_hero()
	Game.state_changed.connect(_on_state_changed)
	Game.begin_level(
		data.id, pickups_of(Pickup.Kind.COIN).size(), gem_count(), data.gold, data.silver
	)


func _physics_process(_delta: float) -> void:
	if Game.is_playing() and hero.global_position.y > kill_y:
		hurt_hero(true)


## The level's rectangle in world space: what the camera is confined to.
func bounds() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(data.grid.width, data.grid.height) * TILE)


## The pickups of one [enum Pickup.Kind] still in the level.
func pickups_of(kind: Pickup.Kind) -> Array[Pickup]:
	var found: Array[Pickup] = []
	for pickup: Pickup in built["pickups"]:
		if is_instance_valid(pickup) and pickup.kind == kind and not pickup.is_fired():
			found.append(pickup)
	return found


## How many big gems the map holds.
func gem_count() -> int:
	return data.count(LevelBuilder.GEM)


## The goal flag, or null for a map that forgot one.
func goal() -> GoalFlag:
	return built["goal"] as GoalFlag


## Costs the hero a heart and puts them back at the respawn point, or ends the
## round when that was the last one. A hero still blinking from a respawn is
## left alone unless [param force] is set, which a fall out of the level does.
## Returns true when a heart was spent.
func hurt_hero(force: bool = false) -> bool:
	if not Game.is_playing():
		return false
	if hero.is_invulnerable() and not force:
		return false
	sounds.play(&"hurt")
	camera.shake.add(0.6)
	Fx.burst(_effects, hero.position, HURT_COLOR, 14, 170.0, 0.45, 3.0)
	if Game.take_hit():
		respawn_hero()
	return true


## Puts the hero back at the respawn point, briefly invulnerable.
func respawn_hero() -> void:
	hero.teleport_to(respawn_point)
	hero.set_invulnerable(RESPAWN_GRACE)
	Fx.flash(hero, HURT_FLASH, 0.5)
	camera.snap_to_target()
	hero_respawned.emit()


## Decides what the hero meeting [param enemy] means: a stomp when they landed
## on it, a hit otherwise. Returns true for a stomp.
func resolve_enemy_contact(enemy: Enemy) -> bool:
	if not Game.is_playing() or not enemy.is_alive():
		return false
	if not Enemy.is_stomp(hero.feet_y(), hero.velocity.y, enemy.global_position.y):
		hurt_hero()
		return false
	enemy.squash()
	hero.bounce(STOMP_BOUNCE)
	Game.stomp()
	sounds.play(&"stomp", 0.06)
	camera.shake.add(0.25)
	Fx.burst(_effects, enemy.position, STOMP_COLOR, 10, 130.0, 0.4, 3.0)
	Fx.popup(_effects, enemy.position + Vector2(0.0, -18.0), "+%d" % Game.POINTS_PER_STOMP)
	return true


## Closes the left and right ends of the map with walls nobody can see, tall
## enough that nothing jumps over them. The validator treats the map's edge as
## a wall that stops the hero but cannot be kicked off, and this is what makes
## that true: the walls are on the bounds layer, which the hero's wall probe
## leaves out.
func _add_edge_walls() -> void:
	var area := bounds()
	var height := area.size.y + EDGE_WALL_RISE
	var ends := {
		"EdgeWallLeft": area.position.x - TILE * 0.5, "EdgeWallRight": area.end.x + TILE * 0.5
	}
	for wall_name: String in ends:
		var wall := StaticBody2D.new()
		wall.name = wall_name
		wall.collision_layer = Hero.LAYER_BOUNDS
		wall.collision_mask = 0
		wall.position = Vector2(ends[wall_name], area.end.y - height * 0.5)
		var shape := CollisionShape2D.new()
		var box := RectangleShape2D.new()
		box.size = Vector2(TILE, height)
		shape.shape = box
		wall.add_child(shape)
		_world.add_child(wall)


func _wire_elements() -> void:
	for pickup: Pickup in built["pickups"]:
		pickup.triggered.connect(_on_pickup_taken)
	for hazard: Hazard in built["hazards"]:
		hazard.triggered.connect(_on_hazard_touched)
	for spring: Spring in built["springs"]:
		spring.triggered.connect(_on_spring_used)
	for crystal: DashCrystal in built["crystals"]:
		crystal.triggered.connect(_on_crystal_used)
	for checkpoint: Checkpoint in built["checkpoints"]:
		checkpoint.triggered.connect(_on_checkpoint_reached)
	for enemy: Enemy in built["enemies"]:
		enemy.touched.connect(_on_enemy_touched)
	for block: CrumbleBlock in built["crumbles"]:
		block.crumbled.connect(_on_block_crumbled)
	for door: Door in built["doors"]:
		door.touched.connect(_on_door_touched)
	if goal() != null:
		goal().triggered.connect(_on_goal_reached)


func _wire_hero() -> void:
	hero.jumped.connect(func() -> void: sounds.play(&"jump", 0.05))
	hero.wall_jumped.connect(func(_away: float) -> void: sounds.play(&"wall_jump", 0.05))
	hero.dashed.connect(func(_direction: float) -> void: sounds.play(&"dash", 0.04))
	hero.landed.connect(_on_hero_landed)


func _on_hero_landed(fall_speed: float) -> void:
	if fall_speed >= hero.hard_landing_speed:
		sounds.play(&"land", 0.05)
		camera.shake.add(0.12)


func _on_pickup_taken(source: LeapTrigger) -> void:
	var pickup := source as Pickup
	var at := pickup.position
	match pickup.kind:
		Pickup.Kind.COIN:
			if Game.collect_coin():
				sounds.play(&"coin", 0.06)
				Fx.burst(_effects, at, pickup.color(), 6, 90.0, 0.3, 2.0)
		Pickup.Kind.GEM:
			if Game.collect_gem(pickup.index):
				sounds.play(&"gem")
				camera.shake.add(0.15)
				Fx.burst(_effects, at, pickup.color(), 18, 150.0, 0.55, 3.0)
				Fx.popup(
					_effects, at + Vector2(0.0, -20.0), "+%d" % Game.POINTS_PER_GEM, pickup.color()
				)
		Pickup.Kind.KEY:
			if Game.collect_key():
				sounds.play(&"key")
				Fx.burst(_effects, at, pickup.color(), 10, 110.0, 0.4, 2.0)
				Fx.popup(_effects, at + Vector2(0.0, -20.0), "Key", pickup.color())
		Pickup.Kind.HEART:
			if Game.collect_heart():
				sounds.play(&"heart")
				Fx.burst(_effects, at, pickup.color(), 10, 110.0, 0.4, 2.0)


func _on_hazard_touched(_hazard: LeapTrigger) -> void:
	hurt_hero()


func _on_enemy_touched(enemy: Enemy, _hero: Hero) -> void:
	resolve_enemy_contact(enemy)


func _on_spring_used(spring: LeapTrigger) -> void:
	sounds.play(&"spring", 0.04)
	Fx.burst(_effects, spring.position + Vector2(0.0, 8.0), Hero.DUST_COLOR, 6, 90.0, 0.3, 2.0)


func _on_crystal_used(crystal: LeapTrigger) -> void:
	sounds.play(&"crystal")
	Fx.burst(_effects, crystal.position, CRYSTAL_COLOR, 12, 120.0, 0.4, 2.0)


func _on_checkpoint_reached(source: LeapTrigger) -> void:
	var checkpoint := source as Checkpoint
	if not Game.reach_checkpoint(checkpoint.index):
		return
	respawn_point = checkpoint.position
	sounds.play(&"checkpoint")
	Fx.burst(_effects, checkpoint.position, CHECKPOINT_COLOR, 12, 120.0, 0.45, 2.0)
	Fx.popup(_effects, checkpoint.position + Vector2(0.0, -34.0), "Checkpoint", CHECKPOINT_COLOR)


func _on_block_crumbled(block: CrumbleBlock) -> void:
	sounds.play(&"crumble", 0.08)
	Fx.burst(_effects, block.position, DOOR_COLOR, 8, 80.0, 0.4, 3.0)


func _on_door_touched(door: Door) -> void:
	if not Game.use_key():
		Fx.popup(_effects, door.position + Vector2(0.0, -26.0), "Locked", DOOR_COLOR)
		return
	door.open()
	sounds.play(&"door")
	camera.shake.add(0.2)
	Fx.burst(_effects, door.position, DOOR_COLOR, 14, 130.0, 0.5, 3.0)


func _on_goal_reached(_goal: LeapTrigger) -> void:
	if not Game.reach_goal():
		return
	sounds.play(&"win")
	Fx.burst(_effects, goal().position, Color(1.0, 0.86, 0.36), 26, 220.0, 0.8, 3.0)


func _on_state_changed(_state: Session.State) -> void:
	if not Game.is_over():
		return
	# A finished round holds the hero where they are: no more input, no more
	# falling into the pit under a flag that has already been touched.
	hero.set_physics_process(false)
	if Game.state == Session.State.LOST:
		hero.visible = false
		sounds.play(&"lose")
