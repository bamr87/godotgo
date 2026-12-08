class_name Arena
extends Node2D
## Swarm's root scene: the only place that knows about both the scene tree and
## the [code]Game[/code] session.
##
## Everything interesting is delegated. Rules live in the session, the build's
## numbers in [Loadout], projectile and shard lifetime in three [ObjectPool]s,
## enemy behaviour in [StateMachine], wave composition in [WavePlanner] and
## the feel of it in [Shake], [SoundBank] and [Fx]. The arena wires them
## together and does nothing a test cannot reach through a public method.
##
## The arena itself always processes; the fight lives under [code]World[/code],
## which pauses. A level-up, the pause menu and the title card are all the
## session being [constant Session.State.PAUSED], and [method _on_state_changed]
## turns that one fact into a paused tree.
##
## Bullets are released one frame late (see [method _release_bullet]) because a
## node may not leave the tree while the physics server is flushing contacts,
## and explosions are queued for the same reason.

## Seconds the ship cannot be hurt again after a hit lands.
const HURT_INVULNERABILITY := 0.9
## Seconds a blade must wait before it can hurt the same enemy again.
const BLADE_REHIT := 0.45
## How close a blade's centre must come to an enemy's edge to cut it.
const BLADE_REACH := 14.0
## The ship's body radius, for explosions that have to reach it.
const SHIP_RADIUS := 12.0
## The most shards one enemy breaks into, whatever it is worth.
const MAX_SHARDS_PER_KILL := 6
## How near the ship a planned spawn may be before it is moved away.
const SAFE_SPAWN_RADIUS := 170.0

## Set by [method restart] so a retry drops straight back into the fight
## instead of showing the title card again.
static var skip_title_once := false

## Waves that must be survived to win the round.
@export_range(1, 50, 1) var waves_to_survive := 10
## Seed handed to [WavePlanner] and to the upgrade cards. The same value
## replays the same run, which is what makes a bug report reproducible and the
## wave tests deterministic.
@export_range(0, 999999999, 1) var wave_seed := 20261116
## The whole arena, walls included.
@export var arena_size := Vector2(1600.0, 1000.0)
## Thickness of the arena walls in pixels. The playfield is the arena inset by
## this much, so bullets expire exactly where the walls are.
@export_range(1.0, 200.0, 1.0) var wall_thickness := 24.0
## Breathing room in seconds between a cleared wave and the next one.
@export_range(0.1, 10.0, 0.1) var wave_break := 2.6
## Show the title card and hold the round paused until the first input.
@export var show_title := true
## [SaveSystem] slot the best runs are kept in. Tests point this elsewhere.
@export var score_slot := ScoreStore.DEFAULT_SLOT
## Scene instanced for every rank-and-file enemy.
@export var enemy_scene: PackedScene
## Scene instanced for the two bosses.
@export var boss_scene: PackedScene
## Every kind the planner can ask for, bosses included.
@export var roster: Array[EnemyStats] = []

## Rectangle the ship, the enemies and the bullets live inside.
var playfield := Rect2()
## Built in [method _ready] from [member wave_seed].
var planner: WavePlanner
## The camera shake. Public so a test can read its trauma.
var shake := Shake.new()

var _stats_by_kind: Dictionary[StringName, EnemyStats] = {}
var _spawn_queue: Array[Dictionary] = []
var _spawn_clock := 0.0
var _explosions: Array[Dictionary] = []
var _nova_timer := 0.0
var _rng := Rng.new(0)
var _title_showing := false
var _menu_paused := false
var _boss: Boss

@onready var world: Node2D = $World
@onready var ship: Ship = $World/Ship
@onready var camera: Camera2D = $World/Camera
@onready var hud: HUD = $HUD
@onready var cards: UpgradeCards = $Cards
@onready var screens: Screens = $Screens
@onready var sounds: SoundBank = $Sounds
@onready var bullet_pool: ObjectPool = $BulletPool
@onready var enemy_bullet_pool: ObjectPool = $EnemyBulletPool
@onready var shard_pool: ObjectPool = $ShardPool
@onready var _backdrop: Node2D = $Backdrop
@onready var _floor: Node2D = $World/Floor
@onready var _walls: Node2D = $World/Walls
@onready var _shards: Node2D = $World/Shards
@onready var _enemies: Node2D = $World/Enemies
@onready var _bullets: Node2D = $World/Bullets
@onready var _enemy_bullets: Node2D = $World/EnemyBullets
@onready var _effects: Node2D = $World/Effects
@onready var _wave_timer: Timer = $World/WaveTimer


