class_name Main
extends Node2D
## Leap's root scene: which level is loaded, which overlay is up, and what the
## player's records say.
##
## It owns no rules and no level content. The session decides what winning
## means, [Level] runs the level, [Records] remembers; this moves between them:
## load a level, pause it behind a menu, record the result, offer the next.
##
## On boot it loads the first level not yet finished and opens the level select
## over it with the round paused. The level is therefore already built and the
## session already started, which is what [code]tools/smoke.sh[/code] waits
## for, and the clock does not run until the player picks something.

const ACTION_PAUSE := &"pause"
const ACTION_RESTART := &"restart"

## The player's records, read from the slot named by [member Records.slot_name].
var records: Records
## The level currently loaded.
var level: Level
## Index in [LevelCatalog] of the level currently loaded.
var level_index := 0
## The heads-up display.
var hud: HUD
## The level select, pause menu and result panel.
var screens: Screens
## Sounds for the menus. Each level has a bank of its own for the world.
var sounds: SoundBank
## What the last finished run improved, as returned by [method Records.submit].
var last_improved: Dictionary = {}


func _ready() -> void:
	records = Records.new()
	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	screens = Screens.new()
	screens.name = "Screens"
	add_child(screens)
	sounds = LeapSounds.create_bank()
	sounds.name = "MenuSounds"
	sounds.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(sounds)
	var overlay := DebugOverlay.new()
	overlay.name = "DebugOverlay"
	add_child(overlay)

	screens.level_chosen.connect(play_level)
	screens.resume_requested.connect(resume)
	screens.restart_requested.connect(restart_level)
	screens.next_requested.connect(next_level)
	screens.select_requested.connect(open_level_select)
	Game.won.connect(_on_won)
	Game.lost.connect(_on_lost)

	_load_level(records.next_unbeaten(LevelCatalog.IDS))
	open_level_select()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(ACTION_PAUSE):
		toggle_pause()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed(ACTION_RESTART) and screens.current != Screens.SCREEN_SELECT:
		restart_level()
		get_viewport().set_input_as_handled()


## Loads the level at [param index] and starts playing it at once.
func play_level(index: int) -> void:
	sounds.play(&"select")
	_load_level(index)
	screens.close()


## Plays the current level again from its start.
func restart_level() -> void:
	play_level(level_index)


## Moves on to the level after the current one, when there is one and it is
## unlocked. Returns false otherwise.
func next_level() -> bool:
	if not has_next_level():
		return false
	play_level(level_index + 1)
	return true


## True when a later level exists and the records say it is open.
func has_next_level() -> bool:
	var next := level_index + 1
	return next < LevelCatalog.size() and records.is_unlocked(next, LevelCatalog.IDS)


## Opens the level select over the current level, pausing a running round.
func open_level_select() -> void:
	_hold_level()
	var levels: Array[LevelData] = []
	for id in LevelCatalog.IDS:
		levels.append(LevelCatalog.load_level(id))
	screens.show_select(levels, records, level_index)


## Pauses a running round behind the pause menu, or resumes one paused there.
func toggle_pause() -> void:
	if screens.current == Screens.SCREEN_PAUSE:
		resume()
	elif Game.is_playing() and not screens.is_open():
		_hold_level()
		screens.show_pause(level.data.name)


## Takes the pause menu down and lets the round carry on.
func resume() -> void:
	if screens.current != Screens.SCREEN_PAUSE:
		return
	screens.close()
	level.process_mode = Node.PROCESS_MODE_INHERIT
	Game.resume()


## Stops the level and the clock without ending the round.
func _hold_level() -> void:
	Game.pause()
	if level != null:
		level.process_mode = Node.PROCESS_MODE_DISABLED


func _load_level(index: int) -> void:
	if level != null:
		remove_child(level)
		level.queue_free()
	Game.reset()
	level_index = clampi(index, 0, LevelCatalog.size() - 1)
	level = Level.new(LevelCatalog.load_index(level_index))
	level.name = "Level"
	add_child(level)
	move_child(level, 0)
	hud.set_level(level.data.name, level.data.hint)


func _on_won(result: Dictionary) -> void:
	var gems: Array[int] = []
	gems.assign(result.get("gems", []))
	last_improved = records.submit(
		str(result.get("level", "")),
		float(result.get("elapsed", 0.0)),
		gems,
		int(result.get("deaths", 0)),
		str(result.get("medal", Game.MEDAL_BRONZE))
	)
	screens.show_result(true, result, last_improved, has_next_level())


func _on_lost(_reason: String) -> void:
	last_improved = {}
	screens.show_result(false, Game.summary(), last_improved, false)
