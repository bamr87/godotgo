class_name Enemy
extends CharacterBody2D
## One arena enemy, driven by the framework's [StateMachine].
##
## What the enemy [i]is[/i] comes from [EnemyStats]; how it [i]fights[/i] comes
## from [member EnemyStats.behaviour], which picks the states built in
## [method _build_states]:
##
## [br]- [b]chase[/b] (drone, mite, brute, splitter): close in, then hit on a
## cooldown while in reach.
## [br]- [b]lunge[/b] (dart): stalk to range, freeze and telegraph, then cross
## the gap in a straight line and sit winded afterwards.
## [br]- [b]ranged[/b] (spitter): hold a distance, strafe, and fire.
## [br]- [b]bomb[/b] (bomber): chase, light a fuse, and take the neighbourhood
## with it. Shooting one sets it off early, which is the point.
##
## Every kind opens in [constant STATE_SPAWNING] and ends in
## [constant STATE_DEAD]. Each transition is assertable on its own: a test can
## park the enemy in a state and step it without the rest of the game.
##
## The enemy never touches the session or the arena. It reports what happened
## ([signal attacked], [signal shot], [signal exploded], [signal died]) and the
## arena decides what that costs.
##
## Physics: layer 5 (enemies), mask 1 + 5 (world, other enemies).

## Emitted once, as the enemy enters [constant STATE_DEAD].
signal died(enemy: Enemy)
## Emitted every time a melee hit or a lunge lands.
signal attacked(enemy: Enemy, damage: int)
## Emitted when the enemy fires: a muzzle in world space, a unit direction and
## a speed. The arena supplies the bullet.
signal shot(from: Vector2, direction: Vector2, speed: float)
## Emitted when a bomb goes off, by fuse or by being shot.
signal exploded(enemy: Enemy, radius: float, damage: int)
## Emitted for every hit that removed health.
signal damaged(enemy: Enemy, amount: int)

## Telegraphing: the spawn ring is visible, the body is not yet solid and the
## enemy cannot be hurt. Nothing may materialise on top of the ship.
const STATE_SPAWNING := &"spawning"
## Steering towards [member target].
const STATE_CHASE := &"chase"
## Close enough to hit; damage lands on [member EnemyStats.attack_cooldown].
const STATE_ATTACK := &"attack"
## A lunging kind closing to its preferred range.
const STATE_STALK := &"stalk"
## Frozen and flashing: a lunge is coming along [method heading].
const STATE_WINDUP := &"windup"
## Crossing the gap at [member EnemyStats.lunge_speed].
const STATE_LUNGE := &"lunge"
## Winded after a lunge.
const STATE_RECOVER := &"recover"
## A ranged kind holding its distance.
const STATE_HOVER := &"hover"
## A ranged kind about to fire.
const STATE_AIM := &"aim"
## A bomb about to go off.
const STATE_FUSE := &"fuse"
## Out of health: no collision, no steering, fading towards [method Node.queue_free].
const STATE_DEAD := &"dead"

## Seconds per animation cell.
const FRAME_TIME := 0.16

## The kind this enemy is. Applied in [method _ready], or later through
## [method apply_stats].
@export var stats: EnemyStats
## Seconds the corpse takes to fade before it frees itself.
@export_range(0.05, 2.0, 0.05) var death_fade := 0.22
## Multiple of [member EnemyStats.attack_range] the ship must reach before an
## attacker gives up and chases again. Above 1.0 it is hysteresis, which stops
## the enemy flickering between the two states on the range boundary.
@export_range(1.0, 3.0, 0.05) var chase_resume_factor := 1.4

## What the enemy steers towards. Null makes it hold position, which is what a
## unit test wants when it is only exercising the transitions.
var target: Node2D
## Remaining health, seeded from [member EnemyStats.max_health].
var health := 1
## The behaviour machine. Public so tests can watch
## [signal StateMachine.transitioned] rather than poll for a state.
var state_machine := StateMachine.new()
## Seconds before an orbit blade may hurt this enemy again. The arena sets it,
## so one slow sweep is one hit rather than one per physics frame.
var blade_immunity := 0.0

var _attack_timer := 0.0
var _shot_timer := 0.0
var _heading := Vector2.RIGHT
var _lunge_landed := false
var _strafe_sign := 1.0
var _anim_time := 0.0

@onready var _sprite: Sprite2D = $Sprite2D
@onready var _shape: CollisionShape2D = $CollisionShape2D
@onready var _ring: Sprite2D = $SpawnRing