func _ready() -> void:
	playfield = Rect2(Vector2.ZERO, arena_size).grow(-wall_thickness)
	planner = WavePlanner.new(wave_seed, playfield.grow(-40.0))
	# No roll: turning a pixel grid by a fraction of a degree makes every line
	# of it shimmer, which reads as a rendering fault rather than as impact.
	shake.max_roll = 0.0
	shake.max_offset = Vector2(16.0, 12.0)
	_rng.reseed(wave_seed)
	for stats in roster:
		if stats != null:
			_stats_by_kind[stats.kind] = stats
	_build_arena()
	_register_sounds()

	bullet_pool.acquired.connect(_on_bullet_acquired)
	enemy_bullet_pool.acquired.connect(_on_enemy_bullet_acquired)
	shard_pool.acquired.connect(_on_shard_acquired)
	ship.fired.connect(_on_ship_fired)
	ship.dashed.connect(_on_ship_dashed)
	_wave_timer.timeout.connect(_on_wave_timer_timeout)
	Game.wave_cleared.connect(_on_wave_cleared)
	Game.state_changed.connect(_on_state_changed)
	Game.levelled_up.connect(_on_levelled_up)
	Game.upgrade_chosen.connect(_on_upgrade_chosen)

	ship.teleport_to(playfield.get_center())
	Game.upgrade_seed = wave_seed
	Game.start(waves_to_survive, 0.0)
	_apply_build()
	if show_title and not skip_title_once:
		_title_showing = true
		# Out of sight until launch, so it does not sit behind the title's text.
		ship.visible = false
		Game.pause()
		screens.show_title(ScoreStore.new(score_slot).best_score())
	else:
		start_next_wave()
	skip_title_once = false
	# The title pauses the tree before the camera has processed once, so it is
	# put on the ship by hand rather than left looking at the arena's corner.
	camera.global_position = ship.global_position
	camera.reset_smoothing()
	camera.force_update_scroll()


func _exit_tree() -> void:
	# A scene that leaves while the round is paused must not leave the tree so.
	get_tree().paused = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"restart"):
		restart()
	elif _title_showing:
		if _is_confirm(event):
			begin()
	elif Game.is_over():
		if _is_confirm(event) and screens.end_ready():
			restart()
	elif event.is_action_pressed(&"pause"):
		toggle_pause()


func _physics_process(delta: float) -> void:
	if not Game.is_playing():
		return
	_run_spawn_queue(delta)
	_run_explosions()
	_cut_with_blades()
	_run_nova(delta)


func _process(delta: float) -> void:
	shake.update(delta)
	camera.offset = shake.offset()
	camera.rotation = shake.roll()
	if not get_tree().paused:
		camera.global_position = ship.global_position + ship.velocity * 0.12
	hud.set_dash_charge(ship.dash_charge())
	if is_instance_valid(_boss) and _boss.is_alive():
		hud.set_boss(_boss.stats.display_name, _boss.health_fraction())


## Moves a planned spawn point away from the ship. A point further than
## [param safe_radius] from [param ship_at] is returned untouched; a nearer one
## is mirrored through the centre of [param area], and pushed straight out to
## the safe distance if that is still too close. Pure, so the rule is testable
## without a scene.
static func safe_spawn_point(
	planned: Vector2, ship_at: Vector2, area: Rect2, safe_radius: float
) -> Vector2:
	if planned.distance_to(ship_at) >= safe_radius:
		return planned
	var mirrored := area.get_center() * 2.0 - planned
	if mirrored.distance_to(ship_at) < safe_radius:
		var away := mirrored - ship_at
		if away.length_squared() < 1.0:
			away = Vector2.RIGHT
		mirrored = ship_at + away.normalized() * safe_radius
	return Vector2(
		clampf(mirrored.x, area.position.x, area.end.x),
		clampf(mirrored.y, area.position.y, area.end.y)
	)


## The stats resource whose [member EnemyStats.kind] is [param kind], or null
## for a kind the roster does not hold.
func stats_for(kind: StringName) -> EnemyStats:
	return _stats_by_kind.get(kind)


