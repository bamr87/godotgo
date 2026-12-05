class_name Sector
extends Node3D
## Runs one sector: builds it from its text, wires what was built to the
## [code]Game[/code] session, and turns the session's decisions back into
## things on screen.
##
## No rule lives here. Orbs, checkpoints, hits, the two acts, the hazard's
## height and the medals are all the session's; this node connects scene
## objects to them and shows the result. Its one piece of gating is the proof
## the game exists for: the exit gate opens on [signal Session.objective_reached]
## and at no other time.
##
## The root keeps processing while the tree is paused, so it can hear the pause
## key; the world, the player and the shots under it do not.

## How far above the hazard's surface the player's feet count as touching it.
const HAZARD_TOUCH := 0.1
## Edge length of the hazard plane, in metres. Far wider than any sector.
const PLANE_SIZE := 700.0
## Seconds a turret shot lives.
const SHOT_LIFETIME := 4.0
## Seconds on the clock below which it ticks.
const LOW_TIME := 10.0
## Seconds the lighting takes to go from calm to alarm.
const ALARM_FADE := 1.2
## Towers in the backdrop skyline.
const SKYLINE_TOWERS := 28
const SOUNDS: Dictionary[StringName, AudioStream] = {
	&"pickup": preload("res://assets/audio/pickup.wav"),
	&"land": preload("res://assets/audio/land.wav"),
	&"jump": preload("res://assets/audio/jump.wav"),
	&"double_jump": preload("res://assets/audio/double_jump.wav"),
	&"dash": preload("res://assets/audio/dash.wav"),
	&"pad": preload("res://assets/audio/pad.wav"),
	&"boost": preload("res://assets/audio/boost.wav"),
	&"hit": preload("res://assets/audio/hit.wav"),
	&"checkpoint": preload("res://assets/audio/checkpoint.wav"),
	&"alarm": preload("res://assets/audio/alarm.wav"),
	&"gate_open": preload("res://assets/audio/gate_open.wav"),
	&"win": preload("res://assets/audio/win.wav"),
	&"lose": preload("res://assets/audio/lose.wav"),
	&"turret_lock": preload("res://assets/audio/turret_lock.wav"),
	&"turret_fire": preload("res://assets/audio/turret_fire.wav"),
	&"tick": preload("res://assets/audio/tick.wav"),
}

## A sector file to play instead of the catalog's, for tests and tools. Results
## from it are never saved.
@export_file("*.txt") var sector_path := ""
## Minimum downward speed (m/s) at touchdown that plays the landing sound.
@export_range(0.0, 30.0, 0.5) var land_sound_min_fall_speed := 7.0

## The sector being played.
var def: SectorDef
## The nodes built from it.
var built: SectorBuild
## The materials it is drawn with.
var look: SectorLook
## Saved results.
var progress: ProgressStore

var _alarm := 0.0
var _alarm_tween: Tween
var _hazard_plane: MeshInstance3D
var _sky: ProceduralSkyMaterial
var _last_tick_second := -1
var _lit_checkpoint: Checkpoint

@onready var player: Player = $Player
@onready var hud: HUD = $HUD
@onready var sounds: SoundBank = $Sounds
@onready var shot_pool: ObjectPool = $ShotPool
@onready var _world: Node3D = $World
@onready var _shots: Node3D = $Shots
@onready var _environment: WorldEnvironment = $WorldEnvironment
@onready var _sun: DirectionalLight3D = $Sun


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for node: Node in [_world, _shots, shot_pool, player]:
		node.process_mode = Node.PROCESS_MODE_PAUSABLE
	progress = ProgressStore.new()
	def = _load_def()
	if not def.is_valid():
		push_error("Sector: %s" % "; ".join(def.errors))
		return
	look = SectorLook.new()
	built = SectorBuilder.new().build(def, _world, look)
	_build_environment()
	_build_backdrop()
	for sound: StringName in SOUNDS:
		sounds.add(sound, SOUNDS[sound])
	_wire()
	player.teleport(built.spawn_position, built.spawn_yaw)
	hud.set_title(title())
	Game.start_sector(def, def.top_y(def.spawn))
	hud.show_intro(def.name, def.intro)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"restart"):
		restart()
	elif event.is_action_pressed(&"pause"):
		toggle_pause()
	elif event.is_action_pressed(&"next_sector") and Game.state == Session.State.WON:
		play_next()


func _process(_delta: float) -> void:
	if built == null:
		return
	hud.set_readiness(player.dash_charge(), player.has_air_jump())
	hud.set_hazard_gap(Game.hazard_gap(player.global_position.y))
	if Game.is_playing() and Game.time_limit > 0.0 and Game.time_left <= LOW_TIME:
		var second := ceili(Game.time_left)
		if second != _last_tick_second:
			_last_tick_second = second
			sounds.play(&"tick")