func _ready() -> void:
	apply_stats(stats)
	state_machine.add_state(STATE_SPAWNING, _spawning_update, _spawning_enter, _spawning_exit)
	state_machine.add_state(STATE_DEAD, Callable(), _dead_enter)
	_build_states()
	state_machine.start(STATE_SPAWNING)


func _physics_process(delta: float) -> void:
	blade_immunity = maxf(blade_immunity - delta, 0.0)
	state_machine.update(delta)
	move_and_slide()
	_animate(delta)


## Copies [param new_stats] onto the body: sprite, collision radius and health.
## Needs the node to be ready, because it writes to the child sprite and shape;
## the arena gets that for free by assigning [member stats] before adding the
## enemy to the tree, which makes [method _ready] apply it.
func apply_stats(new_stats: EnemyStats) -> void:
	if new_stats == null:
		return
	stats = new_stats
	health = new_stats.max_health
	_sprite.texture = new_stats.texture
	_sprite.hframes = maxi(new_stats.frames, 1)
	_sprite.frame = 0
	_ring.scale = Vector2.ONE * maxf(new_stats.radius / 12.0, 0.6)
	# A fresh shape per enemy: the kinds have different radii and a shared
	# CircleShape2D would resize every enemy at once.
	var circle := CircleShape2D.new()
	circle.radius = new_stats.radius
	_shape.shape = circle
	# Alternate the strafe direction by where the enemy stands, so a line of
	# spitters does not circle the ship in formation.
	_strafe_sign = 1.0 if int(absf(position.x) + absf(position.y)) % 2 == 0 else -1.0


## The state machine's current state name.
func state() -> StringName:
	return state_machine.current


func is_alive() -> bool:
	return state_machine.current != STATE_DEAD


## True once the enemy has finished telegraphing and can be hurt.
func is_solid() -> bool:
	return is_alive() and state_machine.current != STATE_SPAWNING


## Health left as a fraction of [member EnemyStats.max_health], 0.0 to 1.0.
func health_fraction() -> float:
	if stats == null or stats.max_health <= 0:
		return 0.0
	return clampf(float(health) / float(stats.max_health), 0.0, 1.0)


## The body radius, or 0.0 with no stats.
func radius() -> float:
	return stats.radius if stats != null else 0.0


## The direction the enemy last committed to: a dart's lunge line, a spitter's
## line of fire. A unit vector.
func heading() -> Vector2:
	return _heading


## Distance to [member target], or -1.0 when there is nothing to chase.
func distance_to_target() -> float:
	if target == null or not is_instance_valid(target):
		return -1.0
	return global_position.distance_to(target.global_position)


## Applies [param amount] damage. Returns true when the hit landed, i.e. the
## enemy was alive to receive it.
func take_damage(amount: int = 1) -> bool:
	if not is_alive() or amount <= 0:
		return false
	health = maxi(health - amount, 0)
	damaged.emit(self, amount)
	if is_inside_tree():
		Fx.flash(_sprite, Fx.FLASH_COLOR, 0.1)
	if health == 0:
		state_machine.transition_to(STATE_DEAD)
	else:
		_after_damage()
	return true


## Kills the enemy outright, whatever its health, taking the normal death path so
## [signal died] fires and the session's wave counter stays in step. Removing an
## enemy without this (a bare [method Node.queue_free]) leaves the wave believing
## it is still out there; [method Arena.clear_field] handles that case instead by
## telling the session to write the whole wave off.
func kill() -> void:
	if is_alive():
		health = 0
		state_machine.transition_to(STATE_DEAD)


## Registers the states for [member EnemyStats.behaviour]. [Boss] replaces this.
func _build_states() -> void:
	match _behaviour():
		EnemyStats.BEHAVIOUR_LUNGE:
			state_machine.add_state(STATE_STALK, _stalk_update)
			state_machine.add_state(STATE_WINDUP, _windup_update, _windup_enter, _windup_exit)
			state_machine.add_state(STATE_LUNGE, _lunge_update, _lunge_enter)
			state_machine.add_state(STATE_RECOVER, _recover_update)
		EnemyStats.BEHAVIOUR_RANGED:
			state_machine.add_state(STATE_HOVER, _hover_update, _hover_enter)
			state_machine.add_state(STATE_AIM, _aim_update, Callable(), _aim_exit)
		EnemyStats.BEHAVIOUR_BOMB:
			state_machine.add_state(STATE_CHASE, _bomb_chase_update)
			state_machine.add_state(STATE_FUSE, _fuse_update, _fuse_enter)
		_:
			state_machine.add_state(STATE_CHASE, _chase_update)
			state_machine.add_state(STATE_ATTACK, _attack_update, _attack_enter)