## Enemies currently on the field, dying ones included.
func enemies() -> Array[Node]:
	return _enemies.get_children()


## Player bullets currently in flight.
func bullets() -> Array[Node]:
	return _bullets.get_children()


## Enemy bullets currently in flight.
func enemy_bullets() -> Array[Node]:
	return _enemy_bullets.get_children()


## Shards currently on the floor or flying in.
func shards() -> Array[Node]:
	return _shards.get_children()


## Enemies of the wave in progress that have not arrived yet.
func queued_spawns() -> int:
	return _spawn_queue.size()


## The boss on the field, or null.
func boss() -> Boss:
	return _boss if is_instance_valid(_boss) else null


## True while the title card is holding the round.
func title_showing() -> bool:
	return _title_showing


## Dismisses the title card and opens wave 1. Returns false when there was no
## title to dismiss.
func begin() -> bool:
	if not _title_showing:
		return false
	_title_showing = false
	ship.visible = true
	screens.hide_title()
	Game.resume()
	start_next_wave()
	return true


## Pauses a running round behind the pause panel, or resumes one paused that
## way. Does nothing during the title or an upgrade choice, which own the
## pause for themselves.
func toggle_pause() -> bool:
	if _title_showing or Game.is_choosing() or Game.is_over():
		return false
	if _menu_paused:
		_menu_paused = false
		screens.hide_pause()
		return Game.resume()
	if not Game.pause():
		return false
	_menu_paused = true
	screens.show_pause()
	return true


## Composes the wave after the one the session is on and queues its enemies.
## Public so a test or a tool can step the ladder without sitting out
## [member wave_break]. Returns false when the round is not running, a wave is
## still being fought, or the plan came back empty.
func start_next_wave() -> bool:
	if not Game.is_playing() or Game.wave_in_progress():
		return false
	if enemy_scene == null or boss_scene == null:
		push_error("Arena: enemy_scene and boss_scene must both be assigned on %s" % get_path())
		return false
	# Cancel any pending automatic wave, so calling this by hand cannot end up
	# spawning two waves on top of each other.
	_wave_timer.stop()
	var plan := planner.plan(Game.wave + 1)
	var kinds: Array[StringName] = plan["kinds"]
	var positions: PackedVector2Array = plan["positions"]
	var delays: PackedFloat32Array = plan["delays"]
	if not Game.start_wave(kinds.size()):
		return false
	_spawn_queue.clear()
	_spawn_clock = 0.0
	for i in kinds.size():
		_spawn_queue.append({"kind": kinds[i], "at": positions[i], "delay": delays[i]})
	_spawn_queue.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool: return a["delay"] < b["delay"]
	)
	var boss_kind: StringName = plan["boss"]
	if boss_kind != &"":
		var boss_stats := stats_for(boss_kind)
		hud.announce(boss_stats.display_name.to_upper() if boss_stats != null else "BOSS", true)
		sounds.play(&"warn")
	else:
		hud.announce("WAVE %d" % Game.wave, false)
		sounds.play(&"wave")
	# The first squad arrives now, not a frame from now, so a caller that has
	# just started a wave finds enemies on the field.
	_run_spawn_queue(0.0)
	return true


## Puts one enemy of [param kind] on the field at [param at] and adds it to the
## wave in progress, so the wave still clears when everything on the field is
## dead. Public so tests and tools can build an exact situation instead of
## waiting for the right wave to come round. Returns null for an unknown kind.
func spawn_enemy(kind: StringName, at: Vector2) -> Enemy:
	var enemy := _spawn(kind, at)
	if enemy != null:
		Game.reinforce_wave(1)
	return enemy


## Empties the arena: every enemy freed, every projectile and shard back in its
## pool, and nothing left waiting to spawn.
##
## These enemies are removed rather than killed, so they never report a death
## and the session has to be told the wave is gone. Skipping that would leave a
## wave that can never reach zero and a round that can never end.
func clear_field() -> void:
	for child in _enemies.get_children():
		child.queue_free()
	_spawn_queue.clear()
	_explosions.clear()
	_boss = null
	hud.clear_boss()
	Game.forget_wave()
	bullet_pool.release_all()
	enemy_bullet_pool.release_all()
	shard_pool.release_all()