func _physics_process(_delta: float) -> void:
	if built == null or not Game.is_playing():
		return
	if player.global_position.y < Game.hazard_height + HAZARD_TOUCH:
		Game.take_hit(Game.HIT_HAZARD)


## The title shown on the HUD: the sector's number and name.
func title() -> String:
	if sector_path.is_empty():
		return "Sector %d - %s" % [Game.sector_index + 1, def.name]
	return def.name


## Every orb still in the sector (collected ones free themselves).
func get_orbs() -> Array[Orb]:
	var orbs: Array[Orb] = []
	for orb in built.orbs:
		if is_instance_valid(orb) and not orb.is_collected():
			orbs.append(orb)
	return orbs


## Shots currently in flight.
func shots() -> Array[Node]:
	return _shots.get_children()


## How far the sector's lighting has gone from calm (0.0) to alarm (1.0).
func alarm_level() -> float:
	return _alarm


## World height the hazard plane is drawn at.
func hazard_plane_height() -> float:
	return _hazard_plane.position.y


## Where a hit returns the player to: the checkpoint in force, or the spawn.
func respawn_point() -> Vector3:
	for checkpoint in built.checkpoints:
		if checkpoint.index == Game.checkpoint_index:
			return checkpoint.respawn_position()
	return built.spawn_position


## Puts the player back on the checkpoint in force, at rest, and clears every
## shot in flight so the return is never answered by one already on its way.
func respawn_player() -> void:
	var yaw := built.spawn_yaw if Game.checkpoint_index == 0 else player.rotation.y
	player.teleport(respawn_point(), yaw)
	shot_pool.release_all.call_deferred()


## Pauses a running round and opens the pause panel, or resumes a paused one.
func toggle_pause() -> void:
	if Game.is_playing():
		Game.pause()
		get_tree().paused = true
		_set_menu_open(true)
		hud.show_pause()
	elif Game.state == Session.State.PAUSED:
		resume()


## Closes the panel and carries on with a paused round.
func resume() -> void:
	if Game.state != Session.State.PAUSED:
		return
	hud.close_panel()
	get_tree().paused = false
	Game.resume()
	_set_menu_open(false)


## Resets the round and reloads the scene. Outside the tree's current scene
## (tests, tools) only the reset happens.
func restart() -> void:
	get_tree().paused = false
	Game.reset()
	if get_tree().current_scene == null:
		push_warning("Sector.restart: no current scene to reload")
		return
	var err := get_tree().reload_current_scene()
	if err != OK:
		push_warning("Sector.restart: reload_current_scene failed (%s)" % error_string(err))


## Switches to sector [param index] if it is unlocked. Returns whether it was.
func play_sector(index: int) -> bool:
	if index < 0 or index >= SectorCatalog.count() or not progress.is_unlocked(index):
		return false
	Game.sector_index = index
	restart()
	return true


## Moves on to the sector after this one, when there is one and it is unlocked.
func play_next() -> bool:
	return play_sector(Game.sector_index + 1)


## Opens the sector list.
func show_sector_list() -> void:
	var entries: Array[Dictionary] = []
	var names := SectorCatalog.names()
	for i in names.size():
		(
			entries
			. append(
				{
					"name": names[i],
					"unlocked": progress.is_unlocked(i),
					"medal": progress.medal_for(i),
					"best_time_left": progress.best_time_left(i),
				}
			)
		)
	hud.show_sector_list(entries, Game.state == Session.State.PAUSED)


func _load_def() -> SectorDef:
	if not sector_path.is_empty():
		return SectorDef.from_file(sector_path)
	if Game.sector_index < 0 or Game.sector_index >= SectorCatalog.count():
		Game.sector_index = progress.next_unbeaten(SectorCatalog.count())
	return SectorCatalog.load_def(Game.sector_index)


func _wire() -> void:
	for orb in built.orbs:
		orb.collected.connect(_on_orb_collected)
	built.gate.player_entered.connect(_on_gate_entered)
	for checkpoint in built.checkpoints:
		checkpoint.reached.connect(_on_checkpoint_reached)
	for pad in built.pads:
		pad.launched.connect(_on_pad_launched)
	for strip in built.strips:
		strip.boosted.connect(_on_strip_boosted)
	for spinner in built.spinners:
		spinner.hit.connect(_on_hazard_touched)
	for panel in built.panels:
		panel.hit.connect(_on_hazard_touched)
	for turret in built.turrets:
		turret.target = player
		turret.fired.connect(_on_turret_fired)
		turret.locked.connect(_on_turret_locked)
	shot_pool.acquired.connect(_on_shot_acquired)
	player.jumped.connect(sounds.play.bind(&"jump", 0.06))
	player.double_jumped.connect(sounds.play.bind(&"double_jump", 0.06))
	player.dashed.connect(_on_player_dashed)
	player.landed.connect(_on_player_landed)
	Game.objective_reached.connect(_on_all_orbs_collected)
	Game.phase_changed.connect(_on_phase_changed)
	Game.hazard_changed.connect(_on_hazard_changed)
	Game.player_hit.connect(_on_player_hit)
	Game.state_changed.connect(_on_state_changed)
	Game.won.connect(_on_won)
	Game.lost.connect(_on_lost)
	hud.resume_requested.connect(resume)
	hud.retry_requested.connect(restart)
	hud.next_requested.connect(play_next)
	hud.sectors_requested.connect(show_sector_list)
	hud.sector_chosen.connect(play_sector)