## The state an enemy of this behaviour moves to once it has spawned.
func _first_state() -> StringName:
	match _behaviour():
		EnemyStats.BEHAVIOUR_LUNGE:
			return STATE_STALK
		EnemyStats.BEHAVIOUR_RANGED:
			return STATE_HOVER
	return STATE_CHASE


## Hook for a subclass that reacts to losing health without dying.
func _after_damage() -> void:
	pass


func _behaviour() -> StringName:
	return stats.behaviour if stats != null else EnemyStats.BEHAVIOUR_CHASE


func _steer(wish: Vector2, delta: float, speed_scale: float = 1.0) -> void:
	var speed := (stats.speed if stats != null else 0.0) * speed_scale
	var acceleration := stats.acceleration if stats != null else 1000.0
	velocity = velocity.move_toward(wish * speed, acceleration * delta)
	if wish.length_squared() > 0.0:
		_heading = wish.normalized()


func _direction_to_target() -> Vector2:
	if target == null or not is_instance_valid(target):
		return Vector2.ZERO
	var offset := target.global_position - global_position
	return offset.normalized() if offset.length_squared() > 0.0 else Vector2.ZERO


func _animate(delta: float) -> void:
	if stats == null or not is_alive():
		return
	_anim_time += delta
	if stats.frames > 1:
		_sprite.frame = int(_anim_time / FRAME_TIME) % stats.frames
	if stats.turns_to_face:
		_sprite.rotation = _heading.angle()


func _spawning_enter() -> void:
	velocity = Vector2.ZERO
	_ring.visible = true
	# self_modulate, here and below: modulate belongs to Fx.flash, which
	# remembers the colour it found and would restore a telegraph tint for ever.
	_sprite.self_modulate.a = 0.0
	# Only ever reached from _ready(), so a direct assignment is safe -- and it
	# has to be direct, or the enemy would be shootable for its first frame.
	_shape.disabled = true


func _spawning_update(_delta: float) -> void:
	var duration := stats.spawn_time if stats != null else 0.0
	if duration <= 0.0 or state_machine.time_in_state >= duration:
		state_machine.transition_to(_first_state())
		return
	var t := state_machine.time_in_state / duration
	var base := maxf(radius() / 12.0, 0.6)
	_ring.scale = Vector2.ONE * base * lerpf(1.7, 0.9, t)
	_ring.rotation = t * TAU * 0.5
	_sprite.self_modulate.a = t * 0.7


func _spawning_exit() -> void:
	_ring.visible = false
	_sprite.self_modulate.a = 1.0
	# transition_to() runs this from whatever called it, and kill() can be
	# called from Bullet.body_entered while the physics server is flushing
	# queries, so enabling the shape has to be deferred like the one below.
	_shape.set_deferred(&"disabled", false)


func _chase_update(delta: float) -> void:
	var distance := distance_to_target()
	var range_limit := stats.attack_range if stats != null else 0.0
	if distance >= 0.0 and distance <= range_limit:
		state_machine.transition_to(STATE_ATTACK)
		return
	_steer(_direction_to_target(), delta)


func _attack_enter() -> void:
	# Zero, not the cooldown: closing to melee range should hurt immediately,
	# otherwise a fast ship can tap the range boundary for free.
	_attack_timer = 0.0


func _attack_update(delta: float) -> void:
	_steer(Vector2.ZERO, delta)
	var distance := distance_to_target()
	var range_limit := (stats.attack_range if stats != null else 0.0) * chase_resume_factor
	if distance < 0.0 or distance > range_limit:
		state_machine.transition_to(STATE_CHASE)
		return
	_attack_timer -= delta
	if _attack_timer <= 0.0:
		_attack_timer = stats.attack_cooldown if stats != null else 1.0
		attacked.emit(self, stats.attack_damage if stats != null else 1)


func _stalk_update(delta: float) -> void:
	var distance := distance_to_target()
	if distance >= 0.0 and distance <= stats.preferred_range:
		state_machine.transition_to(STATE_WINDUP)
		return
	_steer(_direction_to_target(), delta)


func _windup_enter() -> void:
	# The line is fixed here, at the start of the telegraph, so a ship that
	# moves during the wind-up is rewarded for it.
	var direction := _direction_to_target()
	if direction != Vector2.ZERO:
		_heading = direction
	_sprite.self_modulate = Color(1.6, 1.6, 1.6, 1.0)