## Costs the ship [param damage] hull unless it is untouchable. Returns whether
## the hit counted.
func hurt_ship(damage: int) -> bool:
	if not Game.is_playing() or ship.is_invulnerable() or damage <= 0:
		return false
	Game.take_damage(damage)
	ship.grant_invulnerability(HURT_INVULNERABILITY)
	shake.add(0.55)
	hud.flash_damage()
	sounds.play(&"hurt")
	Fx.burst(_effects, ship.position, Color(0.5, 0.9, 1.0), 14, 220.0, 0.4, 3.0)
	return true


## Sets off an explosion at [param at]: every solid enemy within
## [param radius] loses [param enemy_damage], and the ship loses
## [param ship_damage] hull if it is inside too. [param spare] is left alone,
## for the enemy a bullet has already paid its damage to.
func explode(
	at: Vector2, radius: float, enemy_damage: int, ship_damage: int = 0, spare: Node = null
) -> void:
	_show_blast(at, radius)
	if enemy_damage > 0:
		for node in _enemies.get_children():
			var enemy := node as Enemy
			if enemy == spare or not enemy.is_solid():
				continue
			if enemy.position.distance_to(at) <= radius + enemy.radius():
				enemy.take_damage(enemy_damage)
	if ship_damage > 0 and ship.position.distance_to(at) <= radius + SHIP_RADIUS:
		hurt_ship(ship_damage)


## Fires one enemy bullet from the pool. Returns null when the pool is at its
## cap: dropping the shot is deliberate, the ceiling is the point of pooling.
func fire_enemy_bullet(from: Vector2, direction: Vector2, speed: float) -> EnemyBullet:
	var bullet := enemy_bullet_pool.acquire() as EnemyBullet
	if bullet == null:
		return null
	_enemy_bullets.add_child(bullet)
	bullet.launch(from, direction, playfield, speed)
	return bullet


## Scatters shards worth [param total] experience around [param at]. When the
## shard pool is at its cap the experience is banked on the spot instead, so a
## full floor never costs the player a level.
func drop_shards(at: Vector2, total: int) -> void:
	if total <= 0:
		return
	var pieces := mini(total, MAX_SHARDS_PER_KILL)
	var each := total / pieces
	var spare := total - each * pieces
	for i in pieces:
		var worth := each + (1 if i < spare else 0)
		var shard := shard_pool.acquire() as Shard
		if shard == null:
			Game.add_xp(worth)
			continue
		_shards.add_child(shard)
		shard.target = ship
		shard.magnet_radius = Game.loadout.magnet_radius()
		shard.drop(at, worth, _rng.direction() * _rng.randf_range(60.0, 190.0))


## Resets the round and reloads the scene. Outside the tree's current scene
## (tests, tools) only the reset happens.
func restart() -> void:
	Game.reset()
	get_tree().paused = false
	skip_title_once = true
	if get_tree().current_scene == null:
		push_warning("Arena.restart: no current scene to reload")
		return
	var err := get_tree().reload_current_scene()
	if err != OK:
		push_warning("Arena.restart: reload_current_scene failed (%s)" % error_string(err))


func _is_confirm(event: InputEvent) -> bool:
	return (
		event.is_action_pressed(&"fire")
		or event.is_action_pressed(&"dash")
		or event.is_action_pressed(&"pause")
		or event.is_action_pressed(&"ui_accept")
	)


func _spawn(kind: StringName, at: Vector2) -> Enemy:
	var stats := stats_for(kind)
	if stats == null:
		push_error("Arena: no EnemyStats in the roster for kind %s" % kind)
		return null
	var is_boss := stats.behaviour == EnemyStats.BEHAVIOUR_BOSS
	var enemy := (boss_scene if is_boss else enemy_scene).instantiate() as Enemy
	enemy.stats = stats
	enemy.target = ship
	enemy.position = at
	enemy.died.connect(_on_enemy_died)
	enemy.attacked.connect(_on_enemy_attacked)
	enemy.shot.connect(_on_enemy_shot)
	enemy.exploded.connect(_on_enemy_exploded)
	if is_boss:
		_boss = enemy as Boss
		_boss.phase_changed.connect(_on_boss_phase_changed)
		_boss.summoned.connect(_on_boss_summoned)
		hud.set_boss(stats.display_name, 1.0)
	_enemies.add_child(enemy)
	return enemy