func _build_environment() -> void:
	_sky = ProceduralSkyMaterial.new()
	var sky := Sky.new()
	sky.sky_material = _sky
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_energy = 1.0
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	environment.glow_enabled = true
	environment.glow_intensity = 0.9
	environment.glow_bloom = 0.12
	environment.fog_enabled = true
	environment.fog_density = 0.008
	environment.fog_sky_affect = 0.35
	_environment.environment = environment
	_sun.shadow_enabled = true
	_sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(-38.0), 0.0)
	_apply_alarm(0.0)


func _build_backdrop() -> void:
	var extent := def.world_size()
	var centre := Vector3(extent.x * 0.5, 0.0, extent.y * 0.5)
	_hazard_plane = Parts.plate(Vector2(PLANE_SIZE, PLANE_SIZE), look.hazard)
	_hazard_plane.name = "HazardPlane"
	_hazard_plane.position = Vector3(centre.x, def.hazard_start, centre.z)
	_hazard_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_world.add_child(_hazard_plane)

	# A ring of dark towers beyond the course, the same every time for a given
	# sector: something to be inside of, and something for the alarm to redden.
	var skyline := Node3D.new()
	skyline.name = "Skyline"
	_world.add_child(skyline)
	var rng := Rng.new(def.name.hash())
	var inner := maxf(extent.x, extent.y) * 0.5 + 34.0
	for i in SKYLINE_TOWERS:
		var angle := TAU * (float(i) + rng.randf_range(-0.3, 0.3)) / float(SKYLINE_TOWERS)
		var distance := inner + rng.randf_range(0.0, 46.0)
		var size := Vector3(
			rng.randf_range(7.0, 16.0), rng.randf_range(22.0, 70.0), rng.randf_range(7.0, 16.0)
		)
		var at := centre + Vector3(cos(angle), 0.0, sin(angle)) * distance
		at.y = SectorBuilder.BASE_Y + size.y * 0.5
		skyline.add_child(Parts.box(size, look.tower, at))


func _apply_alarm(amount: float) -> void:
	_alarm = clampf(amount, 0.0, 1.0)
	if look != null:
		look.set_alarm(_alarm)
	var environment := _environment.environment
	if environment == null:
		return
	_sky.sky_top_color = Color(0.03, 0.07, 0.16).lerp(Color(0.12, 0.02, 0.03), _alarm)
	_sky.sky_horizon_color = Color(0.2, 0.4, 0.55).lerp(Color(0.7, 0.24, 0.1), _alarm)
	_sky.ground_horizon_color = _sky.sky_horizon_color
	_sky.ground_bottom_color = Color(0.01, 0.03, 0.07).lerp(Color(0.2, 0.03, 0.01), _alarm)
	environment.ambient_light_color = Color(0.5, 0.62, 0.8).lerp(Color(0.85, 0.48, 0.42), _alarm)
	environment.fog_light_color = Color(0.1, 0.2, 0.32).lerp(Color(0.42, 0.12, 0.06), _alarm)
	_sun.light_color = Color(0.8, 0.88, 1.0).lerp(Color(1.0, 0.6, 0.45), _alarm)
	_sun.light_energy = lerpf(1.25, 1.0, _alarm)


func _fade_alarm(target: float) -> void:
	if _alarm_tween != null and _alarm_tween.is_valid():
		_alarm_tween.kill()
	_alarm_tween = create_tween()
	_alarm_tween.tween_method(_apply_alarm, _alarm, target, ALARM_FADE)


# Menus need the pointer and must not steer the player; play needs neither.
func _set_menu_open(open: bool) -> void:
	player.control_enabled = not open
	if DisplayServer.get_name() != "headless":
		player.set_mouse_captured(not open)


func _release_shot(shot: Shot) -> void:
	# Deferred, so a shot already taken back by release_all(), or already handed
	# out again by the time this runs, is not released twice.
	if not is_instance_valid(shot) or not shot.is_spent():
		return
	if shot.get_parent() == _shots:
		shot_pool.release(shot)


func _light_checkpoint(checkpoint: Checkpoint) -> void:
	if is_instance_valid(_lit_checkpoint):
		_lit_checkpoint.set_lit(false)
	_lit_checkpoint = checkpoint
	if checkpoint != null:
		checkpoint.set_lit(true)