func _windup_update(delta: float) -> void:
	velocity = velocity.move_toward(Vector2.ZERO, stats.acceleration * 2.0 * delta)
	# A shudder that grows as the lunge approaches, read from the sprite alone.
	var t := clampf(state_machine.time_in_state / maxf(stats.windup_time, 0.01), 0.0, 1.0)
	_sprite.position = Vector2(sin(state_machine.time_in_state * 70.0), 0.0) * 2.0 * t
	if state_machine.time_in_state >= stats.windup_time:
		state_machine.transition_to(STATE_LUNGE)


func _windup_exit() -> void:
	_sprite.position = Vector2.ZERO
	_sprite.self_modulate = Color.WHITE


func _lunge_enter() -> void:
	_lunge_landed = false
	velocity = _heading * stats.lunge_speed


func _lunge_update(_delta: float) -> void:
	velocity = _heading * stats.lunge_speed
	var distance := distance_to_target()
	if not _lunge_landed and distance >= 0.0 and distance <= stats.attack_range:
		# One hit per lunge, however long the two overlap.
		_lunge_landed = true
		attacked.emit(self, stats.attack_damage)
	if state_machine.time_in_state >= stats.lunge_time:
		state_machine.transition_to(STATE_RECOVER)


func _recover_update(delta: float) -> void:
	velocity = velocity.move_toward(Vector2.ZERO, stats.acceleration * 1.5 * delta)
	if state_machine.time_in_state >= stats.recover_time:
		state_machine.transition_to(STATE_STALK)


func _hover_enter() -> void:
	if _shot_timer <= 0.0:
		# Half a cooldown before the first shot, so a spitter that has just
		# appeared does not fire the instant it turns solid.
		_shot_timer = stats.shot_cooldown * 0.5


func _hover_update(delta: float) -> void:
	var distance := distance_to_target()
	var toward := _direction_to_target()
	if distance < 0.0:
		_steer(Vector2.ZERO, delta)
		return
	var wish := toward.orthogonal() * _strafe_sign * 0.7
	if distance > stats.preferred_range * 1.15:
		wish = toward
	elif distance < stats.preferred_range * 0.7:
		wish = -toward
	_steer(wish, delta)
	_heading = toward if toward != Vector2.ZERO else _heading
	_shot_timer -= delta
	if _shot_timer <= 0.0 and distance <= stats.preferred_range * 1.6:
		state_machine.transition_to(STATE_AIM)


func _aim_update(delta: float) -> void:
	velocity = velocity.move_toward(Vector2.ZERO, stats.acceleration * delta)
	var toward := _direction_to_target()
	if toward != Vector2.ZERO:
		_heading = toward
	var t := clampf(state_machine.time_in_state / maxf(stats.windup_time, 0.01), 0.0, 1.0)
	_sprite.scale = Vector2.ONE * lerpf(1.0, 1.25, t)
	if state_machine.time_in_state >= stats.windup_time:
		shot.emit(global_position + _heading * radius(), _heading, stats.shot_speed)
		_shot_timer = stats.shot_cooldown
		state_machine.transition_to(STATE_HOVER)


func _aim_exit() -> void:
	_sprite.scale = Vector2.ONE


func _bomb_chase_update(delta: float) -> void:
	var distance := distance_to_target()
	if distance >= 0.0 and distance <= stats.attack_range:
		state_machine.transition_to(STATE_FUSE)
		return
	_steer(_direction_to_target(), delta)


func _fuse_enter() -> void:
	_sprite.self_modulate = Color(2.2, 1.2, 1.2, 1.0)


func _fuse_update(delta: float) -> void:
	_steer(_direction_to_target(), delta, 0.35)
	var t := clampf(state_machine.time_in_state / maxf(stats.fuse_time, 0.01), 0.0, 1.0)
	_sprite.scale = Vector2.ONE * (1.0 + 0.35 * t + 0.1 * sin(state_machine.time_in_state * 50.0))
	if state_machine.time_in_state >= stats.fuse_time:
		kill()


func _dead_enter() -> void:
	velocity = Vector2.ZERO
	_ring.visible = false
	# Reachable from Bullet.body_entered, where the physics server is still
	# flushing, so this one has to be deferred.
	_shape.set_deferred(&"disabled", true)
	if stats != null and stats.blast_radius > 0.0:
		exploded.emit(self, stats.blast_radius, stats.blast_damage)
	died.emit(self)
	if not is_inside_tree():
		queue_free()
		return
	var tween := create_tween()
	tween.set_parallel(true)
	tween.tween_property(_sprite, ^"self_modulate:a", 0.0, death_fade)
	tween.tween_property(_sprite, ^"scale", _sprite.scale * 1.5, death_fade)
	tween.chain().tween_callback(queue_free)