func _run_spawn_queue(delta: float) -> void:
	if _spawn_queue.is_empty():
		return
	_spawn_clock += delta
	while not _spawn_queue.is_empty() and float(_spawn_queue[0]["delay"]) <= _spawn_clock:
		var entry: Dictionary = _spawn_queue.pop_front()
		var at := safe_spawn_point(entry["at"], ship.position, playfield, SAFE_SPAWN_RADIUS)
		_spawn(entry["kind"], at)


func _run_explosions() -> void:
	if _explosions.is_empty():
		return
	# Swapped out first: an explosion can kill a bomber, which queues another.
	var due := _explosions
	_explosions = []
	for blast in due:
		# The enemy a blast was to spare may have been freed since it was queued.
		var spare: Variant = blast.get("spare")
		explode(
			blast["at"],
			blast["radius"],
			blast["damage"],
			blast["ship"],
			spare if is_instance_valid(spare) else null
		)


func _cut_with_blades() -> void:
	if ship.blade_count() == 0:
		return
	var blades := ship.blade_positions()
	var damage := Game.loadout.blade_damage()
	for node in _enemies.get_children():
		var enemy := node as Enemy
		if not enemy.is_solid() or enemy.blade_immunity > 0.0:
			continue
		for blade in blades:
			if enemy.global_position.distance_to(blade) <= enemy.radius() + BLADE_REACH:
				enemy.blade_immunity = BLADE_REHIT
				enemy.take_damage(damage)
				Fx.burst(_effects, enemy.position, Color(0.6, 0.95, 1.0), 5, 120.0, 0.25, 2.0)
				break


func _run_nova(delta: float) -> void:
	var interval := Game.loadout.nova_interval()
	if interval <= 0.0:
		return
	_nova_timer += delta
	if _nova_timer < interval:
		return
	_nova_timer = 0.0
	var radius := Game.loadout.nova_radius()
	var damage := Game.loadout.nova_damage()
	for node in _enemies.get_children():
		var enemy := node as Enemy
		if (
			enemy.is_solid()
			and enemy.position.distance_to(ship.position) <= radius + enemy.radius()
		):
			enemy.take_damage(damage)
	_show_ring(ship.position, radius, Color(0.6, 0.9, 1.0, 0.9))
	sounds.play(&"nova")
	shake.add(0.12)


func _apply_build() -> void:
	var build := Game.loadout
	ship.speed = build.move_speed()
	ship.fire_interval = build.fire_interval()
	ship.dash_cooldown = build.dash_cooldown()
	ship.set_blades(build.blades())
	for node in _shards.get_children():
		(node as Shard).magnet_radius = build.magnet_radius()
	hud.set_upgrades(build)


func _release_bullet(bullet: Bullet) -> void:
	# Deferred, so a bullet already taken back by clear_field() -- or already
	# re-acquired and re-launched by the time this runs -- is not released
	# twice. Being spent and still parented here is the proof that this exact
	# shot is the one that finished.
	if not is_instance_valid(bullet) or not bullet.is_spent():
		return
	if bullet.get_parent() == _bullets:
		bullet_pool.release(bullet)


func _release_enemy_bullet(bullet: EnemyBullet) -> void:
	if not is_instance_valid(bullet) or not bullet.is_spent():
		return
	if bullet.get_parent() == _enemy_bullets:
		enemy_bullet_pool.release(bullet)


func _release_shard(shard: Shard) -> void:
	if is_instance_valid(shard) and not shard.is_live() and shard.get_parent() == _shards:
		shard_pool.release(shard)


func _on_bullet_acquired(node: Node) -> void:
	var bullet := node as Bullet
	# Pooled instances outlive a single shot, so connect the first time only.
	if bullet == null or bullet.hit.is_connected(_on_bullet_hit):
		return
	bullet.hit.connect(_on_bullet_hit)
	bullet.expired.connect(_on_bullet_expired)


func _on_enemy_bullet_acquired(node: Node) -> void:
	var bullet := node as EnemyBullet
	if bullet == null or bullet.hit.is_connected(_on_enemy_bullet_hit):
		return
	bullet.hit.connect(_on_enemy_bullet_hit)
	bullet.expired.connect(_on_enemy_bullet_expired)