func _on_orb_collected(_orb: Orb) -> void:
	if Game.collect_orb():
		sounds.play(&"pickup", 0.05)
		player.shake.add(0.12)


# The gate is gated on the framework's objective, and on nothing else.
func _on_all_orbs_collected() -> void:
	built.gate.active = true
	sounds.play(&"gate_open")


func _on_phase_changed(phase: Game.Phase) -> void:
	if phase != Game.Phase.ESCAPE:
		return
	_fade_alarm(1.0)
	sounds.play(&"alarm")
	player.shake.add(0.6)
	hud.show_banner("SECTOR CRITICAL", HUD.COLOR_URGENT, 2.4)


func _on_hazard_changed(height: float) -> void:
	_hazard_plane.position.y = height
	for turret in built.turrets:
		if turret.is_alive() and turret.global_position.y < height:
			turret.shut_down()


func _on_gate_entered() -> void:
	Game.reach_exit()


func _on_checkpoint_reached(checkpoint: Checkpoint) -> void:
	if Game.set_checkpoint(checkpoint.index, checkpoint.global_position.y):
		_light_checkpoint(checkpoint)
		sounds.play(&"checkpoint")
		hud.show_banner("CHECKPOINT", SectorLook.COLOR_CHECKPOINT, 1.2)


func _on_pad_launched(_pad: JumpPad) -> void:
	sounds.play(&"pad", 0.04)
	player.shake.add(0.2)


func _on_strip_boosted(_strip: BoostStrip) -> void:
	sounds.play(&"boost", 0.04)


func _on_hazard_touched(kind: StringName) -> void:
	Game.take_hit(kind)


func _on_turret_locked(_turret: Turret) -> void:
	if Game.is_playing():
		sounds.play(&"turret_lock", 0.03)


func _on_turret_fired(turret: Turret, origin: Vector3, direction: Vector3) -> void:
	if not Game.is_playing():
		return
	var shot := shot_pool.acquire() as Shot
	if shot == null:
		# The pool is at its cap: the ceiling on live shots is the point of it.
		return
	_shots.add_child(shot)
	shot.launch(origin + direction * 0.75, direction * turret.shot_speed, SHOT_LIFETIME)
	sounds.play(&"turret_fire", 0.05)


func _on_shot_acquired(node: Node) -> void:
	var shot := node as Shot
	# Pooled instances outlive a single flight, so connect the first time only.
	if shot == null or shot.hit_player.is_connected(_on_shot_hit_player):
		return
	shot.hit_player.connect(_on_shot_hit_player)
	shot.expired.connect(_on_shot_expired)


func _on_shot_hit_player(shot: Shot) -> void:
	Game.take_hit(Game.HIT_SHOT)
	_release_shot.call_deferred(shot)


func _on_shot_expired(shot: Shot) -> void:
	_release_shot.call_deferred(shot)


func _on_player_dashed() -> void:
	sounds.play(&"dash", 0.05)
	player.shake.add(0.1)


func _on_player_landed(fall_speed: float) -> void:
	if fall_speed >= land_sound_min_fall_speed:
		sounds.play(&"land", 0.05)
		player.shake.add(clampf(fall_speed * 0.012, 0.0, 0.3))


func _on_player_hit(kind: StringName, result: Game.HitResult) -> void:
	sounds.play(&"hit")
	player.shake.add(0.7)
	hud.flash_hit()
	if result == Game.HitResult.LOST:
		return
	var penalty := Game.FALL_PENALTY if kind == Game.HIT_HAZARD else Game.HIT_PENALTY
	hud.show_banner("-%d s" % int(penalty), HUD.COLOR_URGENT, 1.2)
	if result == Game.HitResult.RESPAWN:
		respawn_player()


func _on_state_changed(_state: Session.State) -> void:
	if not Game.is_over():
		return
	_set_menu_open(true)
	shot_pool.release_all.call_deferred()


func _on_won(_result: Dictionary) -> void:
	var medal: int = Game.medal_for(Game.time_left)
	var new_best := false
	var best := Game.time_left
	var from_catalog := sector_path.is_empty()
	if from_catalog:
		new_best = progress.record(Game.sector_index, Game.time_left, medal)
		best = progress.best_time_left(Game.sector_index)
	sounds.play(&"win")
	(
		hud
		. show_complete(
			{
				"medal": medal,
				"time_left": Game.time_left,
				"best_time_left": best,
				"new_best": new_best,
				"hits": Game.hits,
				"score": Game.score,
				"has_next": from_catalog and Game.sector_index + 1 < SectorCatalog.count(),
			}
		)
	)


func _on_lost(reason: String) -> void:
	sounds.play(&"lose")
	hud.show_failed(reason)