func _on_shard_acquired(node: Node) -> void:
	var shard := node as Shard
	if shard != null and not shard.collected.is_connected(_on_shard_collected):
		shard.collected.connect(_on_shard_collected)


func _on_ship_fired(_from: Vector2, direction: Vector2) -> void:
	if not Game.is_playing():
		return
	var build := Game.loadout
	var launched := false
	for heading in build.shot_directions(direction):
		var bullet := bullet_pool.acquire() as Bullet
		if bullet == null:
			# The pool is at its cap. Dropping the shot is deliberate: the
			# ceiling on live bullets is the point of pooling them.
			break
		_bullets.add_child(bullet)
		var critical := _rng.chance(build.crit_chance())
		(
			bullet
			. launch(
				ship.global_position + heading * ship.muzzle_offset,
				heading,
				playfield,
				{
					"speed": build.bullet_speed(),
					"damage": build.crit_damage() if critical else build.damage(),
					"pierce": build.pierce(),
					"critical": critical,
				}
			)
		)
		launched = true
	if launched:
		sounds.play(&"shoot", 0.07)


func _on_ship_dashed(_direction: Vector2) -> void:
	sounds.play(&"dash", 0.05)
	Fx.burst(_effects, ship.position, Color(0.55, 0.9, 1.0), 10, 160.0, 0.3, 3.0)


func _on_bullet_hit(bullet: Bullet, target: Node2D) -> void:
	sounds.play(&"hit", 0.12)
	Fx.burst(_effects, bullet.position, Color(1.0, 0.9, 0.55), 4, 110.0, 0.2, 2.0)
	if bullet.critical:
		Fx.popup(_effects, target.position, "%d!" % bullet.damage, Color(1.0, 0.75, 0.3), 26.0, 0.5)
	var radius := Game.loadout.blast_radius()
	if radius > 0.0:
		(
			_explosions
			. append(
				{
					"at": target.position,
					"radius": radius,
					"damage": Game.loadout.blast_damage(),
					"ship": 0,
					"spare": target,
				}
			)
		)
	_release_bullet.call_deferred(bullet)


func _on_bullet_expired(bullet: Bullet) -> void:
	_release_bullet.call_deferred(bullet)


func _on_enemy_bullet_hit(bullet: EnemyBullet, _target: Node2D) -> void:
	hurt_ship(bullet.damage)
	_release_enemy_bullet.call_deferred(bullet)


func _on_enemy_bullet_expired(bullet: EnemyBullet) -> void:
	_release_enemy_bullet.call_deferred(bullet)


func _on_shard_collected(shard: Shard) -> void:
	var worth := shard.value
	_release_shard.call_deferred(shard)
	sounds.play(&"xp", 0.1)
	Game.add_xp(worth)


func _on_enemy_died(enemy: Enemy) -> void:
	var stats := enemy.stats
	if stats == null:
		Game.register_kill(0)
		return
	# A splitter's brood is added to the wave before the kill is banked.
	# The other way round, the last splitter of a wave would clear it with its
	# brood still on the way.
	var brood := 0
	if stats.split_into != &"" and stats.split_count > 0 and stats_for(stats.split_into) != null:
		brood = stats.split_count
		Game.reinforce_wave(brood)
	var is_boss := stats.behaviour == EnemyStats.BEHAVIOUR_BOSS
	# Shards first: if this kill clears the wave, the end-of-wave sweep should
	# find them already on the floor.
	drop_shards(enemy.position, stats.xp_value)
	var paid := Game.register_kill(stats.score_value)
	if paid > 0:
		Fx.popup(_effects, enemy.position, "+%d" % paid, Color(1.0, 0.95, 0.6), 30.0, 0.7)
	Fx.burst(_effects, enemy.position, stats.tint, 28 if is_boss else 12, 240.0, 0.5, 4.0)
	if is_boss:
		shake.add(1.0)
		sounds.play(&"boom")
		_show_blast(enemy.position, 150.0)
		hud.clear_boss()
		_boss = null
		# The boss takes its bullets with it, so the win is not a chore.
		_sweep_enemy_bullets.call_deferred()
	else:
		shake.add(0.16)
		sounds.play(&"kill", 0.1)
	if brood > 0:
		_spawn_brood.call_deferred(stats.split_into, brood, enemy.position)


# The brood is already counted into the wave, so it has to arrive whatever the
# session is doing by the time this deferred call runs. A level-up can pause the
# round between the kill and here, and a brood skipped for that reason would
# leave the wave waiting for enemies that never came.
func _spawn_brood(kind: StringName, count: int, at: Vector2) -> void:
	if Game.is_over():
		return
	for i in count:
		var offset := Vector2.RIGHT.rotated(TAU * float(i) / float(count)) * 18.0
		_spawn(kind, (at + offset).clamp(playfield.position, playfield.end))


func _sweep_enemy_bullets() -> void:
	for node in _enemy_bullets.get_children():
		Fx.burst(_effects, (node as Node2D).position, Color(1.0, 0.5, 0.7), 3, 90.0, 0.25, 2.0)
	enemy_bullet_pool.release_all()


func _on_enemy_attacked(_enemy: Enemy, damage: int) -> void:
	hurt_ship(damage)


func _on_enemy_shot(from: Vector2, direction: Vector2, speed: float) -> void:
	if fire_enemy_bullet(from, direction, speed) != null:
		sounds.play(&"spit", 0.1)


func _on_enemy_exploded(enemy: Enemy, radius: float, damage: int) -> void:
	(
		_explosions
		. append(
			{
				"at": enemy.position,
				"radius": radius,
				"damage": damage,
				"ship": enemy.stats.attack_damage,
				"spare": enemy,
			}
		)
	)


func _on_boss_phase_changed(boss_node: Boss, phase: int) -> void:
	shake.add(0.7)
	sounds.play(&"warn")
	hud.announce("PHASE %d" % phase, true)
	Fx.burst(_effects, boss_node.position, boss_node.stats.tint, 24, 300.0, 0.6, 4.0)


func _on_boss_summoned(boss_node: Boss, kind: StringName, count: int) -> void:
	if stats_for(kind) == null:
		return
	for i in count:
		var offset := (
			Vector2.RIGHT.rotated(TAU * float(i) / float(count)) * (boss_node.radius() + 34.0)
		)
		var point := (boss_node.position + offset).clamp(playfield.position, playfield.end)
		spawn_enemy(kind, point)


func _on_wave_cleared(_wave: int) -> void:
	# Not playing means that was the final wave and the round is already won.
	if not Game.is_playing():
		return
	for node in _shards.get_children():
		(node as Shard).vacuum = true
	hud.announce("WAVE CLEAR", false)
	_wave_timer.start(wave_break)


func _on_wave_timer_timeout() -> void:
	start_next_wave()


func _on_levelled_up(_level: int) -> void:
	sounds.play(&"level")
	Fx.burst(_effects, ship.position, Color(0.5, 1.0, 0.75), 20, 260.0, 0.5, 3.0)


func _on_upgrade_chosen(_id: StringName) -> void:
	sounds.play(&"pick")
	_apply_build()


func _on_state_changed(state: Session.State) -> void:
	get_tree().paused = state == Session.State.PAUSED
	if not Game.is_over():
		return
	_wave_timer.stop()
	_spawn_queue.clear()
	# The ship would otherwise keep cycling its trigger against a finished
	# round; freezing it also reads as "the round is over" on screen.
	ship.set_physics_process(false)
	var won := state == Session.State.WON
	if won:
		sounds.play(&"win")
	else:
		ship.visible = false
		shake.add(1.0)
		sounds.play(&"lose")
		Fx.burst(_effects, ship.position, Color(0.55, 0.9, 1.0), 40, 320.0, 0.8, 4.0)
	var store := ScoreStore.new(score_slot)
	var summary := Game.summary()
	var rank := store.submit(summary)
	screens.show_end(won, summary, store.top(), rank)
	# The last kill arrives from inside Bullet.body_entered, and a
	# CollisionObject may not leave the tree while the physics server is
	# flushing queries, so the sweep waits for the end of the frame.
	_sweep_enemy_bullets.call_deferred()


func _show_blast(at: Vector2, radius: float) -> void:
	var blast := Sprite2D.new()
	blast.texture = preload("res://assets/textures/blast.png")
	blast.position = at
	blast.scale = Vector2.ONE * (radius / 48.0) * 0.4
	_effects.add_child(blast)
	var tween := blast.create_tween()
	tween.set_parallel(true)
	tween.tween_property(blast, ^"scale", Vector2.ONE * (radius / 48.0), 0.16)
	tween.tween_property(blast, ^"modulate:a", 0.0, 0.3)
	tween.chain().tween_callback(blast.queue_free)
	_show_ring(at, radius, Color(1.0, 0.7, 0.4, 0.9))
	Fx.burst(_effects, at, Color(1.0, 0.6, 0.3), 14, radius * 3.0, 0.4, 4.0)
	sounds.play(&"boom", 0.1, -4.0)
	shake.add(0.3)


func _show_ring(at: Vector2, radius: float, color: Color) -> void:
	var ring := Sprite2D.new()
	ring.texture = preload("res://assets/textures/nova.png")
	ring.position = at
	ring.modulate = color
	ring.scale = Vector2.ONE * 0.1
	_effects.add_child(ring)
	var tween := ring.create_tween()
	tween.set_parallel(true)
	tween.tween_property(ring, ^"scale", Vector2.ONE * (radius / 64.0), 0.22)
	tween.tween_property(ring, ^"modulate:a", 0.0, 0.3)
	tween.chain().tween_callback(ring.queue_free)


func _register_sounds() -> void:
	for sound: String in [
		"shoot",
		"hit",
		"kill",
		"hurt",
		"dash",
		"xp",
		"level",
		"pick",
		"wave",
		"warn",
		"spit",
		"boom",
		"nova",
		"win",
		"lose",
	]:
		sounds.add(StringName(sound), load("res://assets/audio/%s.wav" % sound))


# The parts of the arena that depend on its size: floor, border, walls and the
# star field behind them. Built here rather than in the scene so resizing the
# arena is one export and cannot leave a wall behind.
func _build_arena() -> void:
	var full := Rect2(Vector2.ZERO, arena_size)
	var floor_sprite := Sprite2D.new()
	floor_sprite.texture = preload("res://assets/textures/floor.png")
	floor_sprite.centered = false
	floor_sprite.texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	floor_sprite.region_enabled = true
	floor_sprite.region_rect = full
	# Not quite opaque, so the star field drifts underneath the grid.
	floor_sprite.modulate.a = 0.8
	_floor.add_child(floor_sprite)
	var border := Line2D.new()
	border.width = 4.0
	border.default_color = Color(0.35, 0.75, 1.0, 0.9)
	border.closed = true
	border.points = PackedVector2Array(
		[
			playfield.position,
			Vector2(playfield.end.x, playfield.position.y),
			playfield.end,
			Vector2(playfield.position.x, playfield.end.y),
		]
	)
	_floor.add_child(border)
	var half := wall_thickness * 0.5
	var centre := full.get_center()
	_add_wall(Vector2(centre.x, half), Vector2(arena_size.x, wall_thickness))
	_add_wall(Vector2(centre.x, arena_size.y - half), Vector2(arena_size.x, wall_thickness))
	_add_wall(Vector2(half, centre.y), Vector2(wall_thickness, arena_size.y))
	_add_wall(Vector2(arena_size.x - half, centre.y), Vector2(wall_thickness, arena_size.y))
	for layer: Array in [["stars_far", 0.12, 0.8], ["stars_near", 0.3, 1.0]]:
		var parallax := Parallax2D.new()
		parallax.scroll_scale = Vector2.ONE * float(layer[1])
		parallax.repeat_size = Vector2(512.0, 512.0)
		parallax.repeat_times = 5
		var stars := Sprite2D.new()
		stars.texture = load("res://assets/textures/%s.png" % layer[0])
		stars.centered = false
		stars.scale = Vector2(2.0, 2.0)
		stars.modulate.a = float(layer[2])
		parallax.add_child(stars)
		_backdrop.add_child(parallax)
	camera.limit_left = -40
	camera.limit_top = -40
	camera.limit_right = int(arena_size.x) + 40
	camera.limit_bottom = int(arena_size.y) + 40


func _add_wall(at: Vector2, size: Vector2) -> void:
	var wall := StaticBody2D.new()
	wall.position = at
	wall.collision_layer = 1
	wall.collision_mask = 0
	var shape := CollisionShape2D.new()
	var box := RectangleShape2D.new()
	box.size = size
	shape.shape = box
	wall.add_child(shape)
	_walls.add_child(wall)
